import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:tflite_flutter/tflite_flutter.dart';

// ─────────────────────────────────────────────────────────────────────────
// ARCHITECTURE
// The cheap Y-plane pixel-diff check runs on every processed frame and acts
// purely as a GATE: "does this look like a localized, person-shaped
// disturbance worth spending real inference on?" It never triggers alerts
// by itself.
//
// When that gate opens, the isolate does ONE shared decode+letterbox pass
// (frame → 640x640 NCHW float32) and runs BOTH models against that single
// prepared input — person detection and fire/smoke detection. Sharing the
// preprocessing is the main CPU saving versus treating them as two
// independent pipelines, since the decode/resize step is the most
// expensive part per model otherwise duplicated.
//
// Both models were re-exported via Ultralytics' newer LiteRT path
// (confirmed by inspecting the actual .tflite flatbuffers):
//   - person model (yolov8n_int8.tflite): input `serving_default_args_0`
//     [1,3,640,640] f32 (NCHW), output `..._output_dequant` [1,84,8400] f32
//     — static int8 internally, dequantized at the boundary, so the I/O
//     stays plain float32.
//   - fire model (best2_w8a32.tflite): input [1,3,640,640] f32 (NCHW),
//     output [1,6,8400] f32 — dynamic int8 weights (w8a32), so it was
//     never quantized at the boundary either. Classes confirmed via the
//     export log: {0: 'smoke', 1: 'fire'}.
// NOTE the NCHW layout — this differs from the original person model this
// file was first written against (which was NHWC [1,640,640,3]). Both new
// models are NCHW; the preprocessing below writes channel-planar data
// accordingly. If you re-export either model again, re-check this with the
// same tensor-inspection approach rather than assuming it stayed the same.
//
// An alert only fires if a model's confidence for its relevant class(es)
// clears its own threshold. Person and fire/smoke alerts use independent
// cooldown state — a recent person alert should never suppress or delay a
// fire alert, or vice versa.
// ─────────────────────────────────────────────────────────────────────────

const int _kInputSize = 640;
const int _kNumAnchors = 8400;

const int _kPersonNumClasses = 80; // COCO
const int _kPersonClassIndex = 0; // COCO class 0 = person

// Fire/smoke detection runs, but a fire result is NOT an alert by itself:
// DetectionProvider sends it to the admin for approval first (see
// _requestFireApproval). Set to false to stop loading/running the fire model.
const bool _kFireDetectionEnabled = true;

const int _kFireNumClasses = 2;
// Confirmed from the actual export log for this checkpoint — not read from
// the .tflite file itself (class names aren't stored in the tensors), so
// re-verify this mapping if you ever retrain/re-export the fire model.
const Map<int, String> _kFireClassNames = {0: 'smoke', 1: 'fire'};
// Only this class is ever evaluated/reported; 'smoke' (0) is deliberately ignored.
const int _kFireClassIndex = 1;

class _IsolateInit {
  final SendPort mainSendPort;
  final Uint8List personModelBytes;
  final Uint8List fireModelBytes;
  _IsolateInit(this.mainSendPort, this.personModelBytes, this.fireModelBytes);
}

// Top-level function so the background Isolate context can resolve it safely.
void _isolateEntryPoint(_IsolateInit init) {
  final receivePort = ReceivePort();
  init.mainSendPort.send(receivePort.sendPort);

  final worker = _MotionDetectorWorker(
    init.personModelBytes,
    init.fireModelBytes,
    init.mainSendPort,
  );

  receivePort.listen((message) {
    if (message is Map) {
      final result = worker.processFrame(message);
      if (result != null) {
        init.mainSendPort.send(result);
      } else if (message['type'] == 'detect_motion') {
        // No result for this frame (e.g. baseline just reset) — still ack it,
        // otherwise the main side would think the worker is busy forever.
        init.mainSendPort.send({'type': 'frame_done'});
      }
    }
  });
}

class HomeModeService {
  bool _isMotionDetected = false;
  // Tuned down for far-field (3m+) detection sensitivity
  double _motionThreshold = 8.0;

  bool _motionDetectionEnabled = true;
  bool _fireDetectionEnabled = _kFireDetectionEnabled;

  // Confidence each model needs to clear before its detection is trusted
  // enough to fire an alert. Independent per model — fire/smoke false
  // positive tolerance is a different tradeoff than person.
  double _personConfidenceThreshold = 0.5;
  double _fireConfidenceThreshold = 0.5;

  // If the PERSON model genuinely can't load, should the pixel-diff
  // heuristic alone still be allowed to alert? Default false: no confirmed
  // person = no person alert, surfaced via onYoloLoadError instead of
  // alerting quietly failing forever with no indication why. There is no
  // equivalent fallback for fire — the pixel-diff heuristic has no concept
  // of "fire-shaped," only "person-shaped," so there's nothing sensible to
  // fall back to if the fire model fails to load.
  bool fallbackToMotionOnlyIfYoloUnavailable = false;

  // Grace Period (Arming Delay) State
  bool _isGracePeriodActive = false;
  int _gracePeriodSecondsRemaining = 0;
  Timer? _gracePeriodTimer;

  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 3; // Evaluate slightly more frequently

  // Back-pressure: at most ONE frame is ever in flight to the worker isolate.
  // Without this, frames (each ~1.4 MB of copied planes) were produced faster
  // than the models could consume them, so the isolate's queue and memory grew
  // without bound -> UI jank, GC storms, and "stale" alerts after disconnect.
  bool _frameInFlight = false;
  DateTime _frameSentAt = DateTime.fromMillisecondsSinceEpoch(0);
  static const int _maxFrameInFlightMs = 2500; // safety valve if a reply is ever lost

  bool _isolateBusy() {
    if (!_frameInFlight) return false;
    if (DateTime.now().difference(_frameSentAt).inMilliseconds > _maxFrameInFlightMs) {
      _frameInFlight = false;
      return false;
    }
    return true;
  }

  // One alert per INCIDENT (not one per frame or per few seconds).
  //  - Person: alerts once, then stays quiet while the person is still around.
  //    The incident ends only after PERSON_CLEAR_SECONDS with no confirmed
  //    person; if they linger, re-alert at most every PERSON_REALERT_SECONDS.
  //  - Fire/smoke: repeats at most every FIRE_REALERT_SECONDS while detected.
  // Person and fire state are independent — neither suppresses the other.
  bool _personAlertTriggered = false; // true while an incident is open
  DateTime _lastPersonAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastPersonSeenTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastFireAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
  static const int PERSON_CLEAR_SECONDS = 30;
  static const int PERSON_REALERT_SECONDS = 60;
  static const int FIRE_REALERT_SECONDS = 30;

  SendPort? _isolateSendPort;
  ReceivePort? _receivePort;
  Isolate? _isolate;
  bool _isIsolateReady = false;
  bool _isPersonModelReady = false;
  bool _isFireModelReady = false;

  // Optional — if attached, we lock AE/AF once armed. Auto-exposure/focus
  // hunting is a common source of frame-wide brightness shifts that a
  // luma-diff reads as "motion," which wastes a model pass on nothing.
  // Locking removes that source at the root instead of filtering it after
  // the fact.
  CameraController? _cameraController;

  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  /// Fired if the PERSON model fails to load in the background isolate.
  Function(String error)? onYoloLoadError;
  /// Fired if the FIRE/smoke model fails to load in the background isolate.
  Function(String error)? onFireModelLoadError;

  /// Callback for UI updates during the 1-minute grace period countdown
  Function(int secondsRemaining)? onGracePeriodTick;
  /// Callback fired when the grace period finishes and detection activates
  Function()? onArmed;

  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => _isPersonModelReady; // kept name for compatibility — this is the person model
  bool get isFireModelReady => _isFireModelReady;
  bool get isGracePeriodActive => _isGracePeriodActive;
  int get gracePeriodSecondsRemaining => _gracePeriodSecondsRemaining;

  Future<void> initialize({
    String personModelAssetPath = 'assets/models/yolov8n_int8.tflite',
    String fireModelAssetPath = 'assets/models/best2_w8a32.tflite',
  }) async {
    if (_isolate != null) {
      await terminateIsolate();
    }
    print('✅ Home Mode Service spawning clean background Isolate channel...');

    final personBytes = await _loadModelAsset(personModelAssetPath, 'person');
    final fireBytes = _kFireDetectionEnabled
        ? await _loadModelAsset(fireModelAssetPath, 'fire')
        : Uint8List(0);

    await _startIsolate(personBytes, fireBytes);
  }

  Future<Uint8List> _loadModelAsset(String assetPath, String label) async {
    try {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List();
    } catch (e) {
      print('❌ Could not load $label model asset ($assetPath): $e');
      if (label == 'person') {
        onYoloLoadError?.call('Could not load model asset: $e');
      } else {
        onFireModelLoadError?.call('Could not load model asset: $e');
      }
      return Uint8List(0);
    }
  }

  /// Hand the service the live CameraController so it can lock AE/AF once
  /// armed (see field comment above). Call this once, right after you
  /// create/initialize your CameraController — safe to call before or
  /// after arming.
  void attachCameraController(CameraController controller) {
    _cameraController = controller;
    if (!_isGracePeriodActive) {
      _lockExposureAndFocus();
    }
  }

  Future<void> _lockExposureAndFocus() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setExposureMode(ExposureMode.locked);
      await controller.setFocusMode(FocusMode.locked);
    } catch (e) {
      print('⚠️ Could not lock exposure/focus: $e');
    }
  }

  Future<void> _unlockExposureAndFocus() async {
    final controller = _cameraController;
    if (controller == null || !controller.value.isInitialized) return;
    try {
      await controller.setExposureMode(ExposureMode.auto);
      await controller.setFocusMode(FocusMode.auto);
    } catch (e) {
      print('⚠️ Could not unlock exposure/focus: $e');
    }
  }

  /// Call this when the user clicks "Start Camera" to grant a 1-minute arming delay.
  void startArmingGracePeriod({int durationSeconds = 60}) {
    _gracePeriodTimer?.cancel();
    _isGracePeriodActive = true;
    _gracePeriodSecondsRemaining = durationSeconds;
    _isMotionDetected = false;

    _unlockExposureAndFocus();

    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({'type': 'reset_baseline'});
    }

    onGracePeriodTick?.call(_gracePeriodSecondsRemaining);

    _gracePeriodTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _gracePeriodSecondsRemaining--;
      onGracePeriodTick?.call(_gracePeriodSecondsRemaining);

      if (_gracePeriodSecondsRemaining <= 0) {
        timer.cancel();
        _isGracePeriodActive = false;

        _lockExposureAndFocus();

        if (_isIsolateReady && _isolateSendPort != null) {
          _isolateSendPort!.send({'type': 'reset_baseline'});
        }

        print('🛡️ Grace period ended. Motion detection IS ARMED AND LIVE.');
        onArmed?.call();
      }
    });
  }

  /// Cancel the grace period timer if the camera stops early
  void cancelGracePeriod() {
    _gracePeriodTimer?.cancel();
    _isGracePeriodActive = false;
    _gracePeriodSecondsRemaining = 0;
  }

  Future<void> _startIsolate(Uint8List personBytes, Uint8List fireBytes) async {
    _frameInFlight = false;
    try {
      _receivePort = ReceivePort();

      _isolate = await Isolate.spawn(
        _isolateEntryPoint,
        _IsolateInit(_receivePort!.sendPort, personBytes, fireBytes),
        debugName: 'motion_detector',
      );

      final completer = Completer<SendPort>();

      _receivePort!.listen((message) {
        if (message is SendPort) {
          completer.complete(message);
        } else if (message is Map) {
          _handleIsolateResult(message);
        }
      });

      _isolateSendPort = await completer.future;
      _isIsolateReady = true;
      print('✅ Motion detection isolate started successfully');
    } catch (e) {
      print('❌ Failed to start isolate: $e');
      _isIsolateReady = false;
    }
  }

  bool detectMotion(CameraImage cameraImage) {
    if (!_motionDetectionEnabled || _isGracePeriodActive) {
      return false;
    }

    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }

    if (_isIsolateReady && _isolateSendPort != null) {
      if (_isolateBusy()) return _isMotionDetected; // drop this frame BEFORE copying it
      final deepCopyYBytes = Uint8List.fromList(cameraImage.planes[0].bytes);

      final isYuv420 = cameraImage.format.group == ImageFormatGroup.yuv420 &&
          cameraImage.planes.length >= 3;

      final message = <String, dynamic>{
        'type': 'detect_motion',
        'yBytes': deepCopyYBytes,
        'width': cameraImage.width,
        'height': cameraImage.height,
        'motionThreshold': _motionThreshold,
        'personConfidenceThreshold': _personConfidenceThreshold,
        'fireConfidenceThreshold': _fireConfidenceThreshold,
        'fireDetectionEnabled': _fireDetectionEnabled,
        'yRowStride': cameraImage.planes[0].bytesPerRow,
        'yPixelStride': cameraImage.planes[0].bytesPerPixel ?? 1,
      };

      if (isYuv420) {
        message['formatGroup'] = 'yuv420';
        message['uBytes'] = Uint8List.fromList(cameraImage.planes[1].bytes);
        message['vBytes'] = Uint8List.fromList(cameraImage.planes[2].bytes);
        message['uvRowStride'] = cameraImage.planes[1].bytesPerRow;
        message['uvPixelStride'] = cameraImage.planes[1].bytesPerPixel ?? 1;
      } else {
        // iOS default: bgra8888, single plane.
        message['formatGroup'] = 'bgra8888';
        message['bgraBytes'] = Uint8List.fromList(cameraImage.planes[0].bytes);
        message['bgraRowStride'] = cameraImage.planes[0].bytesPerRow;
      }

      _frameInFlight = true;
      _frameSentAt = DateTime.now();
      _isolateSendPort!.send(message);
    }
    return _isMotionDetected;
  }

  /// Direct motion detection on raw frame byte arrays (used for RTSP streams).
  /// Only luma (grayscale) is available from this path unless [rgbBytes] is
  /// also supplied — if it is, both models run on real color data; if not,
  /// they still run (on gate-open) but on a luma-replicated pseudo-RGB
  /// frame: genuine inference, reduced accuracy versus true color input.
  bool detectMotionFromBytes(
    Uint8List frameBytes,
    int width,
    int height, {
    Uint8List? rgbBytes,
  }) {
    if (!_motionDetectionEnabled || _isGracePeriodActive) return false;

    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }

    if (_isIsolateReady && _isolateSendPort != null) {
      if (_isolateBusy()) return _isMotionDetected;
      _frameInFlight = true;
      _frameSentAt = DateTime.now();
      _isolateSendPort!.send({
        'type': 'detect_motion',
        'yBytes': frameBytes,
        'width': width,
        'height': height,
        'motionThreshold': _motionThreshold,
        'personConfidenceThreshold': _personConfidenceThreshold,
        'fireConfidenceThreshold': _fireConfidenceThreshold,
        'fireDetectionEnabled': _fireDetectionEnabled,
        'formatGroup': rgbBytes != null ? 'rgb888' : 'gray',
        'rgbBytes': rgbBytes,
      });
    }
    return _isMotionDetected;
  }

  void _handleIsolateResult(Map result) {
    final type = result['type'] as String?;

    // The worker finished (or skipped) the frame — it can take the next one.
    if (type == 'motion_result' || type == 'frame_done') {
      _frameInFlight = false;
    }

    if (type == 'yolo_status') {
      final modelName = result['model'] as String? ?? 'person';
      final ready = result['ready'] as bool? ?? false;
      final error = result['error']?.toString();

      if (modelName == 'person') {
        _isPersonModelReady = ready;
        if (!ready) {
          print('❌ Person model unavailable in isolate: $error');
          onYoloLoadError?.call(error ?? 'unknown error');
        } else {
          print('✅ Person-detection model ready in isolate');
        }
      } else {
        _isFireModelReady = ready;
        if (!ready) {
          print('❌ Fire model unavailable in isolate: $error');
          onFireModelLoadError?.call(error ?? 'unknown error');
        } else {
          print('✅ Fire/smoke-detection model ready in isolate');
        }
      }
      return;
    }

    if (type == 'motion_result') {
      final data = result['data'];
      _processMotionResult(
        hasMotion: data['hasMotion'] as bool,
        motionPercentage: data['motionPercentage'] as double,
        isPersonMotion: data['isPersonMotion'] as bool, // pixel-diff gate signal only
        isSignificantMotion: data['isSignificantMotion'] as bool,
        modelsRan: data['modelsRan'] as bool? ?? false,
        personConfirmed: data['personConfirmed'] as bool? ?? false,
        personConfidence: (data['personConfidence'] as num?)?.toDouble() ?? 0.0,
        personBbox: (data['personBbox'] as List?)?.cast<double>() ?? const [0.0, 0.0, 1.0, 1.0],
        fireDetections: (data['fireDetections'] as List?)
                ?.map((d) => Map<String, dynamic>.from(d as Map))
                .toList() ??
            const [],
      );
    }
  }

  void _processMotionResult({
    required bool hasMotion,
    required double motionPercentage,
    required bool isPersonMotion,
    required bool isSignificantMotion,
    required bool modelsRan,
    required bool personConfirmed,
    required double personConfidence,
    required List<double> personBbox,
    required List<Map<String, dynamic>> fireDetections,
  }) {
    if (_isGracePeriodActive) return;

    if (hasMotion) {
      final modelSummary = modelsRan
          ? ' | person=${personConfidence.toStringAsFixed(2)} fire=${fireDetections.map((d) => '${d['label']}:${(d['confidence'] as double).toStringAsFixed(2)}').join(',')}'
          : '';
      print('🎥 Motion: ${motionPercentage.toStringAsFixed(2)}% | Significant: '
          '$isSignificantMotion | Gate(person-shaped): $isPersonMotion$modelSummary');
    }

    final now = DateTime.now();

    // ── Person branch: one alert per incident ─────────────────────────
    final personShouldAlert = personConfirmed ||
        (fallbackToMotionOnlyIfYoloUnavailable && !_isPersonModelReady && isPersonMotion);

    if (personShouldAlert) {
      _lastPersonSeenTime = now;
      final sinceLastAlert = now.difference(_lastPersonAlertTime).inSeconds;

      if (!_personAlertTriggered || sinceLastAlert >= PERSON_REALERT_SECONDS) {
        if (personConfirmed) {
          print('🚨🚨🚨 PERSON CONFIRMED (confidence ${personConfidence.toStringAsFixed(2)})! 🚨🚨🚨');
        } else {
          print('🚨 Motion-only fallback person alert (model unavailable) — less confident.');
        }
        _lastPersonAlertTime = now;
        _personAlertTriggered = true;

        onObjectsDetected?.call([
          {
            'label': 'person',
            'confidence': personConfirmed ? personConfidence : 0.0,
            'bbox': personBbox,
            'confirmedByModel': personConfirmed,
            'category': 'intrusion',
          }
        ]);
      }
    } else if (_personAlertTriggered &&
        now.difference(_lastPersonSeenTime).inSeconds >= PERSON_CLEAR_SECONDS) {
      _personAlertTriggered = false; // incident over; next detection alerts immediately
      print('✅ No person for ${PERSON_CLEAR_SECONDS}s — person alert re-armed.');
    }

    // ── Fire/smoke branch (independent of the person branch) ──────────
    if (_kFireDetectionEnabled &&
        fireDetections.isNotEmpty &&
        now.difference(_lastFireAlertTime).inSeconds >= FIRE_REALERT_SECONDS) {
      print('🔥🔥🔥 FIRE/SMOKE CONFIRMED: '
          '${fireDetections.map((d) => '${d['label']} (${(d['confidence'] as double).toStringAsFixed(2)})').join(', ')} 🔥🔥🔥');
      _lastFireAlertTime = now;

      onObjectsDetected?.call(
        fireDetections
            .map((d) => {
                  ...d,
                  'confirmedByModel': true,
                  'category': 'fire',
                })
            .toList(),
      );
    }

    if (_isMotionDetected != hasMotion) {
      _isMotionDetected = hasMotion;
      onMotionDetected?.call(_isMotionDetected);
    }

  }

  void setMotionDetectionEnabled(bool enabled) => _motionDetectionEnabled = enabled;

  /// Now actually wired to the fire model — when false, the fire model is
  /// skipped entirely on gate-open (real CPU/battery saving), not just a
  /// display toggle.
  void setFireDetectionEnabled(bool enabled) =>
      _fireDetectionEnabled = enabled && _kFireDetectionEnabled;

  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }

  /// Minimum person-model confidence (0-1) required to confirm a person and
  /// fire an alert.
  void setYoloConfidenceThreshold(double threshold) {
    _personConfidenceThreshold = threshold.clamp(0.0, 1.0);
  }

  /// Minimum fire/smoke-model confidence (0-1) required to confirm a
  /// detection and fire an alert. Independent from the person threshold.
  void setFireConfidenceThreshold(double threshold) {
    _fireConfidenceThreshold = threshold.clamp(0.0, 1.0);
  }

  /// Minimum time between model inference passes (covers BOTH models
  /// together, since they now share one gate-open event), regardless of
  /// how often the pixel-diff gate opens. This is the hard cap on
  /// worst-case battery cost under continuous motion.
  void setMinModelIntervalMs(int milliseconds) {
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({
        'type': 'set_model_interval',
        'intervalMs': milliseconds,
      });
    }
  }

  Future<void> terminateIsolate() async {
    cancelGracePeriod();
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({'type': 'dispose'});
      await Future.delayed(const Duration(milliseconds: 80));
    }
    _isIsolateReady = false;
    _isPersonModelReady = false;
    _isFireModelReady = false;
    _isolateSendPort = null;
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;

    _receivePort?.close();
    _receivePort = null;
    print('💀 Background motion isolate closed safely.');
  }

  void reset() {
    cancelGracePeriod();
    _isMotionDetected = false;
    _frameInFlight = false;
    _personAlertTriggered = false;
    _lastPersonAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
    _lastPersonSeenTime = DateTime.fromMillisecondsSinceEpoch(0);
    _lastFireAlertTime = DateTime.fromMillisecondsSinceEpoch(0);
    _frameCounter = 0;
  }

  void dispose() {
    terminateIsolate();
    reset();
  }
}

/// One letterbox-resize's worth of geometry, kept around so a model's output
/// coordinates (in 640x640 letterboxed space) can be mapped back to
/// normalized coordinates in the original frame.
class _LetterboxParams {
  final double scale;
  final int padX;
  final int padY;
  final int origWidth;
  final int origHeight;
  _LetterboxParams(this.scale, this.padX, this.padY, this.origWidth, this.origHeight);
}

class _Detection {
  final String label;
  final double confidence;
  final List<double> bbox;
  _Detection(this.label, this.confidence, this.bbox);
}

class _MotionDetectorWorker {
  Uint8List? _previousYPlane;
  bool _forceBaselineReset = true;

  Interpreter? _personInterpreter;
  Interpreter? _fireInterpreter;

  // Preallocated, reused output buffers — built once per model on first
  // use, then passed into interpreter.run() again on every subsequent
  // call. Avoids reallocating a several-hundred-thousand-element nested
  // structure on every single inference.
  List? _personOutputBuffer;
  List? _fireOutputBuffer;

  DateTime _lastModelRun = DateTime.now().subtract(const Duration(seconds: 10));
  // Shared throttle covering BOTH models together (one gate-open event runs
  // both, once) — bounds worst-case isolate CPU even under continuous
  // motion. Mutable via 'set_model_interval'.
  int _minModelIntervalMs = 400;

  _MotionDetectorWorker(Uint8List personBytes, Uint8List fireBytes, SendPort mainSendPort) {
    print('🔧 [Worker] build: simple-gate v2 (motion => run person+fire)');
    _personInterpreter = _loadInterpreter(personBytes, 'person', mainSendPort);
    _fireInterpreter = _kFireDetectionEnabled
        ? _loadInterpreter(fireBytes, 'fire', mainSendPort)
        : null;
  }

  Interpreter? _loadInterpreter(Uint8List bytes, String label, SendPort mainSendPort) {
    if (bytes.isEmpty) {
      mainSendPort.send({
        'type': 'yolo_status',
        'model': label,
        'ready': false,
        'error': 'Empty model bytes (asset failed to load on main isolate).',
      });
      return null;
    }
    try {
      // threads=1 each: the two models run sequentially within one gate-open
      // event, never concurrently, so there's no benefit to letting either
      // spin up multiple native threads — keeping it at 1 keeps this
      // background feature's worst-case CPU footprint modest relative to
      // the foreground app/UI.
      final interpreter = Interpreter.fromBuffer(
        bytes,
        options: InterpreterOptions()..threads = 1,
      );
      try {
        interpreter.allocateTensors();
        final inT = interpreter.getInputTensor(0);
        final outT = interpreter.getOutputTensor(0);
        print('🧠 [$label] input ${inT.shape} ${inT.type} | output ${outT.shape} ${outT.type} '
            '| #inputs=${interpreter.getInputTensors().length} '
            '#outputs=${interpreter.getOutputTensors().length}');
      } catch (e) {
        print('⚠️ [$label] tensor diagnostics failed: $e');
      }
      mainSendPort.send({'type': 'yolo_status', 'model': label, 'ready': true});
      return interpreter;
    } catch (e) {
      mainSendPort.send({'type': 'yolo_status', 'model': label, 'ready': false, 'error': e.toString()});
      return null;
    }
  }

  Map? processFrame(Map message) {
    final type = message['type'] as String?;

    if (type == 'dispose') {
      _personInterpreter?.close();
      _personInterpreter = null;
      _fireInterpreter?.close();
      _fireInterpreter = null;
      return null;
    }

    if (type == 'reset_baseline') {
      _forceBaselineReset = true;
      return null;
    }

    if (type == 'set_model_interval') {
      _minModelIntervalMs = message['intervalMs'] as int? ?? _minModelIntervalMs;
      return null;
    }

    if (type == 'detect_motion') {
      final currentYPlane = message['yBytes'] as Uint8List;
      final motionThreshold = message['motionThreshold'] as double? ?? 8.0;
      final personConfidenceThreshold = message['personConfidenceThreshold'] as double? ?? 0.5;
      final fireConfidenceThreshold = message['fireConfidenceThreshold'] as double? ?? 0.5;
      final fireDetectionEnabled = message['fireDetectionEnabled'] as bool? ?? true;
      final width = message['width'] as int;
      final height = message['height'] as int;
      final yRowStride = message['yRowStride'] as int? ?? width;
      final yPixelStride = message['yPixelStride'] as int? ?? 1;

      // ── Stage 1: cheap pixel-diff gate ─────────────────────────────────
      if (_forceBaselineReset ||
          _previousYPlane == null ||
          _previousYPlane!.length != currentYPlane.length) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
        _forceBaselineReset = false;
        return null;
      }

      int changedPixels = 0;
      int significantChangedPixels = 0;
      int totalSamples = 0;

      const int colStep = 4;
      for (int row = 0; row < height; row++) {
        final rowBase = row * yRowStride;
        for (int col = 0; col < width; col += colStep) {
          final idx = rowBase + col * yPixelStride;
          if (idx >= currentYPlane.length || idx >= _previousYPlane!.length) continue;

          final diff = (currentYPlane[idx] - _previousYPlane![idx]).abs();
          totalSamples++;

          if (diff > 12) {
            changedPixels++;
            if (diff > 35) {
              significantChangedPixels++;
            }
          }
        }
      }

      final rawPercentage = totalSamples == 0 ? 0.0 : (changedPixels / totalSamples) * 100;
      final significantPercentage =
          totalSamples == 0 ? 0.0 : (significantChangedPixels / totalSamples) * 100;

      double normalizedPercentage = rawPercentage;
      if (rawPercentage >= 0.4 && rawPercentage < 5.0) {
        normalizedPercentage = rawPercentage * 4.0;
      }

      // Simple gate: any motion above the threshold runs person + fire detection.
      final hasMotion = normalizedPercentage > motionThreshold;
      final isSignificantMotion = significantPercentage > 0.15;
      final gateOpen = hasMotion;

      // Always compare against the previous frame. (The old logic froze the
      // baseline while "motion" was active, so after the phone moved or the
      // exposure shifted it stayed stuck at ~90% "motion" forever.)
      _previousYPlane = Uint8List.fromList(currentYPlane);

      // ── Stage 2: shared preprocessing + both models, only if gate open ─
      bool modelsRan = false;
      bool personConfirmed = false;
      double personConfidence = 0.0;
      List<double> personBbox = const [0.0, 0.0, 1.0, 1.0];
      List<Map<String, dynamic>> fireDetections = const [];

      final anyModelAvailable =
          _personInterpreter != null || (fireDetectionEnabled && _fireInterpreter != null);

      final canRunModels = gateOpen &&
          anyModelAvailable &&
          DateTime.now().difference(_lastModelRun).inMilliseconds >= _minModelIntervalMs;

      if (canRunModels) {
        _lastModelRun = DateTime.now();
        modelsRan = true;
        try {
          final formatGroup = message['formatGroup'] as String? ?? 'gray';

          // Shared decode+letterbox pass — this is the expensive part, and
          // both models below reuse it instead of each doing their own.
          final prepared = _prepareYoloInput(
            formatGroup: formatGroup,
            width: width,
            height: height,
            yBytes: currentYPlane,
            yRowStride: yRowStride,
            yPixelStride: yPixelStride,
            uBytes: message['uBytes'] as Uint8List?,
            vBytes: message['vBytes'] as Uint8List?,
            uvRowStride: message['uvRowStride'] as int? ?? (width ~/ 2),
            uvPixelStride: message['uvPixelStride'] as int? ?? 1,
            bgraBytes: message['bgraBytes'] as Uint8List?,
            bgraRowStride: message['bgraRowStride'] as int? ?? (width * 4),
            rgbBytes: message['rgbBytes'] as Uint8List?,
          );
          final input = prepared.$1;
          final lb = prepared.$2;

          if (_personInterpreter != null) {
            final results = _runModel(
              'person',
              _personInterpreter!,
              input,
              lb,
              numClasses: _kPersonNumClasses,
              classIndices: const [_kPersonClassIndex],
              classNames: const {0: 'person'},
              confidenceThreshold: personConfidenceThreshold,
            );
            if (results.isNotEmpty) {
              personConfirmed = true;
              personConfidence = results.first.confidence;
              personBbox = results.first.bbox;
            }
          }

          if (fireDetectionEnabled && _fireInterpreter != null) {
            final results = _runModel(
              'fire',
              _fireInterpreter!,
              input,
              lb,
              numClasses: _kFireNumClasses,
              classIndices: const [_kFireClassIndex], // fire only — smoke (class 0) is ignored
              classNames: _kFireClassNames,
              confidenceThreshold: fireConfidenceThreshold,
            );
            fireDetections = results
                .map((d) => {
                      'label': d.label,
                      'confidence': d.confidence,
                      'bbox': d.bbox,
                    })
                .toList();
          }
        } catch (e, st) {
          // Inference failure on this one frame shouldn't take down the
          // isolate — log it, treat this frame as unconfirmed, move on.
          print('❌ [Worker] frame processing failed: $e\n$st');
        }
      }

      return {
        'type': 'motion_result',
        'data': {
          'hasMotion': hasMotion,
          'motionPercentage': normalizedPercentage,
          'isPersonMotion': gateOpen,
          'isSignificantMotion': isSignificantMotion,
          'modelsRan': modelsRan,
          'personConfirmed': personConfirmed,
          'personConfidence': personConfidence,
          'personBbox': personBbox,
          'fireDetections': fireDetections,
        }
      };
    }
    return null;
  }

  /// Decodes+letterbox-resizes the raw frame straight into a [1,3,640,640]
  /// NCHW float32 layout (channel-planar — R plane, then G plane, then B
  /// plane) in a single pass, matching BOTH models' real input tensor shape
  /// as confirmed by inspecting their actual .tflite flatbuffers. Shared
  /// across both models below rather than done twice.
  (Float32List, _LetterboxParams) _prepareYoloInput({
    required String formatGroup,
    required int width,
    required int height,
    required Uint8List yBytes,
    required int yRowStride,
    required int yPixelStride,
    Uint8List? uBytes,
    Uint8List? vBytes,
    int uvRowStride = 0,
    int uvPixelStride = 1,
    Uint8List? bgraBytes,
    int bgraRowStride = 0,
    Uint8List? rgbBytes,
  }) {
    const target = _kInputSize;
    final planeSize = target * target;
    final input = Float32List(planeSize * 3);

    final scale = min(target / width, target / height);
    final scaledW = (width * scale).round();
    final scaledH = (height * scale).round();
    final padX = ((target - scaledW) / 2).round();
    final padY = ((target - scaledH) / 2).round();

    // Letterbox pad value (114/255), uniform across the whole buffer
    // regardless of channel layout.
    input.fillRange(0, input.length, 114.0 / 255.0);

    for (int ty = 0; ty < scaledH; ty++) {
      final srcY = (ty / scale).floor().clamp(0, height - 1);
      for (int tx = 0; tx < scaledW; tx++) {
        final srcX = (tx / scale).floor().clamp(0, width - 1);

        double r, g, b;
        if (formatGroup == 'rgb888' && rgbBytes != null) {
          final idx = (srcY * width + srcX) * 3;
          if (idx + 2 >= rgbBytes.length) continue;
          r = rgbBytes[idx].toDouble();
          g = rgbBytes[idx + 1].toDouble();
          b = rgbBytes[idx + 2].toDouble();
        } else if (formatGroup == 'bgra8888' && bgraBytes != null) {
          final idx = srcY * bgraRowStride + srcX * 4;
          if (idx + 2 >= bgraBytes.length) continue;
          b = bgraBytes[idx].toDouble();
          g = bgraBytes[idx + 1].toDouble();
          r = bgraBytes[idx + 2].toDouble();
        } else if (formatGroup == 'yuv420' && uBytes != null && vBytes != null) {
          final yIdx = srcY * yRowStride + srcX * yPixelStride;
          if (yIdx >= yBytes.length) continue;
          final cy = srcY ~/ 2;
          final cx = srcX ~/ 2;
          final uIdx = cy * uvRowStride + cx * uvPixelStride;
          final vIdx = cy * uvRowStride + cx * uvPixelStride;
          if (uIdx >= uBytes.length || vIdx >= vBytes.length) continue;
          final yVal = yBytes[yIdx].toDouble();
          final uVal = uBytes[uIdx].toDouble() - 128.0;
          final vVal = vBytes[vIdx].toDouble() - 128.0;
          r = yVal + 1.402 * vVal;
          g = yVal - 0.344136 * uVal - 0.714136 * vVal;
          b = yVal + 1.772 * uVal;
        } else {
          final yIdx = srcY * yRowStride + srcX * yPixelStride;
          if (yIdx >= yBytes.length) continue;
          final yVal = yBytes[yIdx].toDouble();
          r = g = b = yVal;
        }

        final outX = padX + tx;
        final outY = padY + ty;
        if (outX < 0 || outX >= target || outY < 0 || outY >= target) continue;

        // NCHW: channel-planar, not interleaved. Plane order R, G, B.
        final spatialIdx = outY * target + outX;
        input[spatialIdx] = r.clamp(0, 255) / 255.0;
        input[planeSize + spatialIdx] = g.clamp(0, 255) / 255.0;
        input[2 * planeSize + spatialIdx] = b.clamp(0, 255) / 255.0;
      }
    }

    return (input, _LetterboxParams(scale, padX, padY, width, height));
  }

  /// Runs one model against the shared prepared input and returns every
  /// class (from [classIndices]) whose best-scoring anchor clears
  /// [confidenceThreshold]. Only decodes the single best anchor per class —
  /// sufficient for a yes/no "is this present" gate per class. Drawing
  /// every detected instance (not just gating one alert per class) would
  /// need proper multi-box NMS on top of this.
  List<_Detection> _runModel(
    String modelKind,
    Interpreter interpreter,
    Float32List input,
    _LetterboxParams lb, {
    required int numClasses,
    required List<int> classIndices,
    required Map<int, String> classNames,
    required double confidenceThreshold,
  }) {
    final totalChannels = 4 + numClasses;
    final inputTensor = input.reshape([1, 3, _kInputSize, _kInputSize]); // NCHW

    List output;
    if (modelKind == 'person') {
      _personOutputBuffer ??=
          List.filled(totalChannels * _kNumAnchors, 0.0).reshape([1, totalChannels, _kNumAnchors]);
      output = _personOutputBuffer!;
    } else {
      _fireOutputBuffer ??=
          List.filled(totalChannels * _kNumAnchors, 0.0).reshape([1, totalChannels, _kNumAnchors]);
      output = _fireOutputBuffer!;
    }

    try {
      interpreter.run(inputTensor, output);
    } catch (e) {
      print('❌ [$modelKind] interpreter.run failed: $e');
      try {
        interpreter.allocateTensors(); // recover from a bad tensor state
      } catch (_) {}
      return const <_Detection>[];
    }

    final channels = output[0] as List; // [totalChannels][8400]
    final results = <_Detection>[];

    for (final classIdx in classIndices) {
      final row = channels[4 + classIdx] as List;
      double bestScore = 0.0;
      int bestAnchor = -1;
      for (int a = 0; a < _kNumAnchors; a++) {
        final score = (row[a] as num).toDouble();
        if (score > bestScore) {
          bestScore = score;
          bestAnchor = a;
        }
      }

      if (bestAnchor < 0 || bestScore < confidenceThreshold) continue;

      final cx = (channels[0][bestAnchor] as num).toDouble();
      final cy = (channels[1][bestAnchor] as num).toDouble();
      final w = (channels[2][bestAnchor] as num).toDouble();
      final h = (channels[3][bestAnchor] as num).toDouble();

      final x1 = ((cx - w / 2) - lb.padX) / lb.scale;
      final y1 = ((cy - h / 2) - lb.padY) / lb.scale;
      final x2 = ((cx + w / 2) - lb.padX) / lb.scale;
      final y2 = ((cy + h / 2) - lb.padY) / lb.scale;

      results.add(_Detection(
        classNames[classIdx] ?? 'class_$classIdx',
        bestScore,
        [
          (x1 / lb.origWidth).clamp(0.0, 1.0),
          (y1 / lb.origHeight).clamp(0.0, 1.0),
          (x2 / lb.origWidth).clamp(0.0, 1.0),
          (y2 / lb.origHeight).clamp(0.0, 1.0),
        ],
      ));
    }

    return results;
  }
}

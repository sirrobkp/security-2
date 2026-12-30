import 'dart:async';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import 'zone_service.dart';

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

// Fire detection runs, but a single fire detection is NOT an alert by itself.
// It is only a CANDIDATE: HomeModeService double-checks it (see the
// _kFireVerify* constants below) and only emits a fire alert once follow-up
// frames confirm it. (Admin approval in DetectionProvider is temporarily
// bypassed via its _requireFireApproval flag, so this double check is what
// stands between a detection and an alarm.)
// Set to false to stop loading/running the fire model entirely.
const bool _kFireDetectionEnabled = true;

const int _kFireNumClasses = 2;
// Confirmed from the actual export log for this checkpoint — not read from
// the .tflite file itself (class names aren't stored in the tensors), so
// re-verify this mapping if you ever retrain/re-export the fire model.
const Map<int, String> _kFireClassNames = {0: 'smoke', 1: 'fire'};
// Only this class is ever evaluated/reported; 'smoke' (0) is deliberately ignored.
const int _kFireClassIndex = 1;

// Multi-detection decoding. The zone check must see EVERY person/fire the
// model found, not just the top scorer — otherwise a confident person
// outside the zone could hide a lower-scoring one inside it.
const int _kMaxDetectionsPerClass = 6;
const int _kMaxCandidatesExamined = 150;
const double _kNmsIou = 0.5; // boxes overlapping more than this are one object

// ── Fire double-check (replaces the admin approval step) ─────────────────
// After a first fire detection (the "candidate"), the worker is forced to
// re-run the fire model on FRESH frames — even if the motion gate is closed,
// since a steady flame barely moves — and the candidate is only promoted to
// an alert if ALL of these hold:
//   1. PERSISTENCE: at least _kFireVerifyRequiredHits later frames detect fire
//      again, within _kFireVerifyWindowSeconds, with no more than
//      _kFireVerifyMaxMisses analyzed frames that fail to.
//   2. SPATIAL CONSISTENCY: each re-detection sits near the candidate's
//      position (center drift <= _kFireVerifyMaxCenterDrift of the frame).
//      A one-frame glitch that jumps around the image won't pass.
//   3. FLICKER: the detected region's brightness must actually change between
//      frames. Real flames flicker; the classic false positives (red lamp,
//      orange sunset glow, red clothing, a fire-colored object) are static.
// These numbers are sensible starting points, NOT tuned against real footage
// from your camera. The logs print the measured values ("🔎 [FireVerify]") so
// you can tune them. If real fires get rejected in testing, set
// _kFireRequireFlicker to false first (the most likely culprit).
const int _kFireVerifyWindowSeconds = 8;
const int _kFireVerifyRequiredHits = 3;
const int _kFireVerifyMaxMisses = 2;
const double _kFireVerifyMaxCenterDrift = 0.25;
const bool _kFireRequireFlicker = true;
const double _kFireMinFlicker = 6.0; // mean |luma diff| (0-255) inside the box
const int _kFireFlickerPairsRequired = 2;
// After a rejected candidate, wait this long before starting another check,
// so one static false positive doesn't re-trigger verification forever.
const int _kFireRejectCooldownSeconds = 20;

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

  // Fire double-check state (see the _kFireVerify* constants).
  bool _fireVerifyActive = false;
  List<double>? _fireCandidateBbox;
  final List<double> _fireVerifyConfidences = [];
  int _fireVerifyHits = 0;
  int _fireVerifyMisses = 0;
  int _fireFlickerMeasured = 0;
  int _fireFlickerPassed = 0;
  List<double> _fireLatestBbox = const [0.0, 0.0, 1.0, 1.0];
  Timer? _fireVerifyTimer;
  DateTime _lastFireRejectedTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastOutsideZoneLog = DateTime.fromMillisecondsSinceEpoch(0);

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
    _cancelFireVerification();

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
        'forceFireCheck': _fireVerifyActive,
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
        'forceFireCheck': _fireVerifyActive,
        'formatGroup': rgbBytes != null ? 'rgb888' : 'gray',
        'rgbBytes': rgbBytes,
      });
    }
    return _isMotionDetected;
  }

  /// RTSP path: [encodedBytes] is an encoded image (the PNG that VLC's
  /// takeSnapshot() returns). It is decoded to real RGB inside the worker
  /// isolate, so both models get color input and the UI thread does no
  /// image work. Callers already throttle snapshot capture, so the
  /// every-Nth-frame skip used for the phone camera is not applied here.
  bool detectMotionFromEncoded(Uint8List encodedBytes) {
    if (!_motionDetectionEnabled || _isGracePeriodActive) return false;

    if (_isIsolateReady && _isolateSendPort != null) {
      if (_isolateBusy()) return _isMotionDetected;
      _frameInFlight = true;
      _frameSentAt = DateTime.now();
      _isolateSendPort!.send({
        'type': 'detect_motion',
        'formatGroup': 'encoded',
        'encodedBytes': encodedBytes,
        'motionThreshold': _motionThreshold,
        'personConfidenceThreshold': _personConfidenceThreshold,
        'fireConfidenceThreshold': _fireConfidenceThreshold,
        'fireDetectionEnabled': _fireDetectionEnabled,
        'forceFireCheck': _fireVerifyActive,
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
        personDetections: (data['personDetections'] as List?)
                ?.map((d) => Map<String, dynamic>.from(d as Map))
                .toList() ??
            const [],
        fireDetections: (data['fireDetections'] as List?)
                ?.map((d) => Map<String, dynamic>.from(d as Map))
                .toList() ??
            const [],
        fireRan: data['fireRan'] as bool? ?? false,
        fireFlicker: (data['fireFlicker'] as num?)?.toDouble() ?? -1.0,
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
    required List<Map<String, dynamic>> personDetections,
    required List<Map<String, dynamic>> fireDetections,
    required bool fireRan,
    required double fireFlicker,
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

    // ── Detection zone ─────────────────────────────────────────────────
    // Only detections inside the user's zone may raise an alert. With no
    // active zone, isInside() is always true and nothing changes.
    final zones = ZoneService.instance;
    if (modelsRan) {
      zones.reportDetections(persons: personDetections, fires: fireDetections);
    }

    // Test EVERY person the model found, so one standing outside the zone
    // can't mask another inside it.
    Map<String, dynamic>? bestPerson;
    for (final d in personDetections) {
      final inside = zones.isInside((d['bbox'] as List).cast<double>(), isFire: false);
      if (!inside) continue;
      if (bestPerson == null ||
          (d['confidence'] as double) > (bestPerson['confidence'] as double)) {
        bestPerson = d;
      }
    }
    final personInZone = bestPerson != null;
    // Non-null copies (Dart won't promote bestPerson through personInZone).
    final double bestPersonConf =
        bestPerson == null ? 0.0 : (bestPerson['confidence'] as double);
    final List<double> bestPersonBox = bestPerson == null
        ? personBbox
        : (bestPerson['bbox'] as List).cast<double>();
    if (personDetections.isNotEmpty && !personInZone) {
      _logOutsideZone('person');
    }

    // ── Person branch: one alert per incident ─────────────────────────
    // (If the person model is unavailable there is no box to test against
    // the zone, so the optional motion-only fallback can't be zone-filtered.)
    final personShouldAlert = personInZone ||
        (fallbackToMotionOnlyIfYoloUnavailable && !_isPersonModelReady && isPersonMotion);

    if (personShouldAlert) {
      _lastPersonSeenTime = now;
      final sinceLastAlert = now.difference(_lastPersonAlertTime).inSeconds;

      if (!_personAlertTriggered || sinceLastAlert >= PERSON_REALERT_SECONDS) {
        if (personInZone) {
          print('🚨🚨🚨 PERSON CONFIRMED${zones.isActive ? ' IN ZONE' : ''} '
              '(confidence ${bestPersonConf.toStringAsFixed(2)})! 🚨🚨🚨');
        } else {
          print('🚨 Motion-only fallback person alert (model unavailable) — less confident.');
        }
        _lastPersonAlertTime = now;
        _personAlertTriggered = true;

        onObjectsDetected?.call([
          {
            'label': 'person',
            'confidence': bestPersonConf,
            'bbox': bestPersonBox,
            'confirmedByModel': personInZone,
            'category': 'intrusion',
          }
        ]);
      }
    } else if (_personAlertTriggered &&
        now.difference(_lastPersonSeenTime).inSeconds >= PERSON_CLEAR_SECONDS) {
      _personAlertTriggered = false; // incident over; next detection alerts immediately
      print('✅ No person for ${PERSON_CLEAR_SECONDS}s — person alert re-armed.');
    }

    // ── Fire branch (independent of the person branch) ────────────────
    // A fire detection is only a CANDIDATE here; the alert is emitted by
    // _evaluateFireVerification once the double check passes.
    if (_kFireDetectionEnabled && _fireDetectionEnabled) {
      if (!_fireVerifyActive) {
        // Only a fire INSIDE the zone may start the double check, so a flame
        // elsewhere in view doesn't even cost the extra inference.
        final firesInZone = fireDetections
            .where((d) => zones.isInside((d['bbox'] as List).cast<double>(), isFire: true))
            .toList();
        if (fireDetections.isNotEmpty && firesInZone.isEmpty) {
          _logOutsideZone('fire');
        }
        final canStart = firesInZone.isNotEmpty &&
            now.difference(_lastFireAlertTime).inSeconds >= FIRE_REALERT_SECONDS &&
            now.difference(_lastFireRejectedTime).inSeconds >= _kFireRejectCooldownSeconds;
        if (canStart) {
          _startFireVerification(firesInZone.first);
        }
      } else if (fireRan) {
        _recordFireVerificationFrame(fireDetections, fireFlicker);
      }
    }

    if (_isMotionDetected != hasMotion) {
      _isMotionDetected = hasMotion;
      onMotionDetected?.call(_isMotionDetected);
    }

  }

  /// Logs "detected but outside the zone" at most every 5s so it can't spam.
  void _logOutsideZone(String what) {
    final now = DateTime.now();
    if (now.difference(_lastOutsideZoneLog).inSeconds < 5) return;
    _lastOutsideZoneLog = now;
    print('🙈 $what detected OUTSIDE the detection zone — ignored, no alert.');
  }

  // ── Fire double-check ──────────────────────────────────────────────────

  void _startFireVerification(Map<String, dynamic> candidate) {
    final bbox = (candidate['bbox'] as List).cast<double>();
    final conf = (candidate['confidence'] as double);

    _fireVerifyActive = true;
    _fireCandidateBbox = bbox;
    _fireLatestBbox = bbox;
    _fireVerifyConfidences
      ..clear()
      ..add(conf);
    _fireVerifyHits = 0;
    _fireVerifyMisses = 0;
    _fireFlickerMeasured = 0;
    _fireFlickerPassed = 0;

    // The window is a hard stop even if no more frames ever arrive.
    _fireVerifyTimer?.cancel();
    _fireVerifyTimer = Timer(
      const Duration(seconds: _kFireVerifyWindowSeconds),
      () => _finishFireVerification(timedOut: true),
    );

    print('🔎 [FireVerify] fire candidate (${conf.toStringAsFixed(2)}) — double-checking '
        'for up to ${_kFireVerifyWindowSeconds}s before alerting...');
  }

  void _recordFireVerificationFrame(List<Map<String, dynamic>> fireDetections, double flicker) {
    final candidate = _fireCandidateBbox;
    if (candidate == null) return;

    // Find a detection near the candidate's position.
    Map<String, dynamic>? match;
    double matchDrift = 0;
    for (final d in fireDetections) {
      final bbox = (d['bbox'] as List).cast<double>();
      final drift = _centerDistance(candidate, bbox);
      if (drift <= _kFireVerifyMaxCenterDrift && (match == null || drift < matchDrift)) {
        match = d;
        matchDrift = drift;
      }
    }

    if (match == null) {
      _fireVerifyMisses++;
      print('🔎 [FireVerify] frame: no consistent fire '
          '(hits=$_fireVerifyHits misses=$_fireVerifyMisses/$_kFireVerifyMaxMisses)');
    } else {
      _fireVerifyHits++;
      _fireVerifyConfidences.add(match['confidence'] as double);
      _fireLatestBbox = (match['bbox'] as List).cast<double>();
      // Use THIS box's own flicker (several fires can be in view).
      final matchFlicker = (match['flicker'] as num?)?.toDouble() ?? flicker;
      if (matchFlicker >= 0) {
        _fireFlickerMeasured++;
        if (matchFlicker >= _kFireMinFlicker) _fireFlickerPassed++;
      }
      print('🔎 [FireVerify] frame: fire re-detected '
          '(conf=${(match['confidence'] as double).toStringAsFixed(2)}, '
          'drift=${matchDrift.toStringAsFixed(2)}, '
          'flicker=${matchFlicker < 0 ? 'n/a' : matchFlicker.toStringAsFixed(1)}) '
          'hits=$_fireVerifyHits/$_kFireVerifyRequiredHits');
    }

    _evaluateFireVerification();
  }

  void _evaluateFireVerification() {
    if (!_fireVerifyActive) return;

    if (_fireVerifyMisses > _kFireVerifyMaxMisses) {
      _finishFireVerification(timedOut: false, tooManyMisses: true);
      return;
    }

    if (_fireVerifyHits >= _kFireVerifyRequiredHits) {
      _finishFireVerification(timedOut: false);
    }
  }

  /// Decides the outcome. Called when enough hits arrived, too many misses
  /// accumulated, or the window timer fired.
  void _finishFireVerification({required bool timedOut, bool tooManyMisses = false}) {
    if (!_fireVerifyActive) return;

    final persistenceOk = _fireVerifyHits >= _kFireVerifyRequiredHits;

    // Flicker: if it genuinely couldn't be measured (no usable previous
    // frame), don't punish the candidate for it — but say so in the log.
    bool flickerOk = true;
    String flickerNote = 'disabled';
    if (_kFireRequireFlicker) {
      if (_fireFlickerMeasured == 0) {
        flickerNote = 'not measurable (skipped)';
      } else {
        final needed = _fireFlickerMeasured < _kFireFlickerPairsRequired
            ? _fireFlickerMeasured
            : _kFireFlickerPairsRequired;
        flickerOk = _fireFlickerPassed >= needed;
        flickerNote = '$_fireFlickerPassed/$_fireFlickerMeasured frames flickered '
            '(need $needed)';
      }
    }

    final insideZone = ZoneService.instance.isInside(_fireLatestBbox, isFire: true);
    final verified = persistenceOk && flickerOk && insideZone;
    final confidences = List<double>.from(_fireVerifyConfidences);
    final avgConfidence = confidences.isEmpty
        ? 0.0
        : confidences.reduce((a, b) => a + b) / confidences.length;
    final bbox = _fireLatestBbox;
    final hits = _fireVerifyHits;

    _fireVerifyTimer?.cancel();
    _fireVerifyTimer = null;
    _fireVerifyActive = false;
    _fireCandidateBbox = null;
    _fireVerifyConfidences.clear();

    if (verified) {
      print('🔥🔥🔥 FIRE VERIFIED — hits=$hits, flicker: $flickerNote, '
          'avg conf=${avgConfidence.toStringAsFixed(2)} 🔥🔥🔥');
      _lastFireAlertTime = DateTime.now();
      onObjectsDetected?.call([
        {
          'label': 'fire',
          'confidence': avgConfidence,
          'bbox': bbox,
          'confirmedByModel': true,
          'verified': true,
          'verifyHits': hits,
          'category': 'fire',
        }
      ]);
    } else {
      final reason = !persistenceOk
          ? (tooManyMisses
              ? 'fire was not re-detected consistently'
              : (timedOut
                  ? 'only $hits/$_kFireVerifyRequiredHits confirmations in the window'
                  : 'not enough confirmations'))
          : (!flickerOk
              ? 'region did not flicker like a flame ($flickerNote)'
              : 'the fire is outside the detection zone');
      print('✅ [FireVerify] candidate REJECTED as a likely false alarm — $reason. '
          'No alert sent.');
      _lastFireRejectedTime = DateTime.now();
    }
  }

  void _cancelFireVerification() {
    _fireVerifyTimer?.cancel();
    _fireVerifyTimer = null;
    _fireVerifyActive = false;
    _fireCandidateBbox = null;
    _fireVerifyConfidences.clear();
    _fireVerifyHits = 0;
    _fireVerifyMisses = 0;
  }

  /// Distance between two normalized boxes' centers (0 = identical position).
  double _centerDistance(List<double> a, List<double> b) {
    final ax = (a[0] + a[2]) / 2, ay = (a[1] + a[3]) / 2;
    final bx = (b[0] + b[2]) / 2, by = (b[1] + b[3]) / 2;
    final dx = ax - bx, dy = ay - by;
    return sqrt(dx * dx + dy * dy);
  }

  void setMotionDetectionEnabled(bool enabled) => _motionDetectionEnabled = enabled;

  /// Now actually wired to the fire model — when false, the fire model is
  /// skipped entirely on gate-open (real CPU/battery saving), not just a
  /// display toggle.
  void setFireDetectionEnabled(bool enabled) {
    _fireDetectionEnabled = enabled && _kFireDetectionEnabled;
    if (!_fireDetectionEnabled) _cancelFireVerification();
  }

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
    _cancelFireVerification();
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
    _lastFireRejectedTime = DateTime.fromMillisecondsSinceEpoch(0);
    _cancelFireVerification();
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

  // The luma plane (and its geometry) from the last frame the FIRE model ran
  // on — used to measure whether a detected region flickers between frames.
  Uint8List? _lastFireCheckY;
  int _lastFireCheckWidth = 0;
  int _lastFireCheckHeight = 0;
  int _lastFireCheckRowStride = 0;
  int _lastFireCheckPixelStride = 1;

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
      // Encoded frames (RTSP snapshots) are decoded here, off the UI thread,
      // into a real RGB buffer plus a luma plane for the motion gate.
      final Uint8List currentYPlane;
      final int width;
      final int height;
      Uint8List? decodedRgb;
      if (message['formatGroup'] == 'encoded') {
        final decoded = _decodeEncodedFrame(message['encodedBytes'] as Uint8List);
        if (decoded == null) return null; // undecodable frame — main side acks it
        currentYPlane = decoded.y;
        width = decoded.w;
        height = decoded.h;
        decodedRgb = decoded.rgb;
      } else {
        currentYPlane = message['yBytes'] as Uint8List;
        width = message['width'] as int;
        height = message['height'] as int;
      }
      final motionThreshold = message['motionThreshold'] as double? ?? 8.0;
      final personConfidenceThreshold = message['personConfidenceThreshold'] as double? ?? 0.5;
      final fireConfidenceThreshold = message['fireConfidenceThreshold'] as double? ?? 0.5;
      final fireDetectionEnabled = message['fireDetectionEnabled'] as bool? ?? true;
      final forceFireCheck = message['forceFireCheck'] as bool? ?? false;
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
      List<Map<String, dynamic>> personDetections = const [];
      bool fireRan = false;
      double fireFlicker = -1.0;

      // Person detection still needs the motion gate. Fire detection runs on
      // the gate too, but ALSO whenever the service asks for a verification
      // frame (forceFireCheck) — a steady flame barely moves, so waiting for
      // pixel motion would starve the double check.
      final runPerson = gateOpen && _personInterpreter != null;
      final runFire = (gateOpen || forceFireCheck) &&
          fireDetectionEnabled &&
          _fireInterpreter != null;

      final canRunModels = (runPerson || runFire) &&
          DateTime.now().difference(_lastModelRun).inMilliseconds >= _minModelIntervalMs;

      if (canRunModels) {
        _lastModelRun = DateTime.now();
        modelsRan = true;
        try {
          final formatGroup =
              decodedRgb != null ? 'rgb888' : (message['formatGroup'] as String? ?? 'gray');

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
            rgbBytes: decodedRgb ?? message['rgbBytes'] as Uint8List?,
          );
          final input = prepared.$1;
          final lb = prepared.$2;

          if (runPerson) {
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
              personDetections = results
                  .map((d) => {
                        'label': d.label,
                        'confidence': d.confidence,
                        'bbox': d.bbox,
                      })
                  .toList();
            }
          }

          if (runFire) {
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
            fireRan = true;
            // Flicker, measured PER box: how much did that region's brightness
            // change since the previous frame the fire model ran on? Static
            // red/orange objects score ~0 (sensor noise only); real flames
            // fluctuate. Per-box so the main side can use the flicker of the
            // exact fire it is tracking.
            final withFlicker = <Map<String, dynamic>>[];
            for (final d in results) {
              final f = _measureFlicker(
                d.bbox,
                currentYPlane,
                width,
                height,
                yRowStride,
                yPixelStride,
              );
              withFlicker.add({
                'label': d.label,
                'confidence': d.confidence,
                'bbox': d.bbox,
                'flicker': f,
              });
            }
            fireDetections = withFlicker;
            if (withFlicker.isNotEmpty) {
              fireFlicker = withFlicker.first['flicker'] as double;
            }

            // Remember this frame for the next comparison.
            _lastFireCheckY = currentYPlane;
            _lastFireCheckWidth = width;
            _lastFireCheckHeight = height;
            _lastFireCheckRowStride = yRowStride;
            _lastFireCheckPixelStride = yPixelStride;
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
          'personDetections': personDetections,
          'fireDetections': fireDetections,
          'fireRan': fireRan,
          'fireFlicker': fireFlicker,
        }
      };
    }
    return null;
  }

  /// Decodes an encoded image (PNG/JPEG) into RGB + luma. Downscales to at
  /// most 640px wide — the models run at 640x640 anyway, so full resolution
  /// would only cost time. Returns null if the bytes aren't a valid image.
  ({Uint8List y, Uint8List rgb, int w, int h})? _decodeEncodedFrame(Uint8List encoded) {
    try {
      var image = img.decodeImage(encoded);
      if (image == null) return null;
      const maxWidth = 640;
      if (image.width > maxWidth) {
        image = img.copyResize(
          image,
          width: maxWidth,
          interpolation: img.Interpolation.nearest,
        );
      }
      final w = image.width;
      final h = image.height;
      final rgb = image.getBytes(order: img.ChannelOrder.rgb);
      if (rgb.length < w * h * 3) return null;

      final y = Uint8List(w * h);
      for (int i = 0, j = 0; i < y.length; i++, j += 3) {
        // Integer BT.601 luma: (77R + 150G + 29B) / 256
        y[i] = (rgb[j] * 77 + rgb[j + 1] * 150 + rgb[j + 2] * 29) >> 8;
      }
      return (y: y, rgb: rgb, w: w, h: h);
    } catch (e) {
      print('⚠️ [Worker] could not decode snapshot: $e');
      return null;
    }
  }

  /// Mean absolute luma difference (0-255) inside [bbox] (normalized coords)
  /// between the current frame and the previous fire-check frame. Returns -1
  /// when it can't be measured (no previous frame, different geometry, or a
  /// degenerate box) so the caller can treat it as "unknown", not "static".
  double _measureFlicker(
    List<double> bbox,
    Uint8List currentY,
    int width,
    int height,
    int rowStride,
    int pixelStride,
  ) {
    final prev = _lastFireCheckY;
    if (prev == null ||
        _lastFireCheckWidth != width ||
        _lastFireCheckHeight != height ||
        _lastFireCheckRowStride != rowStride ||
        _lastFireCheckPixelStride != pixelStride ||
        prev.length != currentY.length) {
      return -1.0;
    }

    final x1 = (bbox[0] * width).floor().clamp(0, width - 1);
    final y1 = (bbox[1] * height).floor().clamp(0, height - 1);
    final x2 = (bbox[2] * width).ceil().clamp(0, width);
    final y2 = (bbox[3] * height).ceil().clamp(0, height);
    if (x2 - x1 < 4 || y2 - y1 < 4) return -1.0; // too small to be meaningful

    const step = 2; // sample every 2nd pixel in the box — plenty, and cheap
    int sum = 0;
    int count = 0;
    for (int y = y1; y < y2; y += step) {
      final rowBase = y * rowStride;
      for (int x = x1; x < x2; x += step) {
        final idx = rowBase + x * pixelStride;
        if (idx >= currentY.length) continue;
        sum += (currentY[idx] - prev[idx]).abs();
        count++;
      }
    }
    return count == 0 ? -1.0 : sum / count;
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
  /// detection (best first) of the classes in [classIndices] whose score
  /// clears [confidenceThreshold], after non-maximum suppression. Returning
  /// ALL of them — not just the top scorer — is what lets the detection-zone
  /// check judge each person/fire individually.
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

      // Every anchor above the threshold (normally only a handful), best first.
      final scored = <MapEntry<int, double>>[];
      for (int a = 0; a < _kNumAnchors; a++) {
        final score = (row[a] as num).toDouble();
        if (score >= confidenceThreshold) scored.add(MapEntry(a, score));
      }
      if (scored.isEmpty) continue;
      scored.sort((x, y) => y.value.compareTo(x.value));

      final kept = <_Detection>[];
      int examined = 0;
      for (final entry in scored) {
        if (kept.length >= _kMaxDetectionsPerClass || examined >= _kMaxCandidatesExamined) {
          break;
        }
        examined++;
        final a = entry.key;

        double cx = (channels[0][a] as num).toDouble();
        double cy = (channels[1][a] as num).toDouble();
        double w = (channels[2][a] as num).toDouble();
        double h = (channels[3][a] as num).toDouble();

        // Box units depend on how the model was exported: Ultralytics'
        // TFLite/LiteRT exports tend to emit coordinates normalized to 0-1,
        // other exports use pixels of the 640x640 input. A pixel-space box
        // whose every value is <= 2 would be a 2px object, so that range is
        // unambiguous — scale it up. (Matters for zones: a mis-scaled box
        // would land in the wrong place.)
        if (cx <= 2.0 && cy <= 2.0 && w <= 2.0 && h <= 2.0) {
          cx *= _kInputSize;
          cy *= _kInputSize;
          w *= _kInputSize;
          h *= _kInputSize;
        }

        final x1 = ((cx - w / 2) - lb.padX) / lb.scale;
        final y1 = ((cy - h / 2) - lb.padY) / lb.scale;
        final x2 = ((cx + w / 2) - lb.padX) / lb.scale;
        final y2 = ((cy + h / 2) - lb.padY) / lb.scale;

        final box = <double>[
          (x1 / lb.origWidth).clamp(0.0, 1.0).toDouble(),
          (y1 / lb.origHeight).clamp(0.0, 1.0).toDouble(),
          (x2 / lb.origWidth).clamp(0.0, 1.0).toDouble(),
          (y2 / lb.origHeight).clamp(0.0, 1.0).toDouble(),
        ];

        // Non-maximum suppression: skip boxes that mostly repeat one we kept.
        bool duplicate = false;
        for (final k in kept) {
          if (_iou(k.bbox, box) > _kNmsIou) {
            duplicate = true;
            break;
          }
        }
        if (duplicate) continue;

        kept.add(_Detection(classNames[classIdx] ?? 'class_$classIdx', entry.value, box));
      }
      results.addAll(kept);
    }

    return results;
  }

  /// Intersection-over-union of two [x1,y1,x2,y2] boxes.
  double _iou(List<double> a, List<double> b) {
    final ix1 = max(a[0], b[0]);
    final iy1 = max(a[1], b[1]);
    final ix2 = min(a[2], b[2]);
    final iy2 = min(a[3], b[3]);
    final iw = ix2 - ix1;
    final ih = iy2 - iy1;
    if (iw <= 0 || ih <= 0) return 0.0;
    final inter = iw * ih;
    final areaA = (a[2] - a[0]) * (a[3] - a[1]);
    final areaB = (b[2] - b[0]) * (b[3] - b[1]);
    final union = areaA + areaB - inter;
    return union <= 0 ? 0.0 : inter / union;
  }
}

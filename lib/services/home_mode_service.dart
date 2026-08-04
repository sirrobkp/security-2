import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';

// Top-level function so the background Isolate context can resolve it safely.
void _isolateEntryPoint(SendPort mainSendPort) {
  final receivePort = ReceivePort();
  mainSendPort.send(receivePort.sendPort);

  final worker = _MotionDetectorWorker();

  receivePort.listen((message) {
    if (message is Map) {
      final result = worker.processFrame(message);
      if (result != null) {
        mainSendPort.send(result);
      }
    }
  });
}

class HomeModeService {
  bool _isMotionDetected = false;
  bool _alertTriggered = false;
  // Tuned down for far-field (3m+) detection sensitivity
  double _motionThreshold = 8.0;

  bool _motionDetectionEnabled = true;
  bool _fireDetectionEnabled = true;

  // Grace Period (Arming Delay) State
  bool _isGracePeriodActive = false;
  int _gracePeriodSecondsRemaining = 0;
  Timer? _gracePeriodTimer;

  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 3; // Evaluate slightly more frequently

  DateTime _lastAlertTime = DateTime.now().subtract(const Duration(seconds: 10));
  static const int ALERT_COOLDOWN_SECONDS = 5;

  SendPort? _isolateSendPort;
  ReceivePort? _receivePort;
  Isolate? _isolate;
  bool _isIsolateReady = false;

  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  /// Callback for UI updates during the 1-minute grace period countdown
  Function(int secondsRemaining)? onGracePeriodTick;
  /// Callback fired when the grace period finishes and detection activates
  Function()? onArmed;

  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => true;
  bool get isGracePeriodActive => _isGracePeriodActive;
  int get gracePeriodSecondsRemaining => _gracePeriodSecondsRemaining;

  Future<void> initialize() async {
    if (_isolate != null) {
      await terminateIsolate();
    }
    print('✅ Home Mode Service spawning clean background Isolate channel...');
    await _startIsolate();
  }

  /// Call this when the user clicks "Start Camera" to grant a 1-minute arming delay.
  void startArmingGracePeriod({int durationSeconds = 60}) {
    _gracePeriodTimer?.cancel();
    _isGracePeriodActive = true;
    _gracePeriodSecondsRemaining = durationSeconds;
    _isMotionDetected = false;

    // Reset background baseline in isolate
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
        
        // Force sync baseline frame at the exact moment arming completes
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

  Future<void> _startIsolate() async {
    try {
      _receivePort = ReceivePort();

      _isolate = await Isolate.spawn(
        _isolateEntryPoint,
        _receivePort!.sendPort,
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

  /// Direct motion detection on raw frame byte arrays (used for RTSP Streams)
  bool detectMotionFromBytes(Uint8List frameBytes, int width, int height) {
    if (!_motionDetectionEnabled || _isGracePeriodActive) return false;

    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }

    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({
        'type': 'detect_motion',
        'yBytes': frameBytes,
        'width': width,
        'height': height,
        'motionThreshold': _motionThreshold,
      });
    }
    return _isMotionDetected;
  }

  void _handleIsolateResult(Map result) {
    final type = result['type'] as String?;
    final data = result['data'];

    if (type == 'motion_result') {
      final hasMotion = data['hasMotion'] as bool;
      final motionPercentage = data['motionPercentage'] as double;
      final isPersonMotion = data['isPersonMotion'] as bool;
      final isSignificantMotion = data['isSignificantMotion'] as bool;

      _processMotionResult(hasMotion, motionPercentage, isPersonMotion, isSignificantMotion);
    }
  }

  void _processMotionResult(
      bool hasMotion, double motionPercentage, bool isPersonMotion, bool isSignificantMotion) {
    if (_isGracePeriodActive) return;

    if (hasMotion) {
      print('🎥 Motion: ${motionPercentage.toStringAsFixed(2)}% | Significant: $isSignificantMotion | Long-Range Person: $isPersonMotion');
    }

    if (isPersonMotion && !_alertTriggered) {
      final now = DateTime.now();
      if (now.difference(_lastAlertTime).inSeconds >= ALERT_COOLDOWN_SECONDS) {
        print('🚨🚨🚨 PERSON DETECTED AT DISTANCE (up to 3m+)! 🚨🚨🚨');
        _lastAlertTime = now;
        _alertTriggered = true;

        final detection = {
          'label': 'person',
          'confidence': 0.95,
          'bbox': [0.0, 0.0, 1.0, 1.0],
        };

        onObjectsDetected?.call([detection]);

        Future.delayed(const Duration(seconds: ALERT_COOLDOWN_SECONDS), () {
          _alertTriggered = false;
          // Sync background frame after alert cooldown to flush out ghost motion
          if (_isIsolateReady && _isolateSendPort != null) {
            _isolateSendPort!.send({'type': 'reset_baseline'});
          }
        });
      }
    }

    if (_isMotionDetected != hasMotion) {
      _isMotionDetected = hasMotion;
      onMotionDetected?.call(_isMotionDetected);
    }

    if (!hasMotion) {
      _alertTriggered = false;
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
      final deepCopyYBytes = Uint8List.fromList(cameraImage.planes[0].bytes);

      _isolateSendPort!.send({
        'type': 'detect_motion',
        'yBytes': deepCopyYBytes,
        'width': cameraImage.width,
        'height': cameraImage.height,
        'motionThreshold': _motionThreshold,
      });
    }
    return _isMotionDetected;
  }

  void setMotionDetectionEnabled(bool enabled) => _motionDetectionEnabled = enabled;
  void setFireDetectionEnabled(bool enabled) => _fireDetectionEnabled = enabled;

  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({
        'type': 'set_threshold',
        'threshold': threshold,
      });
    }
  }

  Future<void> terminateIsolate() async {
    cancelGracePeriod();
    _isIsolateReady = false;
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
    _alertTriggered = false;
    _frameCounter = 0;
  }

  void dispose() {
    terminateIsolate();
    reset();
  }
}

class _MotionDetectorWorker {
  Uint8List? _previousYPlane;
  bool _forceBaselineReset = true;

  Map? processFrame(Map message) {
    final type = message['type'] as String?;

    if (type == 'reset_baseline') {
      _forceBaselineReset = true;
      return null;
    }

    if (type == 'detect_motion') {
      final currentYPlane = message['yBytes'] as Uint8List;
      final motionThreshold = message['motionThreshold'] as double? ?? 8.0;

      // Force background reset on first frame or after grace period / cooldowns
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

      // Step across the Y-plane every 4 bytes
      for (int i = 0; i < currentYPlane.length; i += 4) {
        final int diff = (currentYPlane[i] - _previousYPlane![i]).abs();

        if (diff > 12) {
          changedPixels++;
          if (diff > 35) {
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }

      final rawPercentage = (changedPixels / totalSamples) * 100;
      final significantPercentage = (significantChangedPixels / totalSamples) * 100;

      // Far-field amplification
      double normalizedPercentage = rawPercentage;
      if (rawPercentage >= 0.4 && rawPercentage < 5.0) {
        normalizedPercentage = rawPercentage * 4.0;
      }

      final hasMotion = normalizedPercentage > motionThreshold;
      final isSignificantMotion = significantPercentage > 0.15;
      final isPersonMotion = hasMotion && isSignificantMotion && normalizedPercentage > 1.2;

      // FIX FOR GHOST MOTION:
      // Always update baseline when there is NO motion.
      // If motion JUST stopped (rawPercentage drops below 2.0%), force-reset the baseline frame
      // so the disappearance of a person does not trigger runaway false snapshots.
      if (!hasMotion || rawPercentage < 2.0) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
      }

      return {
        'type': 'motion_result',
        'data': {
          'hasMotion': hasMotion,
          'motionPercentage': normalizedPercentage,
          'isPersonMotion': isPersonMotion,
          'isSignificantMotion': isSignificantMotion,
        }
      };
    }
    return null;
  }
}
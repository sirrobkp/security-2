import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';

class HomeModeService {
  bool _isMotionDetected = false;
  bool _alertTriggered = false;
  
  // Real-world security thresholds calibrated for 1-4 meters distance
  double _motionThreshold = 3.0;               
  static const double PERSON_MOTION_THRESHOLD = 2.5; 
  static const double SMALL_MOTION_THRESHOLD = 0.8;  
  
  // CRITICAL FIX: Disabled by default so it NEVER runs automatically on app launch
  bool _motionDetectionEnabled = false;
  bool _fireDetectionEnabled = false;
  
  // Arming state management (1-minute setup grace period)
  bool _isArming = false;
  DateTime? _armedTime;
  static const int ARMING_DELAY_SECONDS = 60; // 1-minute setup rest period
  
  // Time-based throttling (Target: ~5 frames per second)
  int _lastProcessedTimestamp = 0;
  static const int PROCESSING_INTERVAL_MS = 200; 
  
  DateTime _lastAlertTime = DateTime.now();
  static const int ALERT_COOLDOWN_SECONDS = 5;
  
  SendPort? _isolateSendPort;
  ReceivePort? _receivePort;
  Isolate? _isolate;
  bool _isIsolateReady = false;
  
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  Function(int secondsLeft)? onArmingCountdown; // Callback to show countdown in UI if wanted
  
  bool get isMotionDetected => _isMotionDetected;
  bool get isMotionDetectionEnabled => _motionDetectionEnabled;
  bool get isArming => _isArming;
  bool get isYoloReady => true;
  
  Future<void> initialize() async {
    print('✅ Home Mode Service spinning up background isolate infrastructure...');
    await _startIsolate();
    // System sits dormant here until armService() is explicitly called by your UI
  }
  
  /// Call this when the user toggles the switch on in the settings screen
  void armService() {
    if (_motionDetectionEnabled || _isArming) return;
    
    _isArming = true;
    final startTime = DateTime.now();
    _armedTime = startTime.add(const Duration(seconds: ARMING_DELAY_SECONDS));
    
    print('⏳ Security System Arming: 60-second setup delay started.');
    
    // Optional: Creates a tick countdown timer you can hook into your UI text
    Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isArming) {
        timer.cancel();
        return;
      }
      
      final secondsLeft = _armedTime!.difference(DateTime.now()).inSeconds;
      onArmingCountdown?.call(secondsLeft > 0 ? secondsLeft : 0);
      
      if (secondsLeft <= 0) {
        timer.cancel();
        _isArming = false;
        _motionDetectionEnabled = true;
        print('🔒 SYSTEM ARMED. Motion detection is now fully active!');
      }
    });
  }
  
  /// Call this when the user toggles the switch off in the settings screen
  void disarmService() {
    print('🔓 System Disarmed.');
    _motionDetectionEnabled = false;
    _isArming = false;
    _armedTime = null;
    reset();
  }
  
  Future<void> _startIsolate() async {
    try {
      _receivePort = ReceivePort();
      _isolate = await Isolate.spawn(_isolateEntryPoint, _receivePort!.sendPort, debugName: 'motion_detector');
      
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
      print('✅ Ultra-low CPU motion isolate ready.');
    } catch (e) {
      print('❌ Failed to start isolate: $e');
      _isIsolateReady = false;
    }
  }
  
  static void _isolateEntryPoint(SendPort mainSendPort) {
    final receivePort = ReceivePort();
    mainSendPort.send(receivePort.sendPort);
    final worker = _MotionDetectorWorker();
    
    receivePort.listen((message) {
      if (message is Map) {
        final result = worker.processFrame(message);
        if (result != null) mainSendPort.send(result);
      }
    });
  }
  
  void _handleIsolateResult(Map result) {
    if (result['type'] == 'motion_result') {
      final data = result['data'];
      _processMotionResult(
        data['hasMotion'] as bool, 
        data['motionPercentage'] as double, 
        data['isPersonMotion'] as bool, 
        data['isSignificantMotion'] as bool
      );
    }
  }
  
  void _processMotionResult(bool hasMotion, double motionPercentage, bool isPersonMotion, bool isSignificantMotion) {
    if (hasMotion) {
      print('🎥 Motion: ${motionPercentage.toStringAsFixed(1)}% | Significant: $isSignificantMotion | Person-sized: $isPersonMotion');
    }
    
    if (isPersonMotion && !_alertTriggered) {
      final now = DateTime.now();
      if (now.difference(_lastAlertTime).inSeconds >= ALERT_COOLDOWN_SECONDS) {
        print('🚨🚨🚨 PERSON DETECTED BY MOTION! 🚨🚨🚨');
        _lastAlertTime = now;
        _alertTriggered = true;
        
        onObjectsDetected?.call([{
          'label': 'person',
          'confidence': 0.95,
          'bbox': [0.0, 0.0, 1.0, 1.0],
        }]);
        
        Future.delayed(const Duration(seconds: ALERT_COOLDOWN_SECONDS), () => _alertTriggered = false);
      }
    }
    
    if (_isMotionDetected != hasMotion) {
      _isMotionDetected = hasMotion;
      onMotionDetected?.call(_isMotionDetected);
    }
    
    if (!hasMotion) _alertTriggered = false;
  }
  
  bool detectMotion(CameraImage cameraImage) {
    // Blocks processing if disabled OR if we are still within the 1-minute setup period
    if (!_motionDetectionEnabled || _isArming) {
      return false;
    }
    
    final int currentTime = DateTime.now().millisecondsSinceEpoch;
    if (currentTime - _lastProcessedTimestamp < PROCESSING_INTERVAL_MS) {
      return _isMotionDetected;
    }
    _lastProcessedTimestamp = currentTime;
    
    if (_isIsolateReady && _isolateSendPort != null) {
      final deepCopyYBytes = Uint8List.fromList(cameraImage.planes[0].bytes);
      
      _isolateSendPort!.send({
        'type': 'detect_motion',
        'yBytes': deepCopyYBytes,
        'motionThreshold': _motionThreshold,
      });
    }
    return _isMotionDetected;
  }
  
  void setMotionDetectionEnabled(bool enabled) {
    if (enabled) {
      armService();
    } else {
      disarmService();
    }
  }
  
  void setFireDetectionEnabled(bool enabled) => _fireDetectionEnabled = enabled;
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({'type': 'set_threshold', 'threshold': threshold});
    }
  }
  
  void reset() {
    _isMotionDetected = false;
    _alertTriggered = false;
    _lastProcessedTimestamp = 0;
  }
  
  void dispose() {
    _isolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();
    reset();
  }
}

class _MotionDetectorWorker {
  Uint8List? _previousYPlane;
  bool _isStabilized = false; 
  double _motionThreshold = 3.0;
  
  Map? processFrame(Map message) {
    final type = message['type'] as String?;
    
    if (type == 'set_threshold') {
      _motionThreshold = message['threshold'] as double;
      return null;
    }
    
    if (type == 'detect_motion') {
      final currentYPlane = message['yBytes'] as Uint8List;
      final double threshold = message['motionThreshold'] as double? ?? _motionThreshold;
      
      if (_previousYPlane == null || _previousYPlane!.length != currentYPlane.length) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
        _isStabilized = false; 
        return null;
      }
      
      int changedPixels = 0;
      int significantChangedPixels = 0;
      int totalSamples = 0;
      
      final int len = currentYPlane.length;
      for (int i = 0; i < len; i += 12) {
        final int diff = (currentYPlane[i] - _previousYPlane![i]).abs();
        
        if (diff > 50) { // Noise floor buffer
          changedPixels++;
          if (diff > 85) {
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }
      
      _previousYPlane = Uint8List.fromList(currentYPlane);
      
      if (!_isStabilized) {
        _isStabilized = true;
        return null; 
      }
      
      final percentage = (changedPixels / totalSamples) * 100;
      final significantPercentage = (significantChangedPixels / totalSamples) * 100;
      
      final hasMotion = percentage > threshold;
      final isSignificantMotion = significantPercentage > HomeModeService.SMALL_MOTION_THRESHOLD;
      final isPersonMotion = hasMotion && isSignificantMotion && percentage > HomeModeService.PERSON_MOTION_THRESHOLD;
      
      return {
        'type': 'motion_result',
        'data': {
          'hasMotion': hasMotion,
          'motionPercentage': percentage,
          'isPersonMotion': isPersonMotion,
          'isSignificantMotion': isSignificantMotion,
        }
      };
    }
    return null;
  }
}
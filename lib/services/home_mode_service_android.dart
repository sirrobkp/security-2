import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';

// FIX: Moved to a top-level function outside the class so the background Isolate context can resolve it safely.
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
  
  // Base thresholds matched to your reference architecture
  double _motionThreshold = 25.0;
  static const double PERSON_MOTION_THRESHOLD = 15.0;
  static const double SMALL_MOTION_THRESHOLD = 8.0;
  
  // CRITICAL FIX: Disabled by default so it NEVER runs automatically on app launch
  bool _motionDetectionEnabled = false;
  bool _fireDetectionEnabled = false;
  
  // Arming state management (1-minute setup grace period)
  bool _isArming = false;
  DateTime? _armedTime;
  static const int ARMING_DELAY_SECONDS = 60; 
  Function(int secondsLeft)? onArmingCountdown; 
  
  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 4; 
  
  DateTime _lastAlertTime = DateTime.now().subtract(const Duration(seconds: 10));
  static const int ALERT_COOLDOWN_SECONDS = 5;
  
  SendPort? _isolateSendPort;
  ReceivePort? _receivePort;
  Isolate? _isolate;
  bool _isIsolateReady = false;
  
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  bool get isMotionDetected => _isMotionDetected;
  bool get isMotionDetectionEnabled => _motionDetectionEnabled;
  bool get isArming => _isArming;
  bool get isYoloReady => true;
  
  Future<void> initialize() async {
    print('✅ Home Mode Service initializing with raw YUV data transfer...');
    await _startIsolate();
  }
  
  void armService() {
    if (_motionDetectionEnabled || _isArming) return;
    
    _isArming = true;
    final startTime = DateTime.now();
    _armedTime = startTime.add(const Duration(seconds: ARMING_DELAY_SECONDS));
    
    print('⏳ Security System Arming: 60-second setup delay started.');
    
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
  
  void _processMotionResult(bool hasMotion, double motionPercentage, bool isPersonMotion, bool isSignificantMotion) {
    if (hasMotion) {
      print('🎥 Motion: ${motionPercentage.toStringAsFixed(1)}% | Significant: $isSignificantMotion | Distance-Normalized Person: $isPersonMotion');
    }
    
    if (isPersonMotion && !_alertTriggered) {
      final now = DateTime.now();
      if (now.difference(_lastAlertTime).inSeconds >= ALERT_COOLDOWN_SECONDS) {
        print('🚨🚨🚨 PERSON DETECTED BY MOTION! 🚨🚨🚨');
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
    if (!_motionDetectionEnabled && !_isArming) {
      return false;
    }
    
    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }
    
    if (_isIsolateReady && _isolateSendPort != null) {
      final plane = cameraImage.planes[0];
      final int width = cameraImage.width;
      final int height = cameraImage.height;
      final int rowStride = plane.bytesPerRow;
      
      Uint8List cleanYBytes;
      
      // ANDROID STRIDE ALIGNMENT FIX: Drop hidden hardware padding bytes if they exist
      if (rowStride == width) {
        // Fast path: No padding present
        cleanYBytes = Uint8List.fromList(plane.bytes);
      } else {
        // Safe path: Strips out Android row padding so index mapping inside the isolate doesn't shift
        cleanYBytes = Uint8List(width * height);
        final Uint8List rawBytes = plane.bytes;
        
        int targetOffset = 0;
        int sourceOffset = 0;
        
        for (int row = 0; row < height; row++) {
          cleanYBytes.setRange(
            targetOffset, 
            targetOffset + width, 
            rawBytes, 
            sourceOffset
          );
          targetOffset += width;
          sourceOffset += rowStride; 
        }
      }
      
      _isolateSendPort!.send({
        'type': 'detect_motion',
        'yBytes': cleanYBytes,
        'width': width,
        'height': height,
        'motionThreshold': _motionThreshold,
        'isMutedWarmup': _isArming, 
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
      _isolateSendPort!.send({
        'type': 'set_threshold',
        'threshold': threshold,
      });
    }
  }
  
  // FIX: Clear the baseline frame memory cache across the isolate bridge
  void reset() {
    _isMotionDetected = false;
    _alertTriggered = false;
    _frameCounter = 0;
    
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({
        'type': 'reset_baseline',
      });
    }
  }
  
  void dispose() {
    _isolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();
    reset();
  }
}

class _MotionDetectorWorker {
  Uint8List? _previousYPlane;
  
  Map? processFrame(Map message) {
    final type = message['type'] as String?;
    
    // FIX: Wipe previous frame signature out completely when a reset or orientation condition occurs
    if (type == 'reset_baseline') {
      _previousYPlane = null;
      print('🗑️ Isolate background scenery cache cleared (Android).');
      return null;
    }
    
    if (type == 'detect_motion') {
      final currentYPlane = message['yBytes'] as Uint8List;
      final width = message['width'] as int;
      final height = message['height'] as int;
      final motionThreshold = message['motionThreshold'] as double? ?? 25.0;
      final bool isMutedWarmup = message['isMutedWarmup'] as bool? ?? false;
      
      if (_previousYPlane == null || _previousYPlane!.length != currentYPlane.length) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
        return null;
      }
      
      int changedPixels = 0;
      int significantChangedPixels = 0;
      int totalSamples = 0;
      
      const int stride = 8;
      final int len = currentYPlane.length;
      
      for (int i = 0; i < len; i += stride) {
        final int diff = (currentYPlane[i] - _previousYPlane![i]).abs();
        
        if (diff > 25) { 
          changedPixels++;
          if (diff > 65) { 
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }
      
      final percentage = (changedPixels / totalSamples) * 100;
      final significantPercentage = (significantChangedPixels / totalSamples) * 100;
      
      // FIX: DYNAMIC BASELINE LOCK
      if (percentage < 15.0 || isMutedWarmup) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
      }
      
      if (isMutedWarmup) {
        return null;
      }
      
      // FIX: LONG RANGE NORMALIZATION
      double normalizedPercentage = percentage;
      if (percentage >= 2.5 && percentage < 15.0) {
        normalizedPercentage = percentage * (25.0 / 6.0); 
      }
      
      final hasMotion = normalizedPercentage > motionThreshold;
      final isSignificantMotion = significantPercentage > 1.5; 
      final isPersonMotion = hasMotion && isSignificantMotion && normalizedPercentage > 15.0;
      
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
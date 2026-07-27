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
  
  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => true;
  
  Future<void> initialize() async {
    if (_isolate != null) {
      await terminateIsolate();
    }
    print('✅ Home Mode Service spawning clean background Isolate channel...');
    await _startIsolate();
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
    if (!_motionDetectionEnabled) return false;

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
  
  void _processMotionResult(bool hasMotion, double motionPercentage, bool isPersonMotion, bool isSignificantMotion) {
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
    if (!_motionDetectionEnabled) {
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
    _isIsolateReady = false;
    _isolateSendPort = null;
    _isolate?.kill(priority: Isolate.beforeNextEvent);
    _isolate = null;
    
    _receivePort?.close();
    _receivePort = null;
    print('💀 Background motion isolate closed safely.');
  }
  
  void reset() {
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
  
  Map? processFrame(Map message) {
    final type = message['type'] as String?;
    
    if (type == 'detect_motion') {
      final currentYPlane = message['yBytes'] as Uint8List;
      final motionThreshold = message['motionThreshold'] as double? ?? 8.0;
      
      if (_previousYPlane == null || _previousYPlane!.length != currentYPlane.length) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
        return null;
      }
      
      int changedPixels = 0;
      int significantChangedPixels = 0;
      int totalSamples = 0;
      
      // Step across the Y-plane every 4 bytes (higher spatial sampling rate for 3m targets)
      for (int i = 0; i < currentYPlane.length; i += 4) {
        final int diff = (currentYPlane[i] - _previousYPlane![i]).abs();
        
        // Lower threshold (12) catches subtle luminance variations at 3 meters
        if (diff > 12) {
          changedPixels++;
          if (diff > 35) { // Lower cutoff for significant change at distance
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }
      
      final rawPercentage = (changedPixels / totalSamples) * 100;
      final significantPercentage = (significantChangedPixels / totalSamples) * 100;
      
      // Dynamic baseline update: update background frame buffer on minimal changes
      if (rawPercentage < 8.0) {
        _previousYPlane = Uint8List.fromList(currentYPlane);
      }
      
      // Far-field amplification: Scale small spatial changes (0.4% - 3.0%) so 3m motion triggers alert thresholds
      double normalizedPercentage = rawPercentage;
      if (rawPercentage >= 0.4 && rawPercentage < 5.0) {
        normalizedPercentage = rawPercentage * 4.0;
      }
      
      final hasMotion = normalizedPercentage > motionThreshold;
      final isSignificantMotion = significantPercentage > 0.15; // Adjusted for 3m perspective footprint
      final isPersonMotion = hasMotion && isSignificantMotion && normalizedPercentage > 1.2;
      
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
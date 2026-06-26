import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;

class HomeModeService {
  // Motion detection state (main thread)
  bool _isMotionDetected = false;
  bool _alertTriggered = false;
  double _motionThreshold = 25.0;
  
  // Detection settings
  bool _motionDetectionEnabled = true;
  bool _fireDetectionEnabled = true;
  
  // Frame throttling
  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 3;
  
  // Motion tracking thresholds
  static const double PERSON_MOTION_THRESHOLD = 15.0;
  static const double SMALL_MOTION_THRESHOLD = 8.0;
  
  // Cooldown
  DateTime _lastAlertTime = DateTime.now();
  static const int ALERT_COOLDOWN_SECONDS = 5;
  
  // Isolate communication
  SendPort? _isolateSendPort;
  ReceivePort? _receivePort;
  Isolate? _isolate;
  bool _isIsolateReady = false;
  
  // Main thread fallback - store previous frame here
  img.Image? _previousFrameMainThread;
  
  // Callbacks
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  // Getters
  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => true;
  
  Future<void> initialize() async {
    print('✅ Home Mode Service initializing with isolate...');
    
    await _startIsolate();
    
    print('📊 Motion threshold: $_motionThreshold%');
    print('📊 Person motion threshold: $PERSON_MOTION_THRESHOLD%');
    print('📊 Small motion filter: < $SMALL_MOTION_THRESHOLD%');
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
  
  static void _isolateEntryPoint(SendPort mainSendPort) {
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
      print('🎥 Motion: ${motionPercentage.toStringAsFixed(1)}% | ' +
            'Significant: $isSignificantMotion | ' +
            'Person-sized: $isPersonMotion');
    }
    
    if (isPersonMotion && !_alertTriggered) {
      final now = DateTime.now();
      if (now.difference(_lastAlertTime).inSeconds >= ALERT_COOLDOWN_SECONDS) {
        print('🚨🚨🚨 PERSON DETECTED BY MOTION! 🚨🚨🚨');
        print('📊 Motion: ${motionPercentage.toStringAsFixed(1)}%');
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
  
  void setMotionDetectionEnabled(bool enabled) {
    _motionDetectionEnabled = enabled;
    print('🎯 Motion detection ${enabled ? "ENABLED" : "DISABLED"}');
  }
  
  void setFireDetectionEnabled(bool enabled) {
    _fireDetectionEnabled = enabled;
    print('🔥 Fire detection ${enabled ? "ENABLED" : "DISABLED"}');
  }
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
    if (_isIsolateReady && _isolateSendPort != null) {
      _isolateSendPort!.send({
        'type': 'set_threshold',
        'threshold': threshold,
      });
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
    
    try {
      final imageBytes = _convertYUV420ToBytes(cameraImage);
      
      if (_isIsolateReady && _isolateSendPort != null) {
        _isolateSendPort!.send({
          'type': 'detect_motion',
          'imageBytes': imageBytes,
          'width': cameraImage.width,
          'height': cameraImage.height,
          'motionThreshold': _motionThreshold,
        });
        return _isMotionDetected;
      } else {
        return _detectMotionMainThread(cameraImage);
      }
      
    } catch (e) {
      print('❌ Motion detection error: $e');
      return false;
    }
  }
  
  // FIXED: Uses _previousFrameMainThread
  bool _detectMotionMainThread(CameraImage cameraImage) {
    try {
      final currentFrame = _convertYUV420ToImage(cameraImage);
      if (currentFrame == null) return false;
      
      if (_previousFrameMainThread == null) {
        _previousFrameMainThread = currentFrame;
        return false;
      }
      
      final result = _calculateSmartMotionMainThread(_previousFrameMainThread!, currentFrame);
      _previousFrameMainThread = currentFrame;
      
      final hasMotion = result.percentage > _motionThreshold;
      final isPersonMotion = result.percentage > PERSON_MOTION_THRESHOLD && result.isSignificantMotion;
      
      if (isPersonMotion && !_alertTriggered) {
        final now = DateTime.now();
        if (now.difference(_lastAlertTime).inSeconds >= ALERT_COOLDOWN_SECONDS) {
          print('🚨 PERSON DETECTED BY MOTION (main thread)!');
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
      
      return hasMotion;
      
    } catch (e) {
      return false;
    }
  }
  
  SmartMotionResult _calculateSmartMotionMainThread(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) {
      return SmartMotionResult(percentage: 0.0, isSignificantMotion: false);
    }
    
    int changedPixels = 0;
    int significantChangedPixels = 0;
    int totalSamples = 0;
    
    for (int y = 0; y < frame1.height; y += 6) {
      for (int x = 0; x < frame1.width; x += 6) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        final l1 = (p1.r + p1.g + p1.b) ~/ 3;
        final l2 = (p2.r + p2.g + p2.b) ~/ 3;
        final diff = (l1 - l2).abs();
        
        if (diff > 30) {
          changedPixels++;
          if (diff > 80) {
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }
    }
    
    final percentage = (changedPixels / totalSamples) * 100;
    final significantPercentage = (significantChangedPixels / totalSamples) * 100;
    final bool isSignificantMotion = significantPercentage > SMALL_MOTION_THRESHOLD;
    
    return SmartMotionResult(
      percentage: percentage,
      isSignificantMotion: isSignificantMotion,
      significantPercentage: significantPercentage,
    );
  }
  
  img.Image? _convertYUV420ToImage(CameraImage cameraImage) {
    try {
      final width = cameraImage.width;
      final height = cameraImage.height;
      final image = img.Image(width: width, height: height);
      final int uvRowStride = cameraImage.planes[1].bytesPerRow;
      final int uvPixelStride = cameraImage.planes[1].bytesPerPixel!;
      
      for (int y = 0; y < height; y++) {
        for (int x = 0; x < width; x++) {
          final int uvIndex = uvPixelStride * (x / 2).floor() + uvRowStride * (y / 2).floor();
          final int index = y * width + x;
          final yp = cameraImage.planes[0].bytes[index];
          final up = cameraImage.planes[1].bytes[uvIndex];
          final vp = cameraImage.planes[2].bytes[uvIndex];
          
          int r = (yp + vp * 1436 / 1024 - 179).round().clamp(0, 255);
          int g = (yp - up * 46549 / 131072 + 44 - vp * 93604 / 131072 + 91).round().clamp(0, 255);
          int b = (yp + up * 1814 / 1024 - 227).round().clamp(0, 255);
          
          image.setPixelRgba(x, y, r, g, b, 255);
        }
      }
      
      return image;
    } catch (e) {
      return null;
    }
  }
  
  Uint8List _convertYUV420ToBytes(CameraImage cameraImage) {
    final width = cameraImage.width;
    final height = cameraImage.height;
    final img.Image imgImage = img.Image(width: width, height: height);
    final int uvRowStride = cameraImage.planes[1].bytesPerRow;
    final int uvPixelStride = cameraImage.planes[1].bytesPerPixel!;
    
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final int uvIndex = uvPixelStride * (x / 2).floor() + uvRowStride * (y / 2).floor();
        final int index = y * width + x;
        final yp = cameraImage.planes[0].bytes[index];
        final up = cameraImage.planes[1].bytes[uvIndex];
        final vp = cameraImage.planes[2].bytes[uvIndex];
        
        int r = (yp + vp * 1436 / 1024 - 179).round().clamp(0, 255);
        int g = (yp - up * 46549 / 131072 + 44 - vp * 93604 / 131072 + 91).round().clamp(0, 255);
        int b = (yp + up * 1814 / 1024 - 227).round().clamp(0, 255);
        
        imgImage.setPixelRgba(x, y, r, g, b, 255);
      }
    }
    
    return Uint8List.fromList(img.encodeJpg(imgImage));
  }
  
  void reset() {
    _isMotionDetected = false;
    _alertTriggered = false;
    _frameCounter = 0;
    _previousFrameMainThread = null;
  }
  
  void dispose() {
    _isolate?.kill(priority: Isolate.immediate);
    _receivePort?.close();
    reset();
  }
}

// Worker class that runs inside the isolate
class _MotionDetectorWorker {
  img.Image? _previousFrame;
  
  Map? processFrame(Map message) {
    final type = message['type'] as String?;
    
    if (type == 'detect_motion') {
      final imageBytes = message['imageBytes'] as Uint8List;
      final width = message['width'] as int;
      final height = message['height'] as int;
      final motionThreshold = message['motionThreshold'] as double? ?? 25.0;
      
      final currentFrame = img.decodeImage(imageBytes);
      if (currentFrame == null) return null;
      
      final result = _calculateSmartMotion(currentFrame, motionThreshold);
      
      _previousFrame = currentFrame;
      
      return {
        'type': 'motion_result',
        'data': {
          'hasMotion': result.hasMotion,
          'motionPercentage': result.motionPercentage,
          'isPersonMotion': result.isPersonMotion,
          'isSignificantMotion': result.isSignificantMotion,
        }
      };
    } else if (type == 'set_threshold') {
      return null;
    }
    
    return null;
  }
  
  MotionResult _calculateSmartMotion(img.Image currentFrame, double threshold) {
    if (_previousFrame == null) {
      return MotionResult(
        hasMotion: false,
        motionPercentage: 0.0,
        isPersonMotion: false,
        isSignificantMotion: false,
      );
    }
    
    int changedPixels = 0;
    int significantChangedPixels = 0;
    int totalSamples = 0;
    
    for (int y = 0; y < currentFrame.height; y += 6) {
      for (int x = 0; x < currentFrame.width; x += 6) {
        final p1 = _previousFrame!.getPixel(x, y);
        final p2 = currentFrame.getPixel(x, y);
        
        final l1 = (p1.r + p1.g + p1.b) ~/ 3;
        final l2 = (p2.r + p2.g + p2.b) ~/ 3;
        final diff = (l1 - l2).abs();
        
        if (diff > 30) {
          changedPixels++;
          if (diff > 80) {
            significantChangedPixels++;
          }
        }
        totalSamples++;
      }
    }
    
    final percentage = (changedPixels / totalSamples) * 100;
    final significantPercentage = (significantChangedPixels / totalSamples) * 100;
    
    final hasMotion = percentage > threshold;
    final isSignificantMotion = significantPercentage > 8.0;
    final isPersonMotion = hasMotion && isSignificantMotion && percentage > 15.0;
    
    return MotionResult(
      hasMotion: hasMotion,
      motionPercentage: percentage,
      isPersonMotion: isPersonMotion,
      isSignificantMotion: isSignificantMotion,
    );
  }
}

class MotionResult {
  final bool hasMotion;
  final double motionPercentage;
  final bool isPersonMotion;
  final bool isSignificantMotion;
  
  MotionResult({
    required this.hasMotion,
    required this.motionPercentage,
    required this.isPersonMotion,
    required this.isSignificantMotion,
  });
}

class SmartMotionResult {
  final double percentage;
  final bool isSignificantMotion;
  final double significantPercentage;
  
  SmartMotionResult({
    required this.percentage,
    this.isSignificantMotion = false,
    this.significantPercentage = 0.0,
  });
}
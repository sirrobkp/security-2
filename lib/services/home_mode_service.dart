import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'yolo_service.dart';

class HomeModeService {
  // Motion detection
  bool _isMotionDetected = false;
  double _motionThreshold = 25.0;
  img.Image? _previousFrame;
  
  // YOLO detection - runs on captured image, not frames
  final YoloService _yoloService = YoloService();
  bool _isYoloInitialized = false;
  bool _isProcessingImage = false;
  
  // Detection settings (will be set from AppState)
  bool _intrusionDetectionEnabled = true;
  bool _fireDetectionEnabled = true;
  bool _weaponDetectionEnabled = true;
  
  // Throttling
  DateTime _lastYoloRunTime = DateTime.now();
  static const int YOLO_COOLDOWN_SECONDS = 2;
  
  // Frame throttling - MOTION DETECTION RUNS 3-4 TIMES PER SECOND
  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 3; // Process every 3rd frame (~10fps -> 3.3 times/sec)
  
  // Callbacks
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  // Getters
  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => _isYoloInitialized;
  
  // Methods to update detection settings
  void setIntrusionDetectionEnabled(bool enabled) {
    _intrusionDetectionEnabled = enabled;
    print('👤 Person detection ${enabled ? "ENABLED" : "DISABLED"}');
  }
  
  void setFireDetectionEnabled(bool enabled) {
    _fireDetectionEnabled = enabled;
    print('🔥 Fire detection ${enabled ? "ENABLED" : "DISABLED"}');
  }
  
  void setWeaponDetectionEnabled(bool enabled) {
    _weaponDetectionEnabled = enabled;
    print('🔪 Weapon detection ${enabled ? "ENABLED" : "DISABLED"}');
  }
  
  Future<void> initialize() async {
    try {
      await _yoloService.loadModel();
      _isYoloInitialized = true;
      print('✅ Home Mode Service initialized - Motion detection: ~3-4 FPS');
    } catch (e) {
      print('❌ Failed to initialize Home Mode: $e');
      _isYoloInitialized = false;
    }
  }
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }
  
  // MOTION DETECTION - Runs at ~3-4 times per second (every 3rd frame)
  bool detectMotion(CameraImage cameraImage) {
    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }
    
    try {
      final currentFrame = _convertYUV420ToImage(cameraImage);
      if (currentFrame == null) return false;
      
      if (_previousFrame == null) {
        _previousFrame = currentFrame;
        return false;
      }
      
      final motionPercentage = _calculateMotionPercentage(_previousFrame!, currentFrame);
      _previousFrame = currentFrame;
      
      final hasMotion = motionPercentage > _motionThreshold;
      
      // Only trigger YOLO when motion goes from false to true (start of motion)
      if (hasMotion && !_isMotionDetected) {
        print('🎥 Motion detected: ${motionPercentage.toStringAsFixed(1)}%');
        _captureAndProcessImage(cameraImage);
      }
      
      if (_isMotionDetected != hasMotion) {
        _isMotionDetected = hasMotion;
        onMotionDetected?.call(_isMotionDetected);
      }
      
      return hasMotion;
      
    } catch (e) {
      print('❌ Motion detection error: $e');
      return false;
    }
  }
  
  // YOLO - Runs only when motion is detected, with 2 second cooldown
  Future<void> _captureAndProcessImage(CameraImage cameraImage) async {
    final now = DateTime.now();
    if (now.difference(_lastYoloRunTime).inSeconds < YOLO_COOLDOWN_SECONDS) return;
    if (_isProcessingImage) return;
    
    _isProcessingImage = true;
    _lastYoloRunTime = now;
    
    print('📸 Capturing image for YOLO analysis...');
    
    try {
      final imageBytes = _convertYUV420ToBytes(cameraImage);
      
      final detections = await _yoloService.detect(
        imageBytes, 
        cameraImage.width, 
        cameraImage.height
      );
      
      // FILTER DETECTIONS BASED ON ENABLED SETTINGS
      final threats = <Map<String, dynamic>>[];
      
      for (final detection in detections) {
        final label = detection['label'].toString().toLowerCase();
        final confidence = detection['confidence'] as double;
        
        if (confidence < 0.6) continue;
        
        // Check each detection type against enabled settings
        if (label.contains('person')) {
          if (_intrusionDetectionEnabled) {
            threats.add(detection);
            print('👤 Person detected - alert sent (enabled)');
          } else {
            print('👤 Person detected - IGNORED (detection disabled)');
          }
        }
        else if (label.contains('fire') || label.contains('smoke') || label.contains('flame')) {
          if (_fireDetectionEnabled) {
            threats.add(detection);
            print('🔥 Fire detected - alert sent (enabled)');
          } else {
            print('🔥 Fire detected - IGNORED (detection disabled)');
          }
        }
        else if (label.contains('knife') || label.contains('gun') || label.contains('weapon') || label.contains('scissors')) {
          if (_weaponDetectionEnabled) {
            threats.add(detection);
            print('🔪 Weapon detected - alert sent (enabled)');
          } else {
            print('🔪 Weapon detected - IGNORED (detection disabled)');
          }
        }
      }
      
      if (threats.isNotEmpty) {
        print('🚨 ${threats.length} threats detected!');
        onObjectsDetected?.call(threats);
      }
      
    } catch (e) {
      print('❌ YOLO detection error: $e');
    } finally {
      _isProcessingImage = false;
    }
  }
  
  double _calculateMotionPercentage(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) return 0.0;
    
    int changedPixels = 0;
    int totalSamples = 0;
    
    for (int y = 0; y < frame1.height; y += 8) {
      for (int x = 0; x < frame1.width; x += 8) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        final l1 = (p1.r + p1.g + p1.b) ~/ 3;
        final l2 = (p2.r + p2.g + p2.b) ~/ 3;
        
        if ((l1 - l2).abs() > 30) changedPixels++;
        totalSamples++;
      }
    }
    
    return (changedPixels / totalSamples) * 100;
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
    _previousFrame = null;
    _isMotionDetected = false;
    _frameCounter = 0;
    _isProcessingImage = false;
  }
  
  void dispose() {
    reset();
    _yoloService.dispose();
  }
}
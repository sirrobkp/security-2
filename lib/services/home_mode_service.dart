import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import 'package:tflite_flutter/tflite_flutter.dart';
import '../services/yolo_service.dart';

class HomeModeService {
  // Motion detection
  img.Image? _previousFrame;
  double _motionThreshold = 25.0;
  bool _isMotionDetected = false;
  
  // YOLO detection
  final YoloService _yoloService = YoloService();
  bool _isYoloInitialized = false;
  bool _isRunningYolo = false;
  
  // Callbacks
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  // Getters
  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => _isYoloInitialized;
  
  Future<void> initialize() async {
    try {
      await _yoloService.loadModel();
      _isYoloInitialized = true;
      print('✅ Home Mode Service initialized');
    } catch (e) {
      print('❌ Failed to initialize Home Mode: $e');
    }
  }
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }
  
  bool detectMotion(CameraImage cameraImage) {
    try {
      // Convert CameraImage to img.Image
      img.Image currentFrame = _convertYUV420ToImage(cameraImage);
      
      if (_previousFrame == null) {
        _previousFrame = currentFrame;
        _isMotionDetected = false;
        onMotionDetected?.call(false);
        return false;
      }
      
      // Calculate motion percentage
      double motionPercentage = _calculateMotionPercentage(_previousFrame!, currentFrame);
      
      _previousFrame = currentFrame;
      _isMotionDetected = motionPercentage > _motionThreshold;
      
      if (_isMotionDetected) {
        print('🎥 Motion detected: ${motionPercentage.toStringAsFixed(1)}%');
      }
      
      onMotionDetected?.call(_isMotionDetected);
      return _isMotionDetected;
      
    } catch (e) {
      print('❌ Motion detection error: $e');
      return false;
    }
  }
  
  Future<List<Map<String, dynamic>>> runYoloDetection(CameraImage cameraImage) async {
    if (!_isYoloInitialized || _isRunningYolo) return [];
    
    _isRunningYolo = true;
    
    try {
      // Convert CameraImage to bytes
      final bytes = _convertYUV420ToBytes(cameraImage);
      
      // Run YOLO detection
      final detections = await _yoloService.detect(
        bytes,
        cameraImage.width,
        cameraImage.height,
      );
      
      // Filter for threats (person, fire, weapon)
      final threats = detections.where((d) {
        final label = d['label'].toString().toLowerCase();
        final confidence = d['confidence'] as double;
        
        if (confidence < 0.6) return false;
        
        return label.contains('person') ||
               label.contains('fire') ||
               label.contains('smoke') ||
               label.contains('knife') ||
               label.contains('gun') ||
               label.contains('scissors');
      }).toList();
      
      if (threats.isNotEmpty) {
        print('🚨 Threats detected: $threats');
        onObjectsDetected?.call(threats);
      }
      
      _isRunningYolo = false;
      return threats;
      
    } catch (e) {
      print('❌ YOLO detection error: $e');
      _isRunningYolo = false;
      return [];
    }
  }
  
  double _calculateMotionPercentage(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) {
      return 0.0;
    }
    
    int changedPixels = 0;
    int totalSamples = 0;
    
    // Sample every 8th pixel for performance
    for (int y = 0; y < frame1.height; y += 8) {
      for (int x = 0; x < frame1.width; x += 8) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        // Calculate luminance difference
        int l1 = (p1.r + p1.g + p1.b) ~/ 3;
        int l2 = (p2.r + p2.g + p2.b) ~/ 3;
        
        if ((l1 - l2).abs() > 30) {
          changedPixels++;
        }
        totalSamples++;
      }
    }
    
    return (changedPixels / totalSamples) * 100;
  }
  
  img.Image _convertYUV420ToImage(CameraImage cameraImage) {
    final width = cameraImage.width;
    final height = cameraImage.height;
    final image = img.Image(width: width, height: height);
    
    final yPlane = cameraImage.planes[0].bytes;
    final uPlane = cameraImage.planes[1].bytes;
    final vPlane = cameraImage.planes[2].bytes;
    final uvRowStride = cameraImage.planes[1].bytesPerRow;
    final uvPixelStride = cameraImage.planes[1].bytesPerPixel!;
    
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        final yIndex = y * cameraImage.planes[0].bytesPerRow + x;
        final uvIndex = uvPixelStride * (x >> 1) + uvRowStride * (y >> 1);
        
        final yp = yPlane[yIndex];
        final up = uPlane[uvIndex];
        final vp = vPlane[uvIndex];
        
        int r = (yp + vp * 1436 / 1024 - 179).round().clamp(0, 255);
        int g = (yp - up * 46549 / 131072 + 44 - vp * 93604 / 131072 + 91).round().clamp(0, 255);
        int b = (yp + up * 1814 / 1024 - 227).round().clamp(0, 255);
        
        image.setPixelRgba(x, y, r, g, b, 255);
      }
    }
    
    return image;
  }
  
  Uint8List _convertYUV420ToBytes(CameraImage image) {
    final img.Image imgImage = img.Image(width: image.width, height: image.height);
    final int uvRowStride = image.planes[1].bytesPerRow;
    final int uvPixelStride = image.planes[1].bytesPerPixel!;
    
    for (int y = 0; y < image.height; y++) {
      for (int x = 0; x < image.width; x++) {
        final int uvIndex = uvPixelStride * (x / 2).floor() + uvRowStride * (y / 2).floor();
        final int index = y * image.width + x;
        
        final yp = image.planes[0].bytes[index];
        final up = image.planes[1].bytes[uvIndex];
        final vp = image.planes[2].bytes[uvIndex];
        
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
  }
  
  void dispose() {
    reset();
    _yoloService.dispose();
  }
}
import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:image/image.dart' as img;
import '../workers/detection_worker.dart';

class HomeModeService {
  // Motion detection - now handled in isolate
  bool _isMotionDetected = false;
  double _motionThreshold = 25.0;
  
  // YOLO detection state
  bool _isYoloInitialized = false;
  bool _isRunningYolo = false;
  
  // Frame throttling
  DateTime _lastMotionLogTime = DateTime.now();
  int _frameCounter = 0;
  static const int PROCESS_EVERY_N_FRAMES = 2; // Process every 2nd frame
  
  // Callbacks
  Function(bool hasMotion)? onMotionDetected;
  Function(List<Map<String, dynamic>> detections)? onObjectsDetected;
  
  // Getters
  bool get isMotionDetected => _isMotionDetected;
  bool get isYoloReady => _isYoloInitialized;
  
  Future<void> initialize() async {
    try {
      // Start the detection worker isolate
      await DetectionWorker.start();
      _isYoloInitialized = true;
      print('✅ Home Mode Service initialized with isolate worker');
    } catch (e) {
      print('❌ Failed to initialize Home Mode: $e');
      _isYoloInitialized = false;
    }
  }
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }
  
  bool detectMotion(CameraImage cameraImage) {
    // Skip frames to reduce load
    _frameCounter++;
    if (_frameCounter % PROCESS_EVERY_N_FRAMES != 0) {
      return _isMotionDetected;
    }
    
    try {
      // Convert CameraImage to bytes
      final bytes = _convertYUV420ToBytes(cameraImage);
      
      // Run motion detection in background isolate
      DetectionWorker.detectMotion(
        imageBytes: bytes,
        width: cameraImage.width,
        height: cameraImage.height,
        motionThreshold: _motionThreshold,
      ).then((hasMotion) {
        final now = DateTime.now();
        if (now.difference(_lastMotionLogTime).inSeconds > 2) {
          _lastMotionLogTime = now;
          if (hasMotion) {
            print('🎥 Motion detected in isolate');
          }
        }
        
        if (_isMotionDetected != hasMotion) {
          _isMotionDetected = hasMotion;
          onMotionDetected?.call(_isMotionDetected);
        }
      }).catchError((e) {
        print('❌ Motion detection error in isolate: $e');
      });
      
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
      final bytes = _convertYUV420ToBytes(cameraImage);
      
      // Run YOLO detection in background isolate
      final detections = await DetectionWorker.detectFrame(
        imageBytes: bytes,
        width: cameraImage.width,
        height: cameraImage.height,
        motionThreshold: _motionThreshold,
      );
      
      // Filter for threats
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
        print('🚨 YOLO: ${threats.length} threats detected!');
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
    _frameCounter = 0;
  }
  
  void dispose() {
    reset();
    DetectionWorker.stop();
  }
}
import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'multi_model_service.dart';

class CameraManagerService {
  final MultiModelService _modelService = MultiModelService();
  
  // Motion detection state
  img.Image? _previousFrame;
  double _motionThreshold = 25.0;
  bool _hasMotion = false;
  DateTime _lastDetectionTime = DateTime.now();
  
  // Callbacks
  Function(List<Map<String, dynamic>> detections)? onThreatDetected;
  Function(bool hasMotion)? onMotionDetected;
  
  Future<void> initializeModels() async {
    await _modelService.loadAllModels();
  }
  
  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }
  
  Future<void> processFrame(String cameraId, Uint8List frameBytes) async {
    try {
      final currentFrame = img.decodeImage(frameBytes);
      if (currentFrame == null) return;
      
      // Motion detection
      bool hasMotion = false;
      double motionPercentage = 0.0;
      
      if (_previousFrame != null) {
        motionPercentage = _calculateMotionPercentage(_previousFrame!, currentFrame);
        hasMotion = motionPercentage > _motionThreshold;
        
        if (hasMotion != _hasMotion) {
          _hasMotion = hasMotion;
          onMotionDetected?.call(hasMotion);
        }
        
        // Run detection only if motion detected and enough time passed
        if (hasMotion) {
          final now = DateTime.now();
          if (now.difference(_lastDetectionTime).inMilliseconds >= 500) {
            _lastDetectionTime = now;
            
            // Run all detections
            final results = await _modelService.detectAll(frameBytes);
            
            // Convert results to list for callback
            final detections = <Map<String, dynamic>>[];
            
            for (var type in results.keys) {
              for (var detection in results[type]!) {
                detections.add({
                  'label': detection.label,
                  'confidence': detection.confidence,
                  'type': type.toString(),
                  'bbox': detection.bbox,
                });
              }
            }
            
            if (detections.isNotEmpty) {
              print('🎯 Detected: ${detections.length} threats');
              onThreatDetected?.call(detections);
            }
          }
        }
      }
      
      _previousFrame = currentFrame;
      
    } catch (e) {
      print('❌ Frame processing error: $e');
    }
  }
  
  double _calculateMotionPercentage(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) return 0.0;
    
    int changedPixels = 0;
    int totalSamples = 0;
    
    for (int y = 0; y < frame1.height; y += 10) {
      for (int x = 0; x < frame1.width; x += 10) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        int l1 = (p1.r + p1.g + p1.b) ~/ 3;
        int l2 = (p2.r + p2.g + p2.b) ~/ 3;
        
        if ((l1 - l2).abs() > 30) changedPixels++;
        totalSamples++;
      }
    }
    
    return (changedPixels / totalSamples) * 100;
  }
  
  void dispose() {
    _modelService.dispose();
  }
}
import 'dart:typed_data';
import 'package:image/image.dart' as img;

class MotionDetectorService {
  img.Image? _lastFrame;
  double _threshold = 25.0;
  double _lastMotionPercentage = 0.0;
  
  void setThreshold(double threshold) {
    _threshold = threshold.clamp(5.0, 50.0);
  }
  
  double get lastMotionPercentage => _lastMotionPercentage;
  
  bool detectMotion(Uint8List currentFrameBytes) {
    try {
      final currentFrame = img.decodeImage(currentFrameBytes);
      if (currentFrame == null) return false;
      
      if (_lastFrame == null) {
        _lastFrame = currentFrame;
        return false;
      }
      
      final motionPercentage = _calculateMotionPercentage(_lastFrame!, currentFrame);
      _lastMotionPercentage = motionPercentage;
      _lastFrame = currentFrame;
      
      return motionPercentage > _threshold;
      
    } catch (e) {
      print('❌ Motion detection error: $e');
      return false;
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
  
  void reset() {
    _lastFrame = null;
    _lastMotionPercentage = 0.0;
  }
}
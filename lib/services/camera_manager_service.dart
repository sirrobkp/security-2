import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';
import 'package:image/image.dart' as img;
import 'multi_model_service.dart';

enum CameraType { phone, rtsp }

class CameraConfig {
  final String id;
  final String name;
  final CameraType type;
  final String? rtspUrl;
  final bool isActive;
  final int motionSensitivity; // 1-100
  
  CameraConfig({
    required this.id,
    required this.name,
    required this.type,
    this.rtspUrl,
    this.isActive = true,
    this.motionSensitivity = 30,
  });
}

class CameraStream {
  final String cameraId;
  final VlcPlayerController? rtspController;
  final Stream<Uint8List> frameStream;
  bool hasMotion = false;
  DateTime lastMotionTime = DateTime.now();
  DateTime lastDetectionTime = DateTime.now();
  
  CameraStream({
    required this.cameraId,
    required this.frameStream,
    this.rtspController,
  });
}

class CameraManagerService {
  final Map<String, CameraStream> _activeStreams = {};
  final Map<String, CameraConfig> _configs = {};
  
  // Motion detection
  final Map<String, img.Image?> _previousFrames = {};
  final Map<String, double> _motionThresholds = {};
  
  // Callbacks
  Function(String cameraId, Detection detection)? onThreatDetected;
  Function(String cameraId, bool hasMotion)? onMotionDetected;
  
  // Get active camera count
  int get activeCameraCount => _activeStreams.length;
  
  // Configure cameras based on subscription
  Future<void> configureCameras(List<CameraConfig> configs, int maxCameras) async {
    // Limit based on subscription
    final limitedConfigs = configs.take(maxCameras).toList();
    
    // Stop any existing streams
    await stopAllStreams();
    
    // Start new streams
    for (var config in limitedConfigs) {
      if (config.isActive) {
        await startCameraStream(config);
      }
    }
    
    print('📹 Configured ${limitedConfigs.length} cameras');
  }
  
  Future<void> startCameraStream(CameraConfig config) async {
    try {
      if (config.type == CameraType.rtsp && config.rtspUrl != null) {
        // RTSP stream
        final controller = VlcPlayerController.network(
          config.rtspUrl!,
          hwAcc: HwAcc.full,
          autoPlay: true,
          options: VlcPlayerOptions(
            advanced: VlcAdvancedOptions([
              VlcAdvancedOptions.networkCaching(300),
            ]),
          ),
        );
        
        await controller.initialize();
        
        // Create frame stream (simplified - you'll need actual frame extraction)
        final frameStream = _createFrameStreamFromRtsp(controller);
        
        _activeStreams[config.id] = CameraStream(
          cameraId: config.id,
          frameStream: frameStream,
          rtspController: controller,
        );
        
        _motionThresholds[config.id] = config.motionSensitivity.toDouble();
        
        print('✅ Started RTSP stream: ${config.name}');
      }
      // Add phone camera support similarly
      
    } catch (e) {
      print('❌ Failed to start camera ${config.name}: $e');
    }
  }
  
  Stream<Uint8List> _createFrameStreamFromRtsp(VlcPlayerController controller) {
    // Implement frame capture from RTSP
    // This is a placeholder - you'll need actual frame extraction
    return Stream.periodic(
      const Duration(milliseconds: 500),
      (_) => Uint8List(0),
    );
  }
  
  // Motion detection per camera
  bool detectMotion(String cameraId, Uint8List frameBytes) {
    try {
      img.Image currentFrame = img.decodeImage(frameBytes)!;
      img.Image? previousFrame = _previousFrames[cameraId];
      
      if (previousFrame == null) {
        _previousFrames[cameraId] = currentFrame;
        return false;
      }
      
      // Calculate motion percentage
      double motionPercentage = _calculateMotionPercentage(previousFrame, currentFrame);
      
      _previousFrames[cameraId] = currentFrame;
      
      bool hasMotion = motionPercentage > (_motionThresholds[cameraId] ?? 30);
      
      if (hasMotion) {
        final stream = _activeStreams[cameraId];
        if (stream != null) {
          stream.hasMotion = true;
          stream.lastMotionTime = DateTime.now();
        }
        onMotionDetected?.call(cameraId, true);
      }
      
      return hasMotion;
      
    } catch (e) {
      print('❌ Motion detection error for camera $cameraId: $e');
      return false;
    }
  }
  
  double _calculateMotionPercentage(img.Image frame1, img.Image frame2) {
    if (frame1.width != frame2.width || frame1.height != frame2.height) {
      return 0.0;
    }
    
    int changedPixels = 0;
    int totalSamples = 0;
    
    // Sample every 10th pixel for performance
    for (int y = 0; y < frame1.height; y += 10) {
      for (int x = 0; x < frame1.width; x += 10) {
        final p1 = frame1.getPixel(x, y);
        final p2 = frame2.getPixel(x, y);
        
        // Luminance difference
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
  
  // Check if it's time to run detection on a camera
  bool shouldRunDetection(String cameraId) {
    final stream = _activeStreams[cameraId];
    if (stream == null) return false;
    
    // Only run if motion detected and not too frequent
    if (!stream.hasMotion) return false;
    
    final now = DateTime.now();
    final timeSinceLastDetection = now.difference(stream.lastDetectionTime);
    
    // Run detection every 2 seconds max
    return timeSinceLastDetection.inSeconds >= 2;
  }
  
  Future<void> stopAllStreams() async {
    for (var stream in _activeStreams.values) {
      await stream.rtspController?.stop();
      await stream.rtspController?.dispose();
    }
    _activeStreams.clear();
    _previousFrames.clear();
    _motionThresholds.clear();
  }
  
  void dispose() {
    stopAllStreams();
  }
}
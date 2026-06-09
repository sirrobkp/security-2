import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';
import 'package:video_thumbnail/video_thumbnail.dart';

class RtspPlayerService {
  final String url;
  final String cameraId;
  final String cameraName;
  
  VideoPlayerController? _controller;
  Timer? _frameCaptureTimer;
  bool _isInitialized = false;
  bool _isCapturing = false;
  Duration _lastCapturePosition = Duration.zero;
  
  // Callback for frame capture (feeds into motion detection)
  Function(Uint8List)? onFrame;
  
  RtspPlayerService({
    required this.url,
    required this.cameraId,
    required this.cameraName,
  });
  
  Future<VideoPlayerController?> initialize() async {
    try {
      print('🎬 Initializing RTSP camera: $cameraName');
      print('   URL: $url');
      
      _controller = VideoPlayerController.network(url);
      await _controller!.initialize();
      await _controller!.play();
      
      _isInitialized = true;
      print('✅ RTSP camera initialized: $cameraName');
      
      // Start capturing frames for motion detection
      _startFrameCapture();
      
      return _controller;
      
    } catch (e) {
      print('❌ Failed to initialize RTSP camera $cameraName: $e');
      return null;
    }
  }
  
  void _startFrameCapture() {
    _frameCaptureTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) async {
      if (_isCapturing || _controller == null || !_controller!.value.isPlaying) return;
      _isCapturing = true;
      
      try {
        final position = await _controller!.position;
        
        // Don't capture same frame twice
        if (position == _lastCapturePosition) {
          _isCapturing = false;
          return;
        }
        _lastCapturePosition = position!;
        
        // Capture frame at current position
        final thumbnailData = await VideoThumbnail.thumbnailData(
          video: url,
          imageFormat: ImageFormat.JPEG,
          maxWidth: 640,
          quality: 50,
          timeMs: position!.inMilliseconds,
        );
        
        if (thumbnailData != null && thumbnailData.isNotEmpty && onFrame != null) {
          onFrame!(thumbnailData);
        }
        
      } catch (e) {
        // Silent fail - frame capture may fail occasionally
      } finally {
        _isCapturing = false;
      }
    });
  }
  
  void stopFrameCapture() {
    _frameCaptureTimer?.cancel();
    _frameCaptureTimer = null;
  }
  
  VideoPlayerController? get controller => _controller;
  
  Future<void> dispose() async {
    stopFrameCapture();
    await _controller?.dispose();
    _controller = null;
    _isInitialized = false;
  }
}
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:video_player/video_player.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import '../services/rtsp_player_service.dart';
import '../services/camera_manager_service.dart';

class FullscreenCamera extends StatefulWidget {
  final String cameraName;
  final CameraController? phoneController;
  final VideoPlayerController? videoController;
  final String? rtspUrl;
  final bool isPhoneCamera;
  final CameraManagerService? cameraManager;

  const FullscreenCamera({
    super.key,
    required this.cameraName,
    this.phoneController,
    this.videoController,
    this.rtspUrl,
    this.isPhoneCamera = false,
    this.cameraManager,
  });

  @override
  State<FullscreenCamera> createState() => _FullscreenCameraState();
}

class _FullscreenCameraState extends State<FullscreenCamera> with SingleTickerProviderStateMixin {
  RtspPlayerService? _rtspService;
  VideoPlayerController? _controller;
  bool _isInitializing = false;
  bool _controlsVisible = true;
  late AnimationController _controlsAnimationController;
  late Animation<double> _controlsAnimation;
  Timer? _hideControlsTimer;

  @override
  void initState() {
    super.initState();
    _controlsAnimationController = AnimationController(vsync: this, duration: const Duration(milliseconds: 300));
    _controlsAnimation = CurvedAnimation(parent: _controlsAnimationController, curve: Curves.easeInOut);
    _controlsAnimationController.forward();
    _startHideControlsTimer();
    
    if (!widget.isPhoneCamera && widget.rtspUrl != null) {
      _initializeRtspPlayer();
    }
  }

  Future<void> _initializeRtspPlayer() async {
    if (_isInitializing) return;
    _isInitializing = true;
    try {
      _rtspService = RtspPlayerService(
        url: widget.rtspUrl!,
        cameraId: 'fullscreen',
        cameraName: widget.cameraName,
      );
      _rtspService!.onFrame = (frameBytes) {
        if (widget.cameraManager != null) {
          widget.cameraManager!.processFrame('fullscreen', frameBytes);
        }
      };
      _controller = await _rtspService!.initialize();
      setState(() {});
    } catch (e) {
      print('Fullscreen RTSP error: $e');
    } finally {
      _isInitializing = false;
    }
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    _hideControlsTimer = Timer(const Duration(seconds: 3), () {
      if (mounted && _controlsVisible) {
        setState(() {
          _controlsVisible = false;
          _controlsAnimationController.reverse();
        });
      }
    });
  }

  void _toggleControls() {
    setState(() {
      _controlsVisible = !_controlsVisible;
      if (_controlsVisible) {
        _controlsAnimationController.forward();
        _startHideControlsTimer();
      } else {
        _controlsAnimationController.reverse();
        _hideControlsTimer?.cancel();
      }
    });
  }

  @override
  void dispose() {
    _hideControlsTimer?.cancel();
    _controlsAnimationController.dispose();
    _rtspService?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        onTap: _toggleControls,
        child: Stack(
          children: [
            Center(
              child: widget.isPhoneCamera && widget.phoneController != null
                  ? CameraPreview(widget.phoneController!)
                  : _controller != null && _controller!.value.isInitialized
                      ? VideoPlayer(_controller!)
                      : _isInitializing
                          ? const CircularProgressIndicator(color: Color(0xFF3b82f6))
                          : Container(color: Colors.black, child: const Center(child: Text('Camera not available', style: TextStyle(color: Colors.white)))),
            ),
            AnimatedBuilder(
              animation: _controlsAnimation,
              builder: (context, child) => Positioned(
                top: 0, left: 0, right: 0,
                child: Container(
                  height: 100,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.black.withOpacity(0.7), Colors.transparent])),
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), borderRadius: BorderRadius.circular(20)),
                            child: Row(
                              children: [
                                Icon(widget.isPhoneCamera ? FluentIcons.phone_12_regular : FluentIcons.video_16_filled, color: Colors.white, size: 16),
                                const SizedBox(width: 8),
                                Text(widget.cameraName, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
                              ],
                            ),
                          ),
                          const Spacer(),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                            decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), borderRadius: BorderRadius.circular(20)),
                            child: Text(_getCurrentTime(), style: const TextStyle(color: Colors.white, fontSize: 14)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AnimatedBuilder(
              animation: _controlsAnimation,
              builder: (context, child) => Positioned(
                bottom: 0, left: 0, right: 0,
                child: Container(
                  height: 100,
                  decoration: BoxDecoration(gradient: LinearGradient(colors: [Colors.black.withOpacity(0.7), Colors.transparent])),
                  child: SafeArea(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (!widget.isPhoneCamera && _controller != null)
                            _buildControlButton(
                              icon: _controller!.value.isPlaying ? Icons.pause : Icons.play_arrow,
                              onPressed: () {
                                if (_controller!.value.isPlaying) {
                                  _controller!.pause();
                                } else {
                                  _controller!.play();
                                }
                                setState(() {});
                              },
                            ),
                          if (!widget.isPhoneCamera && _controller != null) const SizedBox(width: 24),
                          _buildControlButton(
                            icon: FluentIcons.full_screen_minimize_16_regular,
                            onPressed: () => Navigator.pop(context),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildControlButton({required IconData icon, required VoidCallback onPressed}) => GestureDetector(
    onTap: onPressed,
    child: Container(
      width: 50, height: 50,
      decoration: BoxDecoration(color: Colors.white.withOpacity(0.2), shape: BoxShape.circle),
      child: Icon(icon, color: Colors.white, size: 28),
    ),
  );

  String _getCurrentTime() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }
}
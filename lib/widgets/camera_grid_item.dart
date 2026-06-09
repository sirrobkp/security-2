import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:video_player/video_player.dart';
import 'fullscreen_camera.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import '../services/rtsp_player_service.dart';
import '../services/camera_manager_service.dart';

enum CameraSource { phone, rtsp, placeholder }

class CameraGridItem extends StatefulWidget {
  final String cameraId;
  final String cameraName;
  final CameraSource source;
  final CameraController? phoneController;
  final VideoPlayerController? videoController;
  final String? rtspUrl;
  final bool hasMotion;
  final bool isSelected;
  final bool isOnline;  // NEW: LED status
  final VoidCallback? onTap;
  final VoidCallback? onFullscreen;
  final Widget? overlayWidget;
  final CameraManagerService? cameraManager;

  const CameraGridItem({
    super.key,
    required this.cameraId,
    required this.cameraName,
    required this.source,
    this.phoneController,
    this.videoController,
    this.rtspUrl,
    this.hasMotion = false,
    this.isSelected = false,
    this.isOnline = true,  // NEW: default to online
    this.onTap,
    this.onFullscreen,
    this.overlayWidget,
    this.cameraManager,
  });

  @override
  State<CameraGridItem> createState() => _CameraGridItemState();
}

class _CameraGridItemState extends State<CameraGridItem> {
  RtspPlayerService? _rtspService;
  VideoPlayerController? _controller;
  bool _isInitializing = false;

  @override
  void initState() {
    super.initState();
    if (widget.source == CameraSource.rtsp && widget.rtspUrl != null) {
      _initializeRtspPlayer();
    } else if (widget.videoController != null) {
      _controller = widget.videoController;
    }
  }

  Future<void> _initializeRtspPlayer() async {
    if (_isInitializing) return;
    _isInitializing = true;

    try {
      _rtspService = RtspPlayerService(
        url: widget.rtspUrl!,
        cameraId: widget.cameraId,
        cameraName: widget.cameraName,
      );

      _rtspService!.onFrame = (frameBytes) {
        if (widget.cameraManager != null) {
          widget.cameraManager!.processFrame(widget.cameraId, frameBytes);
        }
      };

      _controller = await _rtspService!.initialize();

      setState(() {});
    } catch (e) {
      print('Error initializing RTSP: $e');
    } finally {
      _isInitializing = false;
    }
  }

  @override
  void dispose() {
    _rtspService?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.source == CameraSource.placeholder) {
      return _buildPlaceholder();
    }

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: widget.isSelected
                  ? const Color(0xFF3b82f6)
                  : widget.hasMotion
                      ? const Color(0xFFf97316).withOpacity(0.5)
                      : Colors.white.withOpacity(0.1),
              width: widget.isSelected ? 3 : 1,
            ),
            boxShadow: widget.isSelected
                ? [BoxShadow(color: const Color(0xFF3b82f6).withOpacity(0.3), blurRadius: 10, spreadRadius: 2)]
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: Stack(
              fit: StackFit.expand,
              children: [
                _buildCameraFeed(),
                Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Colors.transparent, Colors.black.withOpacity(0.3), Colors.black.withOpacity(0.7)],
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Row(
                    children: [
                      // LED Status Indicator
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: widget.isOnline ? Colors.green : Colors.red,
                          boxShadow: [
                            BoxShadow(
                              color: widget.isOnline ? Colors.green.withOpacity(0.5) : Colors.red.withOpacity(0.5),
                              blurRadius: 4,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.white.withOpacity(0.2)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(_getSourceIcon(), color: Colors.white, size: 10),
                            const SizedBox(width: 4),
                            Text(
                              widget.cameraName, 
                              style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600)
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // Online/Offline status text badge
                Positioned(
                  top: 8,
                  left: 70,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: widget.isOnline ? Colors.green.withOpacity(0.8) : Colors.red.withOpacity(0.8),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      widget.isOnline ? 'ONLINE' : 'OFFLINE',
                      style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
                if (widget.hasMotion)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFf97316).withOpacity(0.9),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning, color: Colors.white, size: 10),
                          SizedBox(width: 4),
                          Text('MOTION', style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  bottom: 8,
                  right: 8,
                  child: GestureDetector(
                    onTap: () => _showFullscreenCamera(context),
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(color: Colors.black.withOpacity(0.5), borderRadius: BorderRadius.circular(8)),
                      child: const Icon(FluentIcons.full_screen_maximize_16_filled, color: Colors.white, size: 14),
                    ),
                  ),
                ),
                if (widget.overlayWidget != null) widget.overlayWidget!,
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showFullscreenCamera(BuildContext context) {
    if (widget.source == CameraSource.rtsp && widget.rtspUrl != null) {
      Navigator.push(context, MaterialPageRoute(builder: (context) => FullscreenCamera(
        cameraName: widget.cameraName, 
        rtspUrl: widget.rtspUrl, 
        isPhoneCamera: false, 
        cameraManager: widget.cameraManager,
      )));
    } else if (widget.phoneController != null) {
      Navigator.push(context, MaterialPageRoute(builder: (context) => FullscreenCamera(
        cameraName: widget.cameraName, 
        phoneController: widget.phoneController, 
        isPhoneCamera: true,
      )));
    }
  }

  Widget _buildPlaceholder() {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        decoration: BoxDecoration(
          color: const Color(0xFF111827).withOpacity(0.5),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: Colors.white.withOpacity(0.05),
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.videocam_off,
                    size: 32,
                    color: Colors.white.withOpacity(0.2),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Offline',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.3),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: 8,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.cameraName,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCameraFeed() {
    // Phone camera feed
    if (widget.source == CameraSource.phone && widget.phoneController != null) {
      return FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: widget.phoneController!.value.previewSize?.width ?? 1,
          height: widget.phoneController!.value.previewSize?.height ?? 1,
          child: CameraPreview(widget.phoneController!),
        ),
      );
    }
    
    // Video file playback (for upload testing)
    if (widget.videoController != null && widget.videoController!.value.isInitialized) {
      return VideoPlayer(widget.videoController!);
    }
    
    // RTSP camera feed
    if ((widget.source == CameraSource.rtsp) && _controller != null && _controller!.value.isInitialized) {
      return VideoPlayer(_controller!);
    }
    
    // Default: dark screen with camera icon and offline status
    return Container(
      color: const Color(0xFF111827).withOpacity(0.5),
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              widget.isOnline ? FluentIcons.video_16_regular : FluentIcons.video_off_16_regular,
              color: Colors.white.withOpacity(widget.isOnline ? 0.5 : 0.2),
              size: 40,
            ),
            const SizedBox(height: 8),
            Text(
              widget.isOnline ? 'Connecting...' : 'Offline',
              style: TextStyle(
                color: Colors.white.withOpacity(widget.isOnline ? 0.4 : 0.2),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }

  IconData _getSourceIcon() {
    if (widget.source == CameraSource.placeholder) {
      return Icons.videocam_off;
    }
    return FluentIcons.video_16_filled;
  }
}
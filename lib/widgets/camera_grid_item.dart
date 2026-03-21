import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:flutter_vlc_player/flutter_vlc_player.dart';
import 'fullscreen_camera.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

enum CameraSource { phone, rtsp, placeholder }

class CameraGridItem extends StatelessWidget {
  final String cameraId;
  final String cameraName;
  final CameraSource source;
  final CameraController? phoneController;
  final VlcPlayerController? rtspController;
  final bool hasMotion;
  final bool isSelected;
  final VoidCallback? onTap;
  final VoidCallback? onFullscreen;
  final Widget? overlayWidget;

  const CameraGridItem({
    super.key,
    required this.cameraId,
    required this.cameraName,
    required this.source,
    this.phoneController,
    this.rtspController,
    this.hasMotion = false,
    this.isSelected = false,
    this.onTap,
    this.onFullscreen,
    this.overlayWidget,
  });

  @override
  Widget build(BuildContext context) {
    if (source == CameraSource.placeholder) {
      return _buildPlaceholder();
    }

    return AspectRatio(
      aspectRatio: 16 / 9,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          width: double.infinity,
          height: double.infinity,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isSelected
                  ? const Color(0xFF3b82f6)
                  : hasMotion
                      ? const Color(0xFFf97316).withOpacity(0.5)
                      : Colors.white.withOpacity(0.1),
              width: isSelected ? 3 : 1,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: const Color(0xFF3b82f6).withOpacity(0.3),
                      blurRadius: 10,
                      spreadRadius: 2,
                    )
                  ]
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
                      colors: [
                        Colors.transparent,
                        Colors.black.withOpacity(0.3),
                        Colors.black.withOpacity(0.7),
                      ],
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.6),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.2),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _getSourceIcon(),
                              color: Colors.white,
                              size: 10,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              cameraName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (hasMotion)
                  Positioned(
                    top: 8,
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFf97316).withOpacity(0.9),
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: const Color(0xFFf97316).withOpacity(0.5),
                            blurRadius: 8,
                          ),
                        ],
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.warning,
                            color: Colors.white,
                            size: 10,
                          ),
                          SizedBox(width: 4),
                          Text(
                            'MOTION',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 8,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Positioned(
                  bottom: 8,
                  right: 8,
                  child: GestureDetector(
                    onTap: () {
                      if (onFullscreen != null) {
                        onFullscreen!();
                      } else {
                        _showFullscreenCamera(context);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.5),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(
                        FluentIcons.full_screen_maximize_16_filled,
                        color: Colors.white,
                        size: 14,
                      ),
                    ),
                  ),
                ),
                if (overlayWidget != null) overlayWidget!,
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showFullscreenCamera(BuildContext context) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => FullscreenCamera(
          cameraName: cameraName,
          phoneController: phoneController,
          rtspController: rtspController,
          isPhoneCamera: source == CameraSource.phone,
        ),
      ),
    );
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
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.6),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withOpacity(0.2),
                  ),
                ),
                child: Text(
                  cameraName,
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
    if (source == CameraSource.phone && phoneController != null) {
      return FittedBox(
        fit: BoxFit.cover,
        child: SizedBox(
          width: phoneController!.value.previewSize?.width ?? 1,
          height: phoneController!.value.previewSize?.height ?? 1,
          child: CameraPreview(phoneController!),
        ),
      );
    } else if (source == CameraSource.rtsp && rtspController != null) {
      return VlcPlayer(
        controller: rtspController!,
        aspectRatio: 16 / 9,
        placeholder: const Center(
          child: CircularProgressIndicator(
            color: Color(0xFF3b82f6),
          ),
        ),
      );
    } else {
      return Container(
        color: const Color(0xFF111827).withOpacity(0.5),
        child: const Center(
          child: Icon(
            FluentIcons.video_16_regular,
            color: Colors.white24,
            size: 40,
          ),
        ),
      );
    }
  }

  IconData _getSourceIcon() {
    switch (source) {
      case CameraSource.phone:
        return FluentIcons.video_16_filled;
      case CameraSource.rtsp:
        return FluentIcons.video_16_filled;
      case CameraSource.placeholder:
        return Icons.videocam_off;
    }
  }
}
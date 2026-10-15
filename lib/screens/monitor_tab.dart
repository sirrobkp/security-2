import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:camera/camera.dart';
import 'package:video_player/video_player.dart';
import 'dart:io';
import '../models/alert.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/threat_alert.dart';
import '../widgets/whatsapp_modal.dart';
import '../widgets/camera_view.dart';
import '../widgets/rtsp_camera_view.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MonitorTab extends StatefulWidget {
  const MonitorTab({super.key});

  @override
  State<MonitorTab> createState() => _MonitorTabState();
}

class _MonitorTabState extends State<MonitorTab> {
  VideoPlayerController? _videoController;

  @override
  void dispose() {
    _videoController?.dispose();
    super.dispose();
  }

  Future<void> _playUploadedVideo(String videoPath) async {
    if (_videoController != null) {
      await _videoController?.dispose();
    }
    
    _videoController = VideoPlayerController.file(File(videoPath));
    await _videoController!.initialize();
    await _videoController!.play();
    setState(() {});
  }

  /// Exact replica of Settings tab camera connect logic
  Future<void> _handleStartCamera(DetectionProvider detectionProvider, AppState appState) async {
    final String videoSource = appState.videoSource;

    if (videoSource == 'rtsp') {
      await detectionProvider.stopCamera();
      await detectionProvider.startRtspStream();
      detectionProvider.startDetection();
    } else if (videoSource == 'camera') {
      await detectionProvider.stopRtspStream();
      final cameraOk = await detectionProvider.startCamera();
      if (!mounted) return;
      if (!cameraOk) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Camera failed to start. Check camera permission and try again.'),
            backgroundColor: Color(0xFFef4444),
          ),
        );
        return; // do NOT mark as connected
      }

      if (appState.isHomeMode) {
        detectionProvider.startDetection();
        detectionProvider.homeModeService.startArmingGracePeriod(
          durationSeconds: 60,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('System arming... You have 60 seconds to exit.'),
              backgroundColor: Color(0xFF3b82f6),
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } else if (videoSource == 'upload') {
      await detectionProvider.stopCamera();
      await detectionProvider.stopRtspStream();
    }

    appState.setConnected(true);
  }

  /// Exact replica of Settings tab disconnect logic
  Future<void> _handleDisconnect(DetectionProvider detectionProvider, AppState appState) async {
    await detectionProvider.stopCamera();
    await detectionProvider.stopRtspStream();
    detectionProvider.stopDetection();

    detectionProvider.homeModeService.cancelGracePeriod();

    appState.setConnected(false);
  }

  @override
  Widget build(BuildContext context) {
    return Consumer4<AppState, DetectionProvider, SubscriptionProvider, AuthProvider>(
      builder: (context, appState, detectionProvider, subscriptionProvider, authProvider, child) {
        final int maxCameras = subscriptionProvider.maxAllowedCameras;
        final bool hasCameras = maxCameras > 0 && appState.isConnected;

        // Handle video upload mode
        if (appState.videoSource == 'upload' && appState.uploadedVideoPath != null && _videoController == null) {
          _playUploadedVideo(appState.uploadedVideoPath!);
        }

        return Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFF0a0e1a),
                Color(0xFF111827),
                Color(0xFF1e3a8a),
              ],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Camera View
              if (hasCameras)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onDoubleTap: () => _handleDisconnect(detectionProvider, appState),
                      child: _buildCameraView(appState, detectionProvider),
                    ),
                  ),
                )
              else
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _handleStartCamera(detectionProvider, appState),
                          child: Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1f2937).withOpacity(0.5),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.videoOff,
                              size: 48,
                              color: Colors.white.withOpacity(0.3),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'No Cameras Connected',
                          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          maxCameras == 0 ? 'Subscribe to add cameras' : 'Connect cameras in settings',
                          style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ),

              // Panic Button at bottom (only in street mode)
              if (appState.isStreetMode && hasCameras)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    width: double.infinity,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(colors: [Color(0xFFef4444), Color(0xFFdc2626)]),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => detectionProvider.triggerPanicAlert(),
                        borderRadius: BorderRadius.circular(16),
                        child: const Center(
                          child: Text(
                            'PANIC BUTTON',
                            style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCameraView(AppState appState, DetectionProvider detectionProvider) {
    // Phone Camera
    if (appState.videoSource == 'camera') {
      return CameraView(
        isLive: detectionProvider.isCameraStarted,
        cameraId: "PHONE CAM",
        threatDetected: appState.currentThreat != null,
        cameraFeed: detectionProvider.cameraController != null && detectionProvider.isCameraStarted
            ? CameraPreview(detectionProvider.cameraController!)
            : null,
        personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
        fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
        onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
        onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
      );
    }
    
    // Uploaded Video Test
    if (appState.videoSource == 'upload' && _videoController != null) {
      return CameraView(
        isLive: true,
        cameraId: "TEST",
        threatDetected: appState.currentThreat != null,
        cameraFeed: VideoPlayer(_videoController!),
        personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
        fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
        onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
        onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
      );
    }
    
    // RTSP Camera Mode
    if (appState.videoSource == 'rtsp') {
      String cameraName = "RTSP CAM";
      String rtspUrl = "";

      if (appState.rtspConfigs.isNotEmpty) {
        cameraName = appState.rtspConfigs[0]['name'] ?? "RTSP CAM";
        rtspUrl = appState.rtspConfigs[0]['url'] ?? "";
      }
      
      Widget? rtspFeedWidget;
      if (rtspUrl.isNotEmpty) {
        rtspFeedWidget = RtspCameraView(
          rtspUrl: rtspUrl,
          onFrameCaptured: (bytes, width, height) {
            detectionProvider.processRtspFrame(bytes, width, height);
          },
        );
      }
      
      return CameraView(
        isLive: detectionProvider.isRtspStarted,
        cameraId: cameraName,
        threatDetected: appState.currentThreat != null,
        cameraFeed: rtspFeedWidget,
        personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
        fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
        onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
        onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
      );
    }
    
    // Fallback offline
    return CameraView(
      isLive: false,
      cameraId: "OFFLINE",
      threatDetected: false,
      cameraFeed: null,
      personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
      fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
      onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
      onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
    );
  }
}
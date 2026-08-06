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

  /// Helper to toggle/start the camera stream directly from the monitor view
  Future<void> _handleCameraTap(DetectionProvider detectionProvider, AppState appState) async {
    if (detectionProvider.isCameraStarted) {
      await detectionProvider.stopCamera();
    } else {
      if (!appState.isConnected) {
        appState.setConnected(true);
      }
      
      if (!detectionProvider.isCameraInitialized) {
        await detectionProvider.initializeServices();
      }
      
      await detectionProvider.startCamera();
      detectionProvider.startDetection();
    }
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
              // Camera View - Takes remaining space
              if (hasCameras)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: _buildCameraView(appState, detectionProvider),
                  ),
                )
              else
                Expanded(
                  child: Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        // Clickable camera container icon
                        GestureDetector(
                          onTap: () => _handleCameraTap(detectionProvider, appState),
                          child: Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1f2937).withOpacity(0.5),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: Colors.white.withOpacity(0.1),
                                width: 2,
                              ),
                            ),
                            child: Icon(
                              LucideIcons.videoOff,
                              size: 48,
                              color: Colors.white.withOpacity(0.5),
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'No Cameras Connected',
                          style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 8),
                        GestureDetector(
                          onTap: () => _handleCameraTap(detectionProvider, appState),
                          child: Text(
                            maxCameras == 0 
                                ? 'Subscribe to add cameras' 
                                : 'Tap icon to start camera stream',
                            style: TextStyle(
                              color: maxCameras == 0 ? Colors.white.withOpacity(0.5) : const Color(0xFF60a5fa), 
                              fontSize: 14,
                              fontWeight: maxCameras == 0 ? FontWeight.normal : FontWeight.w500,
                            ),
                          ),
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
      final bool isLive = detectionProvider.isCameraStarted;

      return GestureDetector(
        onTap: () {
          if (!isLive) {
            _handleCameraTap(detectionProvider, appState);
          }
        },
        child: CameraView(
          isLive: isLive,
          cameraId: "PHONE CAM",
          threatDetected: appState.currentThreat != null,
          cameraFeed: detectionProvider.cameraController != null && isLive
              ? CameraPreview(detectionProvider.cameraController!)
              : null,
          onDoubleTap: () async {
            if (detectionProvider.isCameraStarted) {
              await detectionProvider.stopCamera();
            }
          },
          personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
          fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
          onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
          onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
        ),
      );
    }
    
    // Uploaded Video Test
    if (appState.videoSource == 'upload' && _videoController != null) {
      return CameraView(
        isLive: true,
        cameraId: "TEST",
        threatDetected: appState.currentThreat != null,
        cameraFeed: VideoPlayer(_videoController!),
        onDoubleTap: () async {
          if (detectionProvider.isCameraStarted) {
            await detectionProvider.stopCamera();
          }
        },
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
        onDoubleTap: () async {
          if (detectionProvider.isCameraStarted || detectionProvider.isRtspStarted) {
            await detectionProvider.stopCamera();
          }
        },
        personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
        fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
        onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
        onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
      );
    }
    
    // Fallback offline view wrapped with tap trigger
    return GestureDetector(
      onTap: () => _handleCameraTap(detectionProvider, appState),
      child: CameraView(
        isLive: false,
        cameraId: "OFFLINE",
        threatDetected: false,
        cameraFeed: null,
        onDoubleTap: () async {
          if (detectionProvider.isCameraStarted) {
            await detectionProvider.stopCamera();
          }
        },
        personDetectionEnabled: appState.detectionSettings['intrusion'] ?? true,
        fireDetectionEnabled: appState.detectionSettings['fire'] ?? true,
        onPersonDetectionToggle: () => appState.toggleDetectionSetting('intrusion'),
        onFireDetectionToggle: () => appState.toggleDetectionSetting('fire'),
      ),
    );
  }
}
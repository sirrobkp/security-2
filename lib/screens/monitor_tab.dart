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
import '../widgets/zone_widgets.dart';
import '../services/zone_service.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MonitorTab extends StatefulWidget {
  const MonitorTab({super.key});

  @override
  State<MonitorTab> createState() => _MonitorTabState();
}

class _MonitorTabState extends State<MonitorTab> {
  VideoPlayerController? _videoController;
  ZoneEditorController? _zoneEditor; // non-null while the user is drawing a zone

  @override
  void dispose() {
    _videoController?.dispose();
    _zoneEditor?.dispose();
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

  // ── Detection zone ─────────────────────────────────────────────────────

  /// Zones are remembered per camera source.
  String _zoneKeyFor(AppState appState) {
    switch (appState.videoSource) {
      case 'rtsp':
        final url = appState.rtspConfigs.isNotEmpty
            ? (appState.rtspConfigs[0]['url'] ?? '')
            : '';
        return ZoneService.keyForUrl(url);
      case 'upload':
        return 'upload';
      default:
        return 'camera';
    }
  }

  /// Tells ZoneService which source is on screen and which camera (if any)
  /// produces the frames, so detections can be mapped onto the view.
  void _syncZoneContext(AppState appState, DetectionProvider detectionProvider) {
    final zs = ZoneService.instance;
    zs.bindCamera(
      appState.videoSource == 'camera' ? detectionProvider.cameraController : null,
    );
    final key = _zoneKeyFor(appState);
    if (zs.activeKey != key) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) zs.setActiveSource(key);
      });
    }
  }

  void _startZoneEdit() {
    if (_zoneEditor != null) return;
    final existing = ZoneService.instance.activeZone;
    setState(() => _zoneEditor = ZoneEditorController(initial: existing?.points));
  }

  Future<void> _saveZoneEdit() async {
    final editor = _zoneEditor;
    if (editor == null || !editor.canSave) return;
    await ZoneService.instance.saveZone(editor.points);
    if (!mounted) return;
    setState(() => _zoneEditor = null);
    _disposeEditorLater(editor);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Zone saved — the alarm now only sounds for a person or fire inside it.'),
        backgroundColor: Color(0xFF16a34a),
        duration: Duration(seconds: 4),
      ),
    );
  }

  void _cancelZoneEdit() {
    final editor = _zoneEditor;
    if (editor == null) return;
    setState(() => _zoneEditor = null);
    _disposeEditorLater(editor);
  }

  // Dispose after the frame so no widget is still listening when it happens.
  void _disposeEditorLater(ZoneEditorController editor) {
    WidgetsBinding.instance.addPostFrameCallback((_) => editor.dispose());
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

        _syncZoneContext(appState, detectionProvider);
        if (!hasCameras && _zoneEditor != null) {
          // Camera went away while drawing — don't strand the user in the editor.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _cancelZoneEdit();
          });
        }

        // Handle video upload mode
        if (appState.videoSource == 'upload' && appState.uploadedVideoPath != null && _videoController == null) {
          _playUploadedVideo(appState.uploadedVideoPath!);
        }

        final content = Container(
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
          // Nothing here scrolls, so keep the controls above the floating bar.
          padding: EdgeInsets.only(bottom: MediaQuery.of(context).padding.bottom),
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
                      // Off while drawing: quick successive taps add corners and
                      // must not disconnect the camera.
                      onDoubleTap: _zoneEditor == null
                          ? () => _handleDisconnect(detectionProvider, appState)
                          : null,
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
                        // Focusable so a TV remote can press it (OK) — a plain
                        // GestureDetector can't be reached with a D-pad.
                        TvFocusable(
                          autofocus: true,
                          borderRadius: 80,
                          onActivate: () => _handleStartCamera(detectionProvider, appState),
                          builder: (context, focused) => Container(
                            padding: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1f2937).withOpacity(0.5),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              LucideIcons.videoOff,
                              size: 48,
                              color: Colors.white.withOpacity(focused ? 0.9 : 0.3),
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

              // Detection zone: status bar, or the drawing toolbar while editing
              if (hasCameras)
                _zoneEditor != null
                    ? ZoneEditorToolbar(
                        controller: _zoneEditor!,
                        onSave: _saveZoneEdit,
                        onCancel: _cancelZoneEdit,
                      )
                    : ZoneBar(onDraw: _startZoneEdit, onEdit: _startZoneEdit),

              // Panic Button at bottom (only in street mode, hidden while drawing)
              if (appState.isStreetMode && hasCameras && _zoneEditor == null)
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

        // While drawing, Back (phone or TV remote) cancels the editor instead
        // of leaving the screen.
        return PopScope(
          canPop: _zoneEditor == null || !hasCameras,
          onPopInvokedWithResult: (didPop, result) {
            if (!didPop && _zoneEditor != null) _cancelZoneEdit();
          },
          child: content,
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
        zoneEditor: _zoneEditor,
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
        zoneEditor: _zoneEditor,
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
        zoneEditor: _zoneEditor,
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
      zoneEditor: _zoneEditor,
    );
  }
}
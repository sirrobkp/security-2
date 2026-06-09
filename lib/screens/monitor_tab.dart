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
import '../widgets/camera_grid_item.dart';
import '../widgets/stat_card.dart';
import '../widgets/whatsapp_modal.dart';
import '../widgets/fullscreen_camera.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class MonitorTab extends StatefulWidget {
  const MonitorTab({super.key});

  @override
  State<MonitorTab> createState() => _MonitorTabState();
}

class _MonitorTabState extends State<MonitorTab> {
  int _selectedCameraIndex = -1;
  bool _isGridView = true;
  VideoPlayerController? _videoController;
  
  final List<Map<String, dynamic>> _mockCameras = const [
    {'name': 'Front Door', 'hasMotion': false, 'isOnline': true},
    {'name': 'Back Yard', 'hasMotion': true, 'isOnline': true},
    {'name': 'Garage', 'hasMotion': false, 'isOnline': false},
    {'name': 'Living Room', 'hasMotion': false, 'isOnline': true},
    {'name': 'Kitchen', 'hasMotion': false, 'isOnline': true},
    {'name': 'Driveway', 'hasMotion': true, 'isOnline': true},
    {'name': 'Side Gate', 'hasMotion': false, 'isOnline': false},
    {'name': 'Patio', 'hasMotion': false, 'isOnline': true},
  ];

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

  @override
  Widget build(BuildContext context) {
    return Consumer4<AppState, DetectionProvider, SubscriptionProvider, AuthProvider>(
      builder: (context, appState, detectionProvider, subscriptionProvider, authProvider, child) {
        final int maxCameras = subscriptionProvider.maxAllowedCameras;
        final bool hasCameras = maxCameras > 0 && appState.isConnected;
        
        int crossAxisCount = 1;
        double childAspectRatio = 16 / 9;
        if (maxCameras > 1 && appState.videoSource != 'camera') {
          crossAxisCount = 2;
          childAspectRatio = 16 / 10;
        }

        // Handle video upload mode
        if (appState.videoSource == 'upload' && appState.uploadedVideoPath != null && _videoController == null) {
          _playUploadedVideo(appState.uploadedVideoPath!);
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (appState.currentThreat != null) ...[
                ThreatAlert(
                  alert: appState.currentThreat!,
                  onDismiss: () => appState.dismissCurrentThreat(),
                  onSendWhatsApp: () {
                    showModalBottomSheet(
                      context: context,
                      isScrollControlled: true,
                      backgroundColor: Colors.transparent,
                      builder: (context) => WhatsAppModal(
                        alert: appState.currentThreat!,
                        phoneNumbers: appState.phoneNumbers,
                      ),
                    );
                  },
                ),
                const SizedBox(height: 20),
              ],

              if (hasCameras) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      appState.videoSource == 'camera' ? 'Phone Camera' : (appState.videoSource == 'upload' ? 'Test Video' : 'Live Cameras'),
                      style: TextStyle(color: Colors.white.withOpacity(0.9), fontSize: 18, fontWeight: FontWeight.w600),
                    ),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: appState.videoSource == 'camera' ? const Color(0xFF3b82f6).withOpacity(0.2) : 
                                   (appState.videoSource == 'upload' ? const Color(0xFFf97316).withOpacity(0.2) : const Color(0xFFa855f7).withOpacity(0.2)),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                appState.videoSource == 'camera' ? FluentIcons.phone_12_regular :
                                (appState.videoSource == 'upload' ? Icons.upload_file : FluentIcons.video_16_filled),
                                color: appState.videoSource == 'camera' ? const Color(0xFF3b82f6) : 
                                       (appState.videoSource == 'upload' ? const Color(0xFFf97316) : const Color(0xFFa855f7)),
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                appState.videoSource == 'camera' ? 'PHONE' : (appState.videoSource == 'upload' ? 'TEST' : 'RTSP'),
                                style: TextStyle(
                                  color: appState.videoSource == 'camera' ? const Color(0xFF3b82f6) : 
                                         (appState.videoSource == 'upload' ? const Color(0xFFf97316) : const Color(0xFFa855f7)),
                                  fontSize: 10, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (maxCameras > 1 && appState.videoSource != 'camera')
                          IconButton(
                            onPressed: () => setState(() => _isGridView = !_isGridView),
                            icon: Icon(_isGridView ? FluentIcons.list_16_filled : FluentIcons.grid_16_filled, color: Colors.white.withOpacity(0.7), size: 20),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Handle different video sources
                if (appState.videoSource == 'camera')
                  _buildPhoneCameraView(detectionProvider, appState, subscriptionProvider)
                else if (appState.videoSource == 'upload' && _videoController != null)
                  _buildVideoTestView(detectionProvider, appState, subscriptionProvider)
                else if (appState.videoSource == 'rtsp')
                  (maxCameras == 1
                    ? _buildSingleCamera(appState)
                    : (_isGridView 
                        ? _buildCameraGrid(maxCameras, crossAxisCount, childAspectRatio, appState)
                        : _buildCameraList(maxCameras, appState))),
                
                // REMOVED: The 4 stat cards (Status, Uptime, Alerts Today, Detection)
                // Now only the Panic Button remains if in street mode
                
                if (appState.isStreetMode)
                  const SizedBox(height: 20),
                
                if (appState.isStreetMode)
                  Container(
                    width: double.infinity, 
                    height: 60,
                    decoration: BoxDecoration(gradient: const LinearGradient(colors: [Color(0xFFef4444), Color(0xFFdc2626)]), borderRadius: BorderRadius.circular(16)),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => detectionProvider.triggerPanicAlert(),
                        borderRadius: BorderRadius.circular(16),
                        child: const Center(child: Text('PANIC BUTTON', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold))),
                      ),
                    ),
                  ),
              ] else ...[
                Center(
                  child: Column(
                    children: [
                      const SizedBox(height: 60),
                      Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(color: const Color(0xFF1f2937).withOpacity(0.5), shape: BoxShape.circle),
                        child: Icon(LucideIcons.videoOff, size: 48, color: Colors.white.withOpacity(0.3))),
                      const SizedBox(height: 24),
                      const Text('No Cameras Connected', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      Text(maxCameras == 0 ? 'Subscribe to add cameras' : 'Connect cameras in settings', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 14)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildVideoTestView(DetectionProvider detectionProvider, AppState appState, SubscriptionProvider subscriptionProvider) {
    if (_videoController == null) return const SizedBox.shrink();
    
    return CameraGridItem(
      cameraId: 'test_video',
      cameraName: 'Test Video',
      source: CameraSource.rtsp,
      videoController: _videoController,
      hasMotion: detectionProvider.isMotionDetected,
      isSelected: false,
      isOnline: true,
      onFullscreen: () {
        _showFullscreenCamera(context, -1, 'Test Video', null, _videoController, null);
      },
    );
  }

  Widget _buildPhoneCameraView(DetectionProvider detectionProvider, AppState appState, SubscriptionProvider subscriptionProvider) {
    if (subscriptionProvider.maxAllowedCameras == 1) {
      return CameraGridItem(
        cameraId: 'phone_camera', 
        cameraName: 'Phone Camera', 
        source: CameraSource.phone,
        phoneController: detectionProvider.cameraController, 
        hasMotion: detectionProvider.isMotionDetected, 
        isSelected: false,
        isOnline: detectionProvider.isCameraStarted,
        onFullscreen: () => _showFullscreenCamera(context, -1, 'Phone Camera', detectionProvider.cameraController, null, null),
      );
    }
    return Column(
      children: [
        CameraGridItem(
          cameraId: 'phone_camera', 
          cameraName: 'Phone Camera', 
          source: CameraSource.phone,
          phoneController: detectionProvider.cameraController, 
          hasMotion: detectionProvider.isMotionDetected,
          isOnline: detectionProvider.isCameraStarted,
          onFullscreen: () => _showFullscreenCamera(context, -1, 'Phone Camera', detectionProvider.cameraController, null, null),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFF1f2937).withOpacity(0.5), borderRadius: BorderRadius.circular(12)),
          child: Row(
            children: [
              const Icon(Icons.info_outline, color: Color(0xFF60a5fa), size: 16),
              const SizedBox(width: 8),
              Expanded(child: Text('Phone camera active. ${subscriptionProvider.maxAllowedCameras - 1} RTSP cameras offline. Switch to RTSP mode in Settings to use all cameras.', style: const TextStyle(color: Colors.white70, fontSize: 12))),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSingleCamera(AppState appState) {
    final cameraData = _mockCameras[0];
    final isActive = appState.videoSource == 'rtsp';
    if (isActive && appState.rtspConfigs.isNotEmpty) {
      final url = appState.rtspConfigs[0]['url'] ?? '';
      final isOnline = url.isNotEmpty && _isRtspUrlValid(url);
      if (url.isNotEmpty) {
        return CameraGridItem(
          cameraId: 'cam_0', 
          cameraName: cameraData['name'], 
          source: CameraSource.rtsp, 
          rtspUrl: url, 
          hasMotion: cameraData['hasMotion'],
          isSelected: _selectedCameraIndex == 0,
          isOnline: isOnline,
          onTap: () => setState(() => _selectedCameraIndex = 0),
          onFullscreen: () => _showFullscreenCamera(context, 0, cameraData['name'], null, null, url),
        );
      }
    }
    return CameraGridItem(
      cameraId: 'cam_0', 
      cameraName: cameraData['name'], 
      source: isActive ? CameraSource.rtsp : CameraSource.placeholder,
      rtspUrl: isActive && appState.rtspConfigs.isNotEmpty ? appState.rtspConfigs[0]['url'] : null, 
      hasMotion: isActive ? cameraData['hasMotion'] : false,
      isSelected: isActive ? _selectedCameraIndex == 0 : false,
      isOnline: isActive && appState.rtspConfigs.isNotEmpty && _isRtspUrlValid(appState.rtspConfigs[0]['url'] ?? ''),
      onTap: isActive ? () => setState(() => _selectedCameraIndex = 0) : null,
      onFullscreen: isActive ? () => _showFullscreenCamera(context, 0, cameraData['name'], null, null, appState.rtspConfigs.isNotEmpty ? appState.rtspConfigs[0]['url'] : null) : null,
    );
  }

  Widget _buildCameraGrid(int maxCameras, int crossAxisCount, double aspectRatio, AppState appState) {
    return GridView.builder(
      shrinkWrap: true, 
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: crossAxisCount, 
        childAspectRatio: aspectRatio, 
        crossAxisSpacing: 12, 
        mainAxisSpacing: 12
      ),
      itemCount: maxCameras,
      itemBuilder: (context, index) {
        final cameraData = _mockCameras[index % _mockCameras.length];
        final isActive = appState.videoSource == 'rtsp';
        if (isActive && index < appState.rtspConfigs.length) {
          final url = appState.rtspConfigs[index]['url'] ?? '';
          final isOnline = url.isNotEmpty && _isRtspUrlValid(url);
          if (url.isNotEmpty) {
            return CameraGridItem(
              cameraId: 'cam_$index', 
              cameraName: cameraData['name'], 
              source: CameraSource.rtsp, 
              rtspUrl: url, 
              hasMotion: cameraData['hasMotion'],
              isSelected: _selectedCameraIndex == index,
              isOnline: isOnline,
              onTap: () => setState(() => _selectedCameraIndex = index),
              onFullscreen: () => _showFullscreenCamera(context, index, cameraData['name'], null, null, url),
            );
          }
        }
        return CameraGridItem(
          cameraId: 'cam_$index', 
          cameraName: cameraData['name'], 
          source: isActive ? CameraSource.rtsp : CameraSource.placeholder,
          rtspUrl: isActive && index < appState.rtspConfigs.length ? appState.rtspConfigs[index]['url'] : null,
          isOnline: isActive && index < appState.rtspConfigs.length && _isRtspUrlValid(appState.rtspConfigs[index]['url'] ?? ''),
        );
      },
    );
  }

  Widget _buildCameraList(int maxCameras, AppState appState) {
    return ListView.builder(
      shrinkWrap: true, 
      physics: const NeverScrollableScrollPhysics(),
      itemCount: maxCameras,
      itemBuilder: (context, index) {
        final cameraData = _mockCameras[index % _mockCameras.length];
        final isActive = appState.videoSource == 'rtsp';
        final url = isActive && index < appState.rtspConfigs.length ? appState.rtspConfigs[index]['url'] ?? '' : '';
        final isOnline = url.isNotEmpty && _isRtspUrlValid(url);
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _buildCameraListItem(
            index: index, 
            name: cameraData['name'], 
            hasMotion: isActive ? cameraData['hasMotion'] : false, 
            isActive: isActive,
            isOnline: isOnline,
          ),
        );
      },
    );
  }

  Widget _buildCameraListItem({
    required int index, 
    required String name, 
    required bool hasMotion, 
    required bool isActive,
    required bool isOnline,
  }) {
    return Container(
      height: 100,
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.5), 
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasMotion ? const Color(0xFFf97316).withOpacity(0.5) : Colors.white.withOpacity(0.05)
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 120,
            decoration: BoxDecoration(
              color: Colors.black, 
              borderRadius: const BorderRadius.horizontal(left: Radius.circular(16))
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Icon(
                    isActive ? FluentIcons.video_16_regular : FluentIcons.video_off_16_regular, 
                    color: Colors.white.withOpacity(isActive ? 0.5 : 0.2)
                  ),
                ),
                // LED Status Indicator
                Positioned(
                  top: 8, 
                  left: 8,
                  child: Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: isOnline ? Colors.green : Colors.red,
                      boxShadow: [
                        BoxShadow(
                          color: isOnline ? Colors.green.withOpacity(0.5) : Colors.red.withOpacity(0.5),
                          blurRadius: 4,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                ),
                if (hasMotion && isActive)
                  Positioned(
                    top: 8, 
                    right: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                      decoration: BoxDecoration(
                        color: const Color(0xFFf97316), 
                        borderRadius: BorderRadius.circular(8)
                      ),
                      child: const Text(
                        'MOTION', 
                        style: TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.bold)
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start, 
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(
                  children: [
                    Text(
                      name, 
                      style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)
                    ),
                    const SizedBox(width: 8),
                    // LED Status Text
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: isOnline ? Colors.green.withOpacity(0.2) : Colors.red.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        isOnline ? 'ONLINE' : 'OFFLINE',
                        style: TextStyle(
                          color: isOnline ? Colors.green : Colors.red,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  isActive ? 'Camera ${index + 1}' : 'Offline', 
                  style: TextStyle(
                    color: isActive ? Colors.white.withOpacity(0.5) : Colors.white.withOpacity(0.3), 
                    fontSize: 12
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                if (isActive && isOnline) 
                  IconButton(
                    onPressed: () => _showFullscreenCamera(context, index, name, null, null, null), 
                    icon: const Icon(Icons.fullscreen, color: Color(0xFF60a5fa), size: 20)
                  ),
                if (isActive && isOnline) 
                  IconButton(
                    onPressed: () => setState(() => _selectedCameraIndex = index), 
                    icon: Icon(
                      Icons.info_outline, 
                      color: _selectedCameraIndex == index ? const Color(0xFF3b82f6) : Colors.white.withOpacity(0.5), 
                      size: 20
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showFullscreenCamera(BuildContext context, int index, String name, CameraController? phoneController, VideoPlayerController? videoController, String? rtspUrl) {
    Navigator.push(context, MaterialPageRoute(builder: (context) => FullscreenCamera(
      cameraName: name, 
      phoneController: phoneController, 
      videoController: videoController, 
      rtspUrl: rtspUrl, 
      isPhoneCamera: phoneController != null,
    )));
  }

  // Helper method to check if RTSP URL is valid (you can expand this logic)
  bool _isRtspUrlValid(String url) {
    return url.isNotEmpty && url.startsWith('rtsp://');
  }
}
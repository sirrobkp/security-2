import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:camera/camera.dart';
import '../models/alert.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/threat_alert.dart';
import '../widgets/camera_grid_item.dart';
import '../widgets/camera_view.dart';
import '../widgets/stat_card.dart';
import '../widgets/whatsapp_modal.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

class MonitorTab extends StatefulWidget {
  const MonitorTab({super.key});

  @override
  State<MonitorTab> createState() => _MonitorTabState();
}

class _MonitorTabState extends State<MonitorTab> {
  int _selectedCameraIndex = -1;
  bool _isGridView = true;
  
  // Mock camera data - replace with actual camera manager
  final List<Map<String, dynamic>> _mockCameras = const [
    {'name': 'Front Door', 'hasMotion': false},
    {'name': 'Back Yard', 'hasMotion': true},
    {'name': 'Garage', 'hasMotion': false},
    {'name': 'Living Room', 'hasMotion': false},
    {'name': 'Kitchen', 'hasMotion': false},
    {'name': 'Driveway', 'hasMotion': true},
    {'name': 'Side Gate', 'hasMotion': false},
    {'name': 'Patio', 'hasMotion': false},
  ];

  @override
  Widget build(BuildContext context) {
    return Consumer4<AppState, DetectionProvider, SubscriptionProvider, AuthProvider>(
      builder: (context, appState, detectionProvider, subscriptionProvider, authProvider, child) {
        final int maxCameras = subscriptionProvider.maxAllowedCameras;
        final bool hasCameras = maxCameras > 0 && appState.isConnected;
        
        // Determine grid layout based on camera count
        int crossAxisCount = 1;
        double childAspectRatio = 16 / 9;
        
        // Only use 2x2 grid for multi-camera tiers (4 or 8 cameras)
        if (maxCameras > 1 && appState.videoSource != 'camera') {
          crossAxisCount = 2;
          childAspectRatio = 16 / 10;
        }

        return SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header with Mode and Camera Count
              // Container(
              //   padding: const EdgeInsets.all(16),
              //   decoration: BoxDecoration(
              //     gradient: LinearGradient(
              //       colors: appState.isHomeMode
              //           ? [const Color(0xFF3b82f6), const Color(0xFF2563eb)]
              //           : [const Color(0xFFf97316), const Color(0xFFea580c)],
              //     ),
              //     borderRadius: BorderRadius.circular(20),
              //   ),
              //   child: Row(
              //     children: [
              //       Icon(
              //         appState.isHomeMode ? Icons.home : Icons.directions_walk,
              //         color: Colors.white,
              //         size: 28,
              //       ),
              //       const SizedBox(width: 12),
              //       Expanded(
              //         child: Column(
              //           crossAxisAlignment: CrossAxisAlignment.start,
              //           children: [
              //             Text(
              //               appState.isHomeMode ? 'HOME MODE' : 'STREET MODE',
              //               style: const TextStyle(
              //                 color: Colors.white,
              //                 fontSize: 16,
              //                 fontWeight: FontWeight.bold,
              //               ),
              //             ),
              //             const SizedBox(height: 4),
              //             Text(
              //               appState.isHomeMode
              //                   ? 'Motion-activated detection'
              //                   : 'Full sensor monitoring',
              //               style: TextStyle(
              //                 color: Colors.white.withOpacity(0.9),
              //                 fontSize: 12,
              //               ),
              //             ),
              //           ],
              //         ),
              //       ),
              //       // Camera count badge with subscription info
              //       Container(
              //         padding: const EdgeInsets.symmetric(
              //           horizontal: 12,
              //           vertical: 8,
              //         ),
              //         decoration: BoxDecoration(
              //           color: Colors.white.withOpacity(0.2),
              //           borderRadius: BorderRadius.circular(20),
              //         ),
              //         child: Row(
              //           children: [
              //             const Icon(
              //               Icons.videocam,
              //               color: Colors.white,
              //               size: 16,
              //             ),
              //             const SizedBox(width: 6),
              //             Text(
              //               '$maxCameras',
              //               style: const TextStyle(
              //                 color: Colors.white,
              //                 fontSize: 14,
              //                 fontWeight: FontWeight.bold,
              //               ),
              //             ),
              //           ],
              //         ),
              //       ),
              //     ],
              //   ),
              // ),
              const SizedBox(height: 20),

              // Active Threat Alert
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

              // Camera Grid Section
              if (hasCameras) ...[
                // Grid Header with Controls
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      appState.videoSource == 'camera' ? 'Phone Camera' : 'Live Cameras',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.9),
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Row(
                      children: [
                        // Show source indicator
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: appState.videoSource == 'camera'
                                ? const Color(0xFF3b82f6).withOpacity(0.2)
                                : const Color(0xFFa855f7).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                appState.videoSource == 'camera'
                                    ? FluentIcons.phone_12_regular
                                    : FluentIcons.video_16_filled,
                                color: appState.videoSource == 'camera'
                                    ? const Color(0xFF3b82f6)
                                    : const Color(0xFFa855f7),
                                size: 14,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                appState.videoSource == 'camera' ? 'PHONE' : 'RTSP',
                                style: TextStyle(
                                  color: appState.videoSource == 'camera'
                                      ? const Color(0xFF3b82f6)
                                      : const Color(0xFFa855f7),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        // Grid/List toggle (only for multi-camera tiers)
                        if (maxCameras > 1 && appState.videoSource != 'camera')
                          IconButton(
                            onPressed: () {
                              setState(() {
                                _isGridView = !_isGridView;
                              });
                            },
                            icon: Icon(
                              _isGridView ? FluentIcons.list_16_filled : FluentIcons.grid_16_filled,
                              color: Colors.white.withOpacity(0.7),
                              size: 20,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Camera Grid - Different based on source
                appState.videoSource == 'camera'
                    ? _buildPhoneCameraView(detectionProvider, appState, subscriptionProvider)
                    : (maxCameras == 1
                        ? _buildSingleCamera(appState)
                        : (_isGridView 
                            ? _buildCameraGrid(maxCameras, crossAxisCount, childAspectRatio, appState)
                            : _buildCameraList(maxCameras, appState))),
                
                const SizedBox(height: 20),

                // Stats Row
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        icon: FluentIcons.shield_12_regular,
                        label: 'Status',
                        value: 'Active',
                        colors: const [Color(0xFF22c55e), Color(0xFF16a34a)],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: StatCard(
                        icon: FluentIcons.pulse_32_filled,
                        label: 'Uptime',
                        value: '24h',
                        colors: const [Color(0xFF3b82f6), Color(0xFF2563eb)],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        icon: FluentIcons.warning_16_regular,
                        label: 'Alerts Today',
                        value: appState.alertHistory.where((a) {
                          final today = DateTime.now();
                          return a.timestamp.year == today.year &&
                              a.timestamp.month == today.month &&
                              a.timestamp.day == today.day;
                        }).length.toString(),
                        colors: const [Color(0xFFf97316), Color(0xFFea580c)],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: StatCard(
                        icon: FluentIcons.checkmark_circle_12_filled,
                        label: 'Detection',
                        value: '98.7%',
                        colors: const [Color(0xFFa855f7), Color(0xFF9333ea)],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                
                // Panic Button (Street Mode only)
                if (appState.isStreetMode)
                  Container(
                    width: double.infinity,
                    height: 60,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFef4444), Color(0xFFdc2626)],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFef4444).withOpacity(0.3),
                          blurRadius: 20,
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => detectionProvider.triggerPanicAlert(),
                        borderRadius: BorderRadius.circular(16),
                        child: const Center(
                          child: Text(
                            'PANIC BUTTON',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ] else ...[
                // No cameras connected
                Center(
                  child: Column(
                    children: [
                      const SizedBox(height: 60),
                      Container(
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1f2937).withOpacity(0.5),
                          shape: BoxShape.circle
                        ),
                        child: Icon(
                          FluentIcons.video_off_16_regular,
                          size: 48,
                          color: Colors.white.withOpacity(0.3),
                        ),
                      ),
                      const SizedBox(height: 24),
                      const Text(
                        'No Cameras Connected',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        maxCameras == 0
                            ? 'Subscribe to add cameras'
                            : 'Connect cameras in settings',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.5),
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 24),
                      if (maxCameras == 0)
                        ElevatedButton(
                          onPressed: () {
                            // Navigate to subscription guard (already showing)
                          },
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF3b82f6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 32,
                              vertical: 16,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: const Text('View Subscription Plans'),
                        ),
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

  // FIXED: Phone camera now uses CameraGridItem to match RTSP style exactly
  Widget _buildPhoneCameraView(
    DetectionProvider detectionProvider,
    AppState appState,
    SubscriptionProvider subscriptionProvider,
  ) {
    // If this is the only camera (Basic tier), show it like a single RTSP camera
    if (subscriptionProvider.maxAllowedCameras == 1) {
      return CameraGridItem(
        cameraId: 'phone_camera',
        cameraName: 'Phone Camera',
        source: CameraSource.phone,
        phoneController: detectionProvider.cameraController,
        hasMotion: detectionProvider.isMotionDetected,
        isSelected: false,
        onTap: null,
        onFullscreen: () {
          _showFullscreenCamera(context, -1, 'Phone Camera');
        },
      );
    }
    
    // For multi-camera tiers, show phone camera in grid with offline indicators for others
    return Column(
      children: [
        // Phone camera in grid
        CameraGridItem(
          cameraId: 'phone_camera',
          cameraName: 'Phone Camera',
          source: CameraSource.phone,
          phoneController: detectionProvider.cameraController,
          hasMotion: detectionProvider.isMotionDetected,
          isSelected: false,
          onTap: null,
          onFullscreen: () {
            _showFullscreenCamera(context, -1, 'Phone Camera');
          },
        ),
        const SizedBox(height: 12),
        
        // Info about offline cameras
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF1f2937).withOpacity(0.5),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: Colors.white.withOpacity(0.1),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.info_outline,
                color: Color(0xFF60a5fa),
                size: 16,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Phone camera active. ${subscriptionProvider.maxAllowedCameras - 1} RTSP camera${subscriptionProvider.maxAllowedCameras - 1 > 1 ? 's' : ''} offline. Switch to RTSP mode in Settings to use all cameras.',
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSingleCamera(AppState appState) {
    final cameraData = _mockCameras[0];
    final isActive = appState.videoSource == 'rtsp';
    
    return CameraGridItem(
      cameraId: 'cam_0',
      cameraName: cameraData['name'],
      source: isActive ? CameraSource.rtsp : CameraSource.placeholder,
      hasMotion: isActive ? cameraData['hasMotion'] : false,
      isSelected: isActive ? _selectedCameraIndex == 0 : false,
      onTap: isActive ? () {
        setState(() {
          _selectedCameraIndex = 0;
        });
      } : null,
      onFullscreen: isActive ? () {
        _showFullscreenCamera(context, 0, cameraData['name']);
      } : null,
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
        mainAxisSpacing: 12,
      ),
      itemCount: maxCameras,
      itemBuilder: (context, index) {
        final cameraData = _mockCameras[index % _mockCameras.length];
        final isActive = appState.videoSource == 'rtsp';
        
        return CameraGridItem(
          cameraId: 'cam_$index',
          cameraName: cameraData['name'],
          source: isActive ? CameraSource.rtsp : CameraSource.placeholder,
          hasMotion: isActive ? cameraData['hasMotion'] : false,
          isSelected: isActive ? _selectedCameraIndex == index : false,
          onTap: isActive ? () {
            setState(() {
              _selectedCameraIndex = index;
            });
          } : null,
          onFullscreen: isActive ? () {
            _showFullscreenCamera(context, index, cameraData['name']);
          } : null,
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
        
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _buildCameraListItem(
            index: index,
            name: cameraData['name'],
            hasMotion: isActive ? cameraData['hasMotion'] : false,
            isActive: isActive,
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
  }) {
    return Container(
      height: 100,
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.5),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasMotion
              ? const Color(0xFFf97316).withOpacity(0.5)
              : Colors.white.withOpacity(0.05),
        ),
      ),
      child: Row(
        children: [
          // Camera thumbnail
          Container(
            width: 120,
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: const BorderRadius.horizontal(
                left: Radius.circular(16),
              ),
            ),
            child: Stack(
              fit: StackFit.expand,
              children: [
                Center(
                  child: Icon(
                    isActive ? FluentIcons.video_16_regular : FluentIcons.video_off_16_regular,
                    color: Colors.white.withOpacity(isActive ? 0.5 : 0.2),
                  ),
                ),
                if (hasMotion && isActive)
                  Positioned(
                    top: 8,
                    left: 8,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFf97316),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Text(
                        'MOTION',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 8,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          // Camera info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  isActive ? 'Camera ${index + 1}' : 'Offline',
                  style: TextStyle(
                    color: isActive 
                        ? Colors.white.withOpacity(0.5)
                        : Colors.white.withOpacity(0.3),
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          // Actions
          Padding(
            padding: const EdgeInsets.all(8.0),
            child: Row(
              children: [
                if (isActive)
                  IconButton(
                    onPressed: () {
                      _showFullscreenCamera(context, index, name);
                    },
                    icon: const Icon(
                      Icons.fullscreen,
                      color: Color(0xFF60a5fa),
                      size: 20,
                    ),
                  ),
                if (isActive)
                  IconButton(
                    onPressed: () {
                      setState(() {
                        _selectedCameraIndex = index;
                      });
                    },
                    icon: Icon(
                      Icons.info_outline,
                      color: _selectedCameraIndex == index
                          ? const Color(0xFF3b82f6)
                          : Colors.white.withOpacity(0.5),
                      size: 20,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _showFullscreenCamera(BuildContext context, int index, String name) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => Scaffold(
          backgroundColor: Colors.black,
          body: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: Container(
                    color: Colors.black,
                    child: const Center(
                      child: Text(
                        'Fullscreen Camera View',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  left: 16,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.5),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 16,
                  right: 16,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.5),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
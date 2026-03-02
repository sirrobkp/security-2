import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../models/alert.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../widgets/threat_alert.dart';
import '../widgets/camera_view.dart';
import '../widgets/stat_card.dart';
import '../widgets/whatsapp_modal.dart';

class MonitorTab extends StatelessWidget {
  const MonitorTab({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer2<AppState, DetectionProvider>(
      builder: (context, appState, detectionProvider, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mode Indicator
              // Container(
              //   width: double.infinity,
              //   padding: const EdgeInsets.all(16),
              //   decoration: BoxDecoration(
              //     gradient: LinearGradient(
              //       colors: appState.isHomeMode
              //           ? [const Color(0xFF3b82f6), const Color(0xFF2563eb)]
              //           : [const Color(0xFFf97316), const Color(0xFFea580c)],
              //     ),
              //     borderRadius: BorderRadius.circular(24),
              //   ),
              //   child: Row(
              //     children: [
              //       Icon(
              //         appState.isHomeMode ? Icons.home : Icons.directions_walk,
              //         color: Colors.white,
              //         size: 24,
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
              //                 fontSize: 14,
              //                 fontWeight: FontWeight.bold,
              //               ),
              //             ),
              //             Text(
              //               appState.isHomeMode
              //                   ? 'Motion-activated detection'
              //                   : 'Full sensor monitoring active',
              //               style: TextStyle(
              //                 color: Colors.white.withOpacity(0.9),
              //                 fontSize: 12,
              //               ),
              //             ),
              //           ],
              //         ),
              //       ),
              //       if (appState.isStreetMode && appState.lastDetectedSound.isNotEmpty)
              //         Container(
              //           padding: const EdgeInsets.symmetric(
              //             horizontal: 8,
              //             vertical: 4,
              //           ),
              //           decoration: BoxDecoration(
              //             color: Colors.white.withOpacity(0.2),
              //             borderRadius: BorderRadius.circular(12),
              //           ),
              //           child: Row(
              //             mainAxisSize: MainAxisSize.min,
              //             children: [
              //               Icon(
              //                 Icons.mic,
              //                 color: Colors.white,
              //                 size: 12,
              //               ),
              //               const SizedBox(width: 4),
              //               Text(
              //                 appState.lastDetectedSound,
              //                 style: const TextStyle(
              //                   color: Colors.white,
              //                   fontSize: 10,
              //                   fontWeight: FontWeight.w600,
              //                 ),
              //               ),
              //             ],
              //           ),
              //         ),
              //     ],
              //   ),
              // ),
              // const SizedBox(height: 20),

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

              // Camera View
              CameraView(
                isConnected: appState.isConnected,
                cameraController: detectionProvider.cameraController,
                isMotionDetected: detectionProvider.isMotionDetected,
                motionIntensity: detectionProvider.motionIntensity,
              ),
              const SizedBox(height: 20),

              // Stats Grid
              if (appState.isConnected) ...[
                Row(
                  children: [
                    Expanded(
                      child: StatCard(
                        icon: Icons.shield,
                        label: 'Status',
                        value: 'Active',
                        colors: const [Color(0xFF22c55e), Color(0xFF16a34a)],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: StatCard(
                        icon: Icons.access_time,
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
                        icon: Icons.warning,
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
                        icon: appState.isHomeMode
                            ? Icons.motion_photos_on
                            : Icons.sensors,
                        label: appState.isHomeMode ? 'Motion' : 'Sensors',
                        value: appState.isHomeMode
                            ? (detectionProvider.isMotionDetected ? 'Yes' : 'No')
                            : 'Active',
                        colors: const [Color(0xFFa855f7), Color(0xFF9333ea)],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                // Panic Button (Street Mode only)
                if (appState.isStreetMode)
                  Container(
                    width: double.infinity,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFef4444), Color(0xFFdc2626)],
                      ),
                      borderRadius: BorderRadius.circular(24),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFef4444).withOpacity(0.25),
                          blurRadius: 20,
                          offset: Offset(0, 10),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          detectionProvider.triggerPanicAlert();
                        },
                        borderRadius: BorderRadius.circular(24),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          alignment: Alignment.center,
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.warning, color: Colors.white),
                              SizedBox(width: 8),
                              Text(
                                'PANIC BUTTON',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                
                const SizedBox(height: 12),

                // Simulate Button
                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                    ),
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: Color(0xFF3b82f6).withOpacity(0.25),
                        blurRadius: 20,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () {
                        final types = ['intrusion', 'fire', 'weapon'];
                        final randomType = types[DateTime.now().millisecond % 3];
                        
                        appState.setCurrentThreat(
                          Alert(
                            id: DateTime.now().millisecondsSinceEpoch.toString(),
                            type: randomType,
                            confidence: 85 + (DateTime.now().millisecond % 15),
                            timestamp: DateTime.now(),
                          ),
                        );
                      },
                      borderRadius: BorderRadius.circular(24),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        alignment: Alignment.center,
                        child: const Text(
                          'Simulate Threat Detection',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ] 
            ],
          ),
        );
      },
    );
  }
}
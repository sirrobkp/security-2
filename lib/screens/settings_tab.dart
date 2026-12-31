import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
// import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/subscription_provider.dart';
import '../widgets/phone_number_manager.dart';
import '../widgets/tv_focusable.dart';
import '../widgets/onvif_discovery_sheet.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class SettingsTab extends StatefulWidget {
  const SettingsTab({super.key});

  @override
  State<SettingsTab> createState() => _SettingsTabState();
}

class _SettingsTabState extends State<SettingsTab> {
  String _videoSource = 'camera';
  final List<TextEditingController> _rtspControllers = [];
  final List<TextEditingController> _cameraNameControllers = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _initRtspControllers();
      _loadSavedRtspConfigs();
    });
  }

  void _initRtspControllers() {
    final subProvider = Provider.of<SubscriptionProvider>(context, listen: false);
    final maxCameras = subProvider.maxAllowedCameras;
    
    _rtspControllers.clear();
    _cameraNameControllers.clear();
    
    for (int i = 0; i < maxCameras; i++) {
      _rtspControllers.add(TextEditingController());
      _cameraNameControllers.add(TextEditingController(text: 'Camera ${i + 1}'));
    }
  }

  Future<void> _loadSavedRtspConfigs() async {
    final appState = Provider.of<AppState>(context, listen: false);
    final firestoreConfigs = appState.rtspConfigs;
    
    if (firestoreConfigs.isNotEmpty) {
      for (int i = 0; i < firestoreConfigs.length && i < _rtspControllers.length; i++) {
        _rtspControllers[i].text = firestoreConfigs[i]['url'] ?? '';
        _cameraNameControllers[i].text = firestoreConfigs[i]['name'] ?? 'Camera ${i + 1}';
      }
      setState(() {});
      return;
    }
    
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('rtsp_configs');
    if (saved != null) {
      final configs = List<Map<String, String>>.from(jsonDecode(saved));
      for (int i = 0; i < configs.length && i < _rtspControllers.length; i++) {
        _rtspControllers[i].text = configs[i]['url'] ?? '';
        _cameraNameControllers[i].text = configs[i]['name'] ?? 'Camera ${i + 1}';
      }
      setState(() {});
    }
  }

  Future<void> _saveRtspConfigs() async {
    final configs = <Map<String, String>>[];
    for (int i = 0; i < _rtspControllers.length; i++) {
      configs.add({
        'name': _cameraNameControllers[i].text,
        'url': _rtspControllers[i].text,
      });
    }
    
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('rtsp_configs', jsonEncode(configs));
    
    final appState = Provider.of<AppState>(context, listen: false);
    appState.saveRtspConfigs(configs);
    
    print('✅ RTSP configs saved: $configs');
  }

  // ── ONVIF camera slot ────────────────────────────────────────────────

  /// Opens the discovery sheet and stores the picked camera in slot [index].
  Future<void> _discoverForSlot(int index) async {
    // Hosts already used by other slots, so they show as "Added".
    final used = <String>{};
    for (int i = 0; i < _rtspControllers.length; i++) {
      if (i == index) continue;
      final host = _hostOf(_rtspControllers[i].text);
      if (host.isNotEmpty) used.add(host);
    }

    final result = await showOnvifDiscoverySheet(context, alreadyUsedHosts: used);
    if (result == null || !mounted) return;

    setState(() {
      _rtspControllers[index].text = result.rtspUrl;
      // Only replace the name if the user hasn't customised it.
      final currentName = _cameraNameControllers[index].text.trim();
      final isDefault = RegExp(r'^Camera \d+$').hasMatch(currentName) || currentName.isEmpty;
      if (isDefault && result.suggestedName != null) {
        _cameraNameControllers[index].text = result.suggestedName!;
      }
    });
    await _saveRtspConfigs();
  }

  void _clearSlot(int index) {
    setState(() => _rtspControllers[index].clear());
    _saveRtspConfigs();
  }

  String _hostOf(String url) {
    try {
      return Uri.parse(url).host;
    } catch (_) {
      return '';
    }
  }

  /// Shows "ip:port/path" without the embedded password.
  String _displayAddress(String url) {
    try {
      final u = Uri.parse(url);
      return '${u.host}${u.hasPort ? ':${u.port}' : ''}${u.path}';
    } catch (_) {
      return url.replaceAll(RegExp(r'//[^@/]*@'), '//');
    }
  }

  Widget _buildCameraSlot(int index) {
    final url = _rtspControllers[index].text.trim();
    const blue = Color(0xFF3b82f6);

    if (url.isEmpty) {
      return TvFocusable(
        onActivate: () => _discoverForSlot(index),
        borderRadius: 14,
        builder: (context, focused) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: blue.withOpacity(0.1),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: blue.withOpacity(0.4)),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(LucideIcons.radar, color: Color(0xFF60a5fa), size: 18),
              SizedBox(width: 8),
              Text('Find camera on network',
                  style: TextStyle(
                      color: Color(0xFF60a5fa), fontSize: 14, fontWeight: FontWeight.w600)),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF22c55e).withOpacity(0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF22c55e).withOpacity(0.3)),
      ),
      child: Row(
        children: [
          const Icon(LucideIcons.circleCheck, color: Color(0xFF22c55e), size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Camera linked',
                    style: TextStyle(
                        color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600)),
                const SizedBox(height: 2),
                Text(_displayAddress(url),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11.5)),
              ],
            ),
          ),
          TvFocusable(
            onActivate: () => _discoverForSlot(index),
            borderRadius: 10,
            builder: (context, focused) => Padding(
              padding: const EdgeInsets.all(8),
              child: Icon(LucideIcons.refreshCw, color: Colors.white.withOpacity(0.7), size: 18),
            ),
          ),
          TvFocusable(
            onActivate: () => _clearSlot(index),
            borderRadius: 10,
            builder: (context, focused) => const Padding(
              padding: EdgeInsets.all(8),
              child: Icon(LucideIcons.trash2, color: Color(0xFFf87171), size: 18),
            ),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    for (var controller in _rtspControllers) {
      controller.dispose();
    }
    for (var controller in _cameraNameControllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer3<AppState, DetectionProvider, SubscriptionProvider>(
      builder: (context, appState, detectionProvider, subscriptionProvider, child) {
        // TV / large screens: bigger text for 10-foot viewing and a centred,
        // readable column instead of controls stretched across the screen.
        return tvTextScaled(
          context,
          SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            tvHorizontalPadding(context),
            20,
            tvHorizontalPadding(context),
            20 + MediaQuery.of(context).padding.bottom,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Settings',
                style: TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                'Configure your security system',
                style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 14),
              ),
              const SizedBox(height: 24),

              // Hidden while Street Mode is switched off (see AppState.streetModeAvailable).
              if (AppState.streetModeAvailable) ...[
              // Security Mode Selection
              _buildSection(
                icon: Icons.security,
                iconColor: const Color(0xFF3b82f6),
                title: 'Security Mode',
                child: Column(
                  children: [
                    _buildModeCard(
                      title: 'Home Mode',
                      description: 'Motion-activated detection for persons, fire, and weapons.',
                      isSelected: appState.isHomeMode,
                      onTap: () => appState.setHomeMode(true),
                      colors: const [Color(0xFF3b82f6), Color(0xFF2563eb)],
                    ),
                    const SizedBox(height: 12),
                    _buildModeCard(
                      title: 'Street Mode',
                      description: 'Sensor monitoring with fall/panic detection and SOS alert via the volume buttons.',
                      isSelected: appState.isStreetMode,
                      onTap: () => appState.setStreetMode(true),
                      colors: const [Color(0xFFf97316), Color(0xFFea580c)],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              ],

              // Home Mode Settings
              if (appState.isHomeMode) ...[
                _buildSection(
                  icon: LucideIcons.shieldAlert,
                  iconColor: const Color(0xFF22c55e),
                  title: 'Home Mode Settings',
                  child: Column(
                    children: [
                      // _buildSliderSetting(
                      //   title: 'Motion Sensitivity',
                      //   description: 'Higher values require more movement to trigger',
                      //   value: appState.securitySettings.motionThreshold,
                      //   min: 10, max: 50,
                      //   onChanged: (value) {
                      //     appState.setMotionThreshold(value);
                      //     detectionProvider.setMotionThreshold(value);
                      //   },
                      // ),
                      const SizedBox(height: 8),
                      _buildToggle('Motion Detection', 'Detect person movement',
                        appState.detectionSettings['motion'] ?? true,
                        () => detectionProvider.toggleDetectionSetting('motion')),
                      const SizedBox(height: 8),
                      _buildToggle('Fire Detection', 'Detect fire in camera view',
                        appState.detectionSettings['fire'] ?? true,
                        () => detectionProvider.toggleDetectionSetting('fire')),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Street Mode Settings - WITH TOGGLES ADDED BACK
              if (AppState.streetModeAvailable && appState.isStreetMode) ...[
                _buildSection(
                  icon: LucideIcons.radar,
                  iconColor: const Color(0xFFf97316),
                  title: 'Street Mode Settings',
                  child: Column(
                    children: [
                      _buildSliderSetting(
                        title: 'Panic Threshold',
                        description: 'Acceleration needed to trigger panic (m/s²)',
                        value: appState.securitySettings.panicThreshold,
                        min: 5, max: 30,
                        onChanged: (value) {
                          appState.setPanicThreshold(value);
                          detectionProvider.setPanicThreshold(value);
                        },
                      ),
                      const SizedBox(height: 16),
                      // // SOS Alert Toggle - ADDED BACK
                      // _buildToggle('SOS Alert', 'Press volume button 3 times to send emergency SOS',
                      //   appState.sosEnabled,
                      //   () => detectionProvider.setSosEnabled(!appState.sosEnabled)),
                      // const SizedBox(height: 16),
                      // SOS Info Card (extra info)
                      _buildInfoCard(
                        icon: Icons.sos,
                        iconColor: const Color(0xFFef4444),
                        title: 'SOS Alert Info',
                        description: 'Press the volume button 3 times quickly to trigger an emergency SOS alert. This will send your location and an audio recording to your emergency contacts.',
                        steps: [
                          'Press Volume Down 3 times within 1.5 seconds',
                          'App will vibrate to confirm SOS triggered',
                          'Location and 30-second audio will be sent to emergency contacts',
                          'Press Volume Down 2 times quickly to mute or unmute the alarm',
                          ],
                          ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // Alert Settings
              _buildSection(
                icon: LucideIcons.bell,
                iconColor: const Color(0xFFef4444),
                title: 'Alert Settings',
                child: Column(
                  children: [
                    _buildToggle('Sound Alarm', 'Play loud alarm when camera detects a threat',
                      appState.securitySettings.soundAlarmEnabled,
                      () => appState.setSoundAlarm(!appState.securitySettings.soundAlarmEnabled)),
                    const SizedBox(height: 8),
                    _buildToggle('Twilio WhatsApp', 'Send camera detection alerts via WhatsApp',
                      appState.securitySettings.twilioEnabled,
                      () => appState.setTwilioEnabled(!appState.securitySettings.twilioEnabled)),
                    Container(
                      margin: const EdgeInsets.only(top: 12),
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3b82f6).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0xFF3b82f6).withOpacity(0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.info_outline, color: Color(0xFF60a5fa), size: 16),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'WhatsApp alerts are pre-configured. Toggle on/off to enable/disable sending for camera detections. SOS and Theft alerts are always sent.',
                              style: TextStyle(color: Colors.white.withOpacity(0.7), fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Video Source Selection
              _buildSection(
                icon: FluentIcons.video_16_filled,
                iconColor: const Color(0xFF3b82f6),
                title: 'Video Source',
                child: Column(
                  children: [
                    _buildSourceCard(
                      title: 'Phone Camera',
                      description: 'Use device camera for real-time monitoring',
                      icon: FluentIcons.phone_12_regular,
                      isSelected: _videoSource == 'camera',
                      onTap: () {
                        setState(() => _videoSource = 'camera');
                        appState.setVideoSource('camera');
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildSourceCard(
                      title: 'RTSP Camera',
                      description: 'Connect to IP camera via RTSP stream',
                      icon: FluentIcons.video_16_regular,
                      isSelected: _videoSource == 'rtsp',
                      onTap: () {
                        setState(() => _videoSource = 'rtsp');
                        appState.setVideoSource('rtsp');
                      },
                    ),
                    
                    // RTSP Settings
                    if (_videoSource == 'rtsp') ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(color: Colors.white.withOpacity(0.05), borderRadius: BorderRadius.circular(16)),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(FluentIcons.video_16_filled, color: const Color(0xFF60a5fa), size: 20),
                                const SizedBox(width: 8),
                                Text('Add ${subscriptionProvider.maxAllowedCameras} IP Camera${subscriptionProvider.maxAllowedCameras == 1 ? '' : 's'}',
                                  style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
                              ],
                            ),
                            const SizedBox(height: 16),
                            ...List.generate(subscriptionProvider.maxAllowedCameras, (index) {
                              return Container(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.02),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: Colors.white.withOpacity(0.1)),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 24, height: 24,
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(colors: [Color(0xFF3b82f6), Color(0xFF2563eb)]),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(child: Text('${index + 1}', style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold))),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TvFocusRing(
                                            borderRadius: 10,
                                            child: TextField(
                                              controller: _cameraNameControllers[index],
                                              style: const TextStyle(color: Colors.white, fontSize: 14),
                                              decoration: InputDecoration(
                                                labelText: 'Camera Name',
                                                labelStyle: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12),
                                                border: InputBorder.none,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    _buildCameraSlot(index),
                                  ],
                                ),
                              );
                            }),
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(color: const Color(0xFF3b82f6).withOpacity(0.1), borderRadius: BorderRadius.circular(12)),
                              child: Row(
                                children: [
                                  const Icon(Icons.info_outline, color: Color(0xFF60a5fa), size: 16),
                                  const SizedBox(width: 8),
                                  Expanded(child: Text('Cameras are found automatically. Your phone must be on the same WiFi as the cameras.',
                                    style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 11))),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    
                    const SizedBox(height: 16),
                    
                    // Connect/Disconnect Button
                    SizedBox(
                      width: double.infinity,
                      child: TvFocusRing(
                        borderRadius: 16,
                        child: appState.isConnected
                          ? ElevatedButton(
          onPressed: () async {
            // Stop all video feeds and motion streams
            await detectionProvider.stopCamera();
            await detectionProvider.stopRtspStream();
            detectionProvider.stopDetection();

            // Cancel any active arming delay
            detectionProvider.homeModeService.cancelGracePeriod();

            appState.setConnected(false);
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: const Color(0xFFef4444).withOpacity(0.2),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: const Text(
            'Disconnect',
            style: TextStyle(
              color: Color(0xFFf87171),
              fontWeight: FontWeight.w600,
            ),
          ),
        )
      : Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: _videoSource == 'upload'
                  ? [const Color(0xFFf97316), const Color(0xFFea580c)]
                  : [const Color(0xFF3b82f6), const Color(0xFF2563eb)],
            ),
            borderRadius: BorderRadius.circular(16),
          ),
          child: ElevatedButton(
            onPressed: () async {
              if (_videoSource == 'rtsp') {
                bool allFilled = true;
                for (var controller in _rtspControllers) {
                  if (controller.text.trim().isEmpty) {
                    allFilled = false;
                    break;
                  }
                }
                if (!allFilled) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Please add a camera to every slot first'),
                      backgroundColor: Color(0xFFef4444),
                    ),
                  );
                  return;
                }

                // 1. Save RTSP configurations
                List<String> urls = _rtspControllers
                    .map((c) => c.text.trim())
                    .toList();
                appState.setRtspUrls(urls);
                await _saveRtspConfigs();

                // 2. Stop phone camera & initialize RTSP background stream
                await detectionProvider.stopCamera();
                await detectionProvider.startRtspStream();
              } else if (_videoSource == 'camera') {
                // Stop RTSP stream & start phone camera
                await detectionProvider.stopRtspStream();
                await detectionProvider.startCamera();

                if (appState.isHomeMode) {
                  // Start detection pipeline
                  detectionProvider.startDetection();

                  // Trigger the 60-second grace period so user can leave without tripping alarms
                  detectionProvider.homeModeService
                      .startArmingGracePeriod(durationSeconds: 60);

                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('System arming... You have 60 seconds to exit.'),
                      backgroundColor: Color(0xFF3b82f6),
                      duration: Duration(seconds: 4),
                    ),
                  );
                }
              } else if (_videoSource == 'upload') {
                // Clean active streams for test upload
                await detectionProvider.stopCamera();
                await detectionProvider.stopRtspStream();
              }

              appState.setConnected(true);
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  _videoSource == 'upload'
                      ? Icons.play_arrow
                      : LucideIcons.link,
                  size: 20,
                  color: Colors.white,
                ),
                const SizedBox(width: 8),
                Text(
                  _videoSource == 'upload'
                      ? 'Start Video Test'
                      : _videoSource == 'rtsp'
                          ? 'Connect RTSP Cameras'
                          : 'Start Camera',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
              ],
            ),
          ),
        ),
        ),
        ),
        ],
        ),
        ),
        const SizedBox(height: 20),

        // Phone Number Manager
              PhoneNumberManager(
                phoneNumbers: appState.phoneNumbers,
                onAdd: (phone) => appState.addPhoneNumber(phone),
                onRemove: (id) => appState.removePhoneNumber(id),
                onSetPrimary: (id) => appState.setPrimaryNumber(id),
              ),
              const SizedBox(height: 20),

              // Detection Settings
              // _buildSection(
              //   icon: Icons.shield_outlined,
              //   iconColor: const Color(0xFFa855f7),
              //   title: 'Detection Settings',
              //   child: Column(
              //     children: [
              //       _buildToggle('Motion Detection', 'Detect person movement',
              //         appState.detectionSettings['motion'] ?? true,
              //         () => detectionProvider.toggleDetectionSetting('motion')),
              //       const SizedBox(height: 16),
              //       _buildToggle('Fire Detection', 'Detect fire in camera view',
              //         appState.detectionSettings['fire'] ?? true,
              //         () => detectionProvider.toggleDetectionSetting('fire')),
              //     ],
              //   ),
              // ),
                      ],
                    ),
                    ),
                  );
                },
              );
            }

            // Helper Widgets
  Widget _buildModeCard({required String title, required String description, required bool isSelected, required VoidCallback onTap, required List<Color> colors}) {
    return TvFocusable(
      onActivate: onTap,
      borderRadius: 18,
      builder: (context, focused) => Container(
      padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: isSelected ? LinearGradient(colors: colors) : null,
          color: isSelected ? null : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSelected ? colors[0] : Colors.white.withOpacity(0.1), width: isSelected ? 2 : 1),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: isSelected ? Colors.white : Colors.white.withOpacity(0.9), fontSize: 16, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Text(description, style: TextStyle(color: isSelected ? Colors.white.withOpacity(0.9) : Colors.white.withOpacity(0.5), fontSize: 12)),
                ],
              ),
            ),
            // if (isSelected) Container(padding: const EdgeInsets.all(4), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: Icon(Icons.check, color: colors[0], size: 16)),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceCard({required String title, required String description, required IconData icon, required bool isSelected, required VoidCallback onTap}) {
    return TvFocusable(
      onActivate: onTap,
      borderRadius: 18,
      builder: (context, focused) => Container(
      padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: isSelected ? const LinearGradient(colors: [Color(0xFF3b82f6), Color(0xFF2563eb)]) : null,
          color: isSelected ? null : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: isSelected ? const Color(0xFF3b82f6) : Colors.white.withOpacity(0.1), width: isSelected ? 2 : 1),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected ? Colors.white.withOpacity(0.2) : const Color(0xFF3b82f6).withOpacity(0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: isSelected ? Colors.white : const Color(0xFF3b82f6), size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: TextStyle(color: isSelected ? Colors.white : Colors.white.withOpacity(0.9), fontSize: 16, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(description, style: TextStyle(color: isSelected ? Colors.white.withOpacity(0.9) : Colors.white.withOpacity(0.5), fontSize: 12)),
                ],
              ),
            ),
            // if (isSelected) Container(padding: const EdgeInsets.all(4), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const Icon(Icons.check, color: Color(0xFF3b82f6), size: 16)),
          ],
        ),
      ),
    );
  }

  Widget _buildSliderSetting({required String title, required String description, required double value, required double min, required double max, required Function(double) onChanged}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(color: const Color(0xFF3b82f6).withOpacity(0.2), borderRadius: BorderRadius.circular(8)),
              child: Text('${value.round()}', style: const TextStyle(color: Color(0xFF60a5fa), fontSize: 12, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(description, style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12)),
        const SizedBox(height: 8),
        // Left/Right on a remote adjusts the slider when it has focus.
        TvFocusRing(
          borderRadius: 12,
          child: SliderTheme(
            data: SliderTheme.of(context).copyWith(
              trackHeight: isLargeScreen(context) ? 8 : 4,
              thumbShape: RoundSliderThumbShape(
                enabledThumbRadius: isLargeScreen(context) ? 14 : 10,
              ),
              overlayShape: RoundSliderOverlayShape(
                overlayRadius: isLargeScreen(context) ? 30 : 24,
              ),
            ),
            child: Slider(value: value, min: min, max: max, divisions: (max - min).round(), onChanged: onChanged, activeColor: const Color(0xFF3b82f6), inactiveColor: Colors.white.withOpacity(0.1)),
          ),
        ),
      ],
    );
  }

  Widget _buildSection({required IconData icon, required Color iconColor, required String title, required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withOpacity(0.05)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(padding: const EdgeInsets.all(10), decoration: BoxDecoration(color: iconColor.withOpacity(0.2), borderRadius: BorderRadius.circular(16)), child: Icon(icon, color: iconColor, size: 20)),
              const SizedBox(width: 12),
              Text(title, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _buildToggle(String title, String description, bool value, VoidCallback onToggle) {
    // The WHOLE row is the focus target (bigger to hit, and reachable with a
    // TV remote). The Switch is display-only so each row is a single focus stop.
    return TvFocusable(
      onActivate: onToggle,
      borderRadius: 12,
      builder: (context, focused) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w500)),
                  const SizedBox(height: 2),
                  Text(description, style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12)),
                ],
              ),
            ),
            ExcludeFocus(
              child: IgnorePointer(
                child: Switch(value: value, onChanged: (_) {}, activeColor: const Color(0xFF3b82f6)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // Info Card Widget for instructions
  Widget _buildInfoCard({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String description,
    required List<String> steps,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: iconColor.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: iconColor, size: 20),
              ),
              const SizedBox(width: 12),
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            description,
            style: TextStyle(
              color: Colors.white.withOpacity(0.7),
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.black.withOpacity(0.3),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'How to use:',
                  style: TextStyle(
                    color: Color(0xFF60a5fa),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                ...steps.map((step) => Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '• ',
                        style: TextStyle(color: iconColor, fontSize: 12),
                      ),
                      Expanded(
                        child: Text(
                          step,
                          style: TextStyle(
                            color: Colors.white.withOpacity(0.8),
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
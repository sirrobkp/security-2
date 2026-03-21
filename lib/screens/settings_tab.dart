import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:file_picker/file_picker.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/subscription_provider.dart';
import '../widgets/phone_number_manager.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';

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
    // First try to load from AppState (which gets from Firestore)
    final appState = Provider.of<AppState>(context, listen: false);
    final firestoreConfigs = appState.rtspConfigs;
    
    if (firestoreConfigs.isNotEmpty) {
      print('📦 Loading RTSP configs from Firestore: $firestoreConfigs');
      for (int i = 0; i < firestoreConfigs.length && i < _rtspControllers.length; i++) {
        _rtspControllers[i].text = firestoreConfigs[i]['url'] ?? '';
        _cameraNameControllers[i].text = firestoreConfigs[i]['name'] ?? 'Camera ${i + 1}';
      }
      setState(() {});
      return;
    }
    
    // Fallback to SharedPreferences if no Firestore data
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('rtsp_configs');
    if (saved != null) {
      final configs = List<Map<String, String>>.from(jsonDecode(saved));
      print('📦 Loading RTSP configs from SharedPreferences: $configs');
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
    
    // Save to SharedPreferences (local backup)
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('rtsp_configs', jsonEncode(configs));
    
    // Save to Firestore via AppState
    final appState = Provider.of<AppState>(context, listen: false);
    appState.saveRtspConfigs(configs);
    
    print('✅ RTSP configs saved: $configs');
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
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Settings',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Configure your security system',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),

              // ========== SECURITY MODE SELECTION ==========
              _buildSection(
                icon: Icons.security,
                iconColor: const Color(0xFF3b82f6),
                title: 'Security Mode',
                child: Column(
                  children: [
                    _buildModeCard(
                      title: '🏠 Home Mode',
                      description: 'Motion-activated YOLO detection for persons, fire, and weapons. Saves battery by only running detection when motion is detected.',
                      isSelected: appState.isHomeMode,
                      onTap: () {
                        appState.setHomeMode(true);
                      },
                      colors: const [Color(0xFF3b82f6), Color(0xFF2563eb)],
                    ),
                    const SizedBox(height: 12),
                    _buildModeCard(
                      title: '🚶 Street Mode',
                      description: 'Full sensor monitoring: accelerometer for panic, light for pocket detection, and DSP audio analysis for screams/gunshots.',
                      isSelected: appState.isStreetMode,
                      onTap: () {
                        appState.setStreetMode(true);
                      },
                      colors: const [Color(0xFFf97316), Color(0xFFea580c)],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ========== HOME MODE SETTINGS (Conditional) ==========
              if (appState.isHomeMode) ...[
                _buildSection(
                  icon: Icons.motion_photos_on,
                  iconColor: const Color(0xFF22c55e),
                  title: 'Home Mode Settings',
                  child: Column(
                    children: [
                      _buildSliderSetting(
                        title: 'Motion Sensitivity',
                        description: 'Higher values require more movement to trigger',
                        value: appState.securitySettings.motionThreshold,
                        min: 10,
                        max: 50,
                        onChanged: (value) {
                          appState.setMotionThreshold(value);
                          detectionProvider.setMotionThreshold(value);
                        },
                      ),
                      const SizedBox(height: 16),
                      _buildToggle(
                        'Intrusion Detection',
                        'Detect unauthorized persons',
                        appState.detectionSettings['intrusion'] ?? false,
                        () => appState.toggleDetectionSetting('intrusion'),
                      ),
                      const SizedBox(height: 16),
                      _buildToggle(
                        'Fire Detection',
                        'Detect smoke and flames',
                        appState.detectionSettings['fire'] ?? false,
                        () => appState.toggleDetectionSetting('fire'),
                      ),
                      const SizedBox(height: 16),
                      _buildToggle(
                        'Weapon Detection',
                        'Detect dangerous objects',
                        appState.detectionSettings['weapon'] ?? false,
                        () => appState.toggleDetectionSetting('weapon'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // ========== STREET MODE SETTINGS (Conditional) ==========
              if (appState.isStreetMode) ...[
                _buildSection(
                  icon: Icons.sensors,
                  iconColor: const Color(0xFFf97316),
                  title: 'Street Mode Settings',
                  child: Column(
                    children: [
                      _buildSliderSetting(
                        title: 'Panic Threshold',
                        description: 'Acceleration needed to trigger panic (m/s²)',
                        value: appState.securitySettings.panicThreshold,
                        min: 5,
                        max: 30,
                        onChanged: (value) {
                          appState.setPanicThreshold(value);
                          detectionProvider.setPanicThreshold(value);
                        },
                      ),
                      const SizedBox(height: 16),
                      _buildToggle(
                        'Audio Analysis',
                        'Detect screams, gunshots, and aggressive voices',
                        appState.securitySettings.audioAnalysisEnabled,
                        () => appState.setAudioAnalysis(!appState.securitySettings.audioAnalysisEnabled),
                      ),
                      const SizedBox(height: 16),
                      _buildToggle(
                        'Pocket Detection',
                        'Auto-adjust sensitivity when phone is in pocket',
                        appState.securitySettings.pocketDetectionEnabled,
                        () => appState.setPocketDetection(!appState.securitySettings.pocketDetectionEnabled),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
              ],

              // ========== ALERT SETTINGS ==========
              _buildSection(
                icon: Icons.notifications,
                iconColor: const Color(0xFFef4444),
                title: 'Alert Settings',
                child: Column(
                  children: [
                    _buildToggle(
                      'Sound Alarm',
                      'Play loud alarm when threat detected',
                      appState.securitySettings.soundAlarmEnabled,
                      () => appState.setSoundAlarm(!appState.securitySettings.soundAlarmEnabled),
                    ),
                    const SizedBox(height: 16),
                    _buildToggle(
                      'Twilio WhatsApp',
                      'Send alerts via Twilio WhatsApp API',
                      appState.securitySettings.twilioEnabled,
                      () => appState.setTwilioSettings(
                        enabled: !appState.securitySettings.twilioEnabled,
                        accountSid: appState.securitySettings.twilioAccountSid,
                        authToken: appState.securitySettings.twilioAuthToken,
                        fromNumber: appState.securitySettings.twilioFromNumber,
                      ),
                    ),
                    
                    // Twilio Settings (if enabled)
                    if (appState.securitySettings.twilioEnabled) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          children: [
                            TextField(
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'Twilio Account SID',
                                labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
                                hintText: 'ACxxxxxxxxxxxx',
                                hintStyle: TextStyle(color: Colors.white.withOpacity(0.3)),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.05),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: 'Auth Token',
                                labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
                                hintText: 'xxxxxxxxxxxx',
                                hintStyle: TextStyle(color: Colors.white.withOpacity(0.3)),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.05),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              style: const TextStyle(color: Colors.white, fontSize: 13),
                              decoration: InputDecoration(
                                labelText: 'From WhatsApp Number',
                                labelStyle: TextStyle(color: Colors.white.withOpacity(0.7)),
                                hintText: 'whatsapp:+14155238886',
                                hintStyle: TextStyle(color: Colors.white.withOpacity(0.3)),
                                filled: true,
                                fillColor: Colors.white.withOpacity(0.05),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ========== VIDEO SOURCE SELECTION ==========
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
                    const SizedBox(height: 12),
                    _buildSourceCard(
                      title: 'Upload Video',
                      description: 'Test detection with recorded video file',
                      icon: Icons.upload_file,
                      isSelected: _videoSource == 'upload',
                      onTap: () {
                        setState(() => _videoSource = 'upload');
                        appState.setVideoSource('upload');
                      },
                    ),
                    
                    // RTSP Settings - DYNAMIC BASED ON SUBSCRIPTION
                    if (_videoSource == 'rtsp') ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(
                                  FluentIcons.video_16_filled,
                                  color: const Color(0xFF60a5fa),
                                  size: 20,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Configure ${subscriptionProvider.maxAllowedCameras} RTSP Cameras',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            
                            // Dynamic camera inputs based on subscription
                            ...List.generate(subscriptionProvider.maxAllowedCameras, (index) {
                              return Container(
                                margin: const EdgeInsets.only(bottom: 16),
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.02),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withOpacity(0.1),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            gradient: const LinearGradient(
                                              colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                          child: Center(
                                            child: Text(
                                              '${index + 1}',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontSize: 12,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: TextField(
                                            controller: _cameraNameControllers[index],
                                            style: const TextStyle(color: Colors.white, fontSize: 14),
                                            decoration: InputDecoration(
                                              labelText: 'Camera Name',
                                              labelStyle: TextStyle(
                                                color: Colors.white.withOpacity(0.5),
                                                fontSize: 12,
                                              ),
                                              border: InputBorder.none,
                                              contentPadding: EdgeInsets.zero,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    TextField(
                                      controller: _rtspControllers[index],
                                      style: const TextStyle(color: Colors.white, fontSize: 13),
                                      decoration: InputDecoration(
                                        hintText: 'rtsp://username:password@ip:port/stream',
                                        hintStyle: TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 12),
                                        filled: true,
                                        fillColor: Colors.white.withOpacity(0.05),
                                        border: OutlineInputBorder(
                                          borderRadius: BorderRadius.circular(12),
                                          borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                                        ),
                                        prefixIcon: Icon(
                                          Icons.link,
                                          color: const Color(0xFF60a5fa),
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }),
                            
                            // Info box
                            Container(
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: const Color(0xFF3b82f6).withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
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
                                      'Example: rtsp://admin:password@192.168.1.100:554/stream1',
                                      style: TextStyle(
                                        color: Colors.white.withOpacity(0.6),
                                        fontSize: 11,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    
                    // Video Upload Settings
                    if (_videoSource == 'upload') ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.05),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: const Color(0xFF3b82f6).withOpacity(0.3),
                          ),
                        ),
                        child: Column(
                          children: [
                            const Icon(
                              Icons.cloud_upload,
                              color: Color(0xFF60a5fa),
                              size: 48,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'Upload Video File',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Supported formats: MP4, AVI, MOV',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.5),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              width: double.infinity,
                              decoration: BoxDecoration(
                                gradient: const LinearGradient(
                                  colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                                ),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: ElevatedButton(
                                onPressed: () async {
                                  final result = await FilePicker.platform?.pickFiles(
                                    type: FileType.video,
                                    allowMultiple: false,
                                  );
                                  
                                  if (result != null && result.files.isNotEmpty) {
                                    appState.setUploadedVideoPath(result.files.single.path!);
                                    if (mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        SnackBar(
                                          content: Text('Video loaded: ${result.files.single.name}'),
                                          backgroundColor: const Color(0xFF22c55e),
                                        ),
                                      );
                                    }
                                  }
                                },
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                ),
                                child: const Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    Icon(Icons.folder_open, size: 20),
                                    SizedBox(width: 8),
                                    Text(
                                      'Choose Video File',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            if (appState.uploadedVideoPath != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF22c55e).withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      color: Color(0xFF4ade80),
                                      size: 16,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        'Video ready for testing',
                                        style: const TextStyle(
                                          color: Color(0xFF4ade80),
                                          fontSize: 12,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    
                    const SizedBox(height: 16),
                    
                    // Connect/Disconnect Button
                    SizedBox(
                      width: double.infinity,
                      child: appState.isConnected
                          ? ElevatedButton(
                              onPressed: () => appState.setConnected(false),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFef4444).withOpacity(0.2),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                  side: BorderSide(
                                    color: const Color(0xFFef4444).withOpacity(0.3),
                                  ),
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
                                    // Check if all RTSP fields are filled
                                    bool allFilled = true;
                                    for (var controller in _rtspControllers) {
                                      if (controller.text.isEmpty) {
                                        allFilled = false;
                                        break;
                                      }
                                    }
                                    
                                    if (!allFilled) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Please enter all RTSP URLs'),
                                          backgroundColor: Color(0xFFef4444),
                                        ),
                                      );
                                      return;
                                    }
                                    
                                    // Save RTSP configs to Firestore and local
                                    await _saveRtspConfigs();
                                    
                                    print('✅ RTSP configs saved');
                                  }
                                  
                                  if (_videoSource == 'upload' && appState.uploadedVideoPath == null) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Please upload a video file'),
                                        backgroundColor: Color(0xFFef4444),
                                      ),
                                    );
                                    return;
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
                                      _videoSource == 'upload' ? Icons.play_arrow : FluentIcons.link_16_filled,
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
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // ========== PHONE NUMBER MANAGER ==========
              PhoneNumberManager(
                phoneNumbers: appState.phoneNumbers,
                onAdd: (phone) => appState.addPhoneNumber(phone),
                onRemove: (id) => appState.removePhoneNumber(id),
                onSetPrimary: (id) => appState.setPrimaryNumber(id),
              ),
              const SizedBox(height: 20),

              // ========== DETECTION SETTINGS ==========
              _buildSection(
                icon: Icons.shield_outlined,
                iconColor: const Color(0xFFa855f7),
                title: 'Detection Settings',
                child: Column(
                  children: [
                    _buildToggle(
                      'Motion Detection',
                      'Detect unauthorized persons',
                      appState.detectionSettings['intrusion'] ?? false,
                      () => appState.toggleDetectionSetting('intrusion'),
                    ),
                    const SizedBox(height: 16),
                    _buildToggle(
                      'Fire Detection',
                      'Detect smoke and flames',
                      appState.detectionSettings['fire'] ?? false,
                      () => appState.toggleDetectionSetting('fire'),
                    ),
                    const SizedBox(height: 16),
                    _buildToggle(
                      'Weapon Detection',
                      'Detect dangerous objects',
                      appState.detectionSettings['weapon'] ?? false,
                      () => appState.toggleDetectionSetting('weapon'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ========== HELPER WIDGETS ==========

  Widget _buildModeCard({
    required String title,
    required String description,
    required bool isSelected,
    required VoidCallback onTap,
    required List<Color> colors,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(colors: colors)
              : null,
          color: isSelected ? null : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? colors[0]
                : Colors.white.withOpacity(0.1),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white.withOpacity(0.9),
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white.withOpacity(0.9)
                          : Colors.white.withOpacity(0.5),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check,
                  color: colors[0],
                  size: 16,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSourceCard({
    required String title,
    required String description,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: isSelected
              ? const LinearGradient(
                  colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                )
              : null,
          color: isSelected ? null : Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected
                ? const Color(0xFF3b82f6)
                : Colors.white.withOpacity(0.1),
            width: isSelected ? 2 : 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.white.withOpacity(0.2)
                    : const Color(0xFF3b82f6).withOpacity(0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                icon,
                color: isSelected ? Colors.white : const Color(0xFF3b82f6),
                size: 24,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: isSelected ? Colors.white : Colors.white.withOpacity(0.9),
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: TextStyle(
                      color: isSelected
                          ? Colors.white.withOpacity(0.9)
                          : Colors.white.withOpacity(0.5),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            if (isSelected)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.check,
                  color: Color(0xFF3b82f6),
                  size: 16,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildSliderSetting({
    required String title,
    required String description,
    required double value,
    required double min,
    required double max,
    required Function(double) onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 4,
              ),
              decoration: BoxDecoration(
                color: const Color(0xFF3b82f6).withOpacity(0.2),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                '${value.round()}',
                style: const TextStyle(
                  color: Color(0xFF60a5fa),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 2),
        Text(
          description,
          style: TextStyle(
            color: Colors.white.withOpacity(0.4),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 8),
        Slider(
          value: value,
          min: min,
          max: max,
          divisions: (max - min).round(),
          onChanged: onChanged,
          activeColor: const Color(0xFF3b82f6),
          inactiveColor: Colors.white.withOpacity(0.1),
        ),
      ],
    );
  }

  Widget _buildSection({
    required IconData icon,
    required Color iconColor,
    required String title,
    required Widget child,
  }) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withOpacity(0.05),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(16),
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
          const SizedBox(height: 16),
          child,
        ],
      ),
    );
  }

  Widget _buildToggle(
    String title,
    String description,
    bool value,
    VoidCallback onToggle,
  ) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                description,
                style: TextStyle(
                  color: Colors.white.withOpacity(0.4),
                  fontSize: 12,
                ),
              ),
            ],
          ),
        ),
        Switch(
          value: value,
          onChanged: (_) => onToggle(),
          activeColor: const Color(0xFF3b82f6),
        ),
      ],
    );
  }
}
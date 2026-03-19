import 'package:flutter/material.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import '../models/security_settings.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AppState extends ChangeNotifier {
  String _activeTab = 'monitor';
  bool _isConnected = false;
  String _rtspUrl = '';
  Alert? _currentThreat;
  final List<Alert> _alertHistory = [];
  List<PhoneNumber> _phoneNumbers = [];
  final Map<String, bool> _detectionSettings = {
    'intrusion': true,
    'fire': true,
    'weapon': true,
  };
  
  // New properties
  SecuritySettings _securitySettings = SecuritySettings();
  bool _isHomeMode = true;
  bool _isStreetMode = false;
  bool _isAudioAnalyzing = false;
  String _lastDetectedSound = '';

  // Add these properties
  bool _isInPocket = false;

  

  // Getter
  bool get isInPocket => _isInPocket;

  // Setter
  void setInPocket(bool inPocket) {
    _isInPocket = inPocket;
    notifyListeners();
  }

  String _videoSource = 'camera';
  String? _uploadedVideoPath;

  // Getters
  String get videoSource => _videoSource;
  String? get uploadedVideoPath => _uploadedVideoPath;

  // Setters
  void setVideoSource(String source) {
    _videoSource = source;
    notifyListeners();
  }

  void setUploadedVideoPath(String path) {
    _uploadedVideoPath = path;
    notifyListeners();
  }

  // Getters
  String get activeTab => _activeTab;
  bool get isConnected => _isConnected;
  String get rtspUrl => _rtspUrl;
  Alert? get currentThreat => _currentThreat;
  List<Alert> get alertHistory => _alertHistory;
  List<PhoneNumber> get phoneNumbers => _phoneNumbers;
  Map<String, bool> get detectionSettings => _detectionSettings;
  SecuritySettings get securitySettings => _securitySettings;
  bool get isHomeMode => _isHomeMode;
  bool get isStreetMode => _isStreetMode;
  bool get isAudioAnalyzing => _isAudioAnalyzing;
  String get lastDetectedSound => _lastDetectedSound;

  AppState() {
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    
    // Load security settings
    final settingsJson = prefs.getString('security_settings');
    if (settingsJson != null) {
      // Parse JSON and set _securitySettings
    }
    
    // Load phone numbers
    final numbersJson = prefs.getString('phone_numbers');
    if (numbersJson != null) {
      // Parse JSON and set _phoneNumbers
    }
    
    notifyListeners();
  }

  // Setters
  void setActiveTab(String tab) {
    _activeTab = tab;
    notifyListeners();
  }

  void setConnected(bool connected) {
    _isConnected = connected;
    notifyListeners();
  }

  void setRtspUrl(String url) {
    _rtspUrl = url;
    notifyListeners();
  }

  void setCurrentThreat(Alert? threat) {
    _currentThreat = threat;
    if (threat != null) {
      _alertHistory.insert(0, threat);
      // Save to shared preferences
      _saveAlertHistory();
    }
    notifyListeners();
  }

  void dismissCurrentThreat() {
    _currentThreat = null;
    notifyListeners();
  }

  void addPhoneNumber(PhoneNumber phone) {
    _phoneNumbers.add(phone);
    _savePhoneNumbers();
    notifyListeners();
  }

  void removePhoneNumber(String id) {
    _phoneNumbers.removeWhere((p) => p.id == id);
    _savePhoneNumbers();
    notifyListeners();
  }

  void setPrimaryNumber(String id) {
    _phoneNumbers = _phoneNumbers.map((p) {
      return PhoneNumber(
        id: p.id,
        name: p.name,
        number: p.number,
        isPrimary: p.id == id,
      );
    }).toList();
    _savePhoneNumbers();
    notifyListeners();
  }

  void toggleDetectionSetting(String key) {
    _detectionSettings[key] = !(_detectionSettings[key] ?? false);
    notifyListeners();
  }

  void clearAlertHistory() {
    _alertHistory.clear();
    _saveAlertHistory();
    notifyListeners();
  }

  // New methods
  void setHomeMode(bool enabled) {
    _isHomeMode = enabled;
    _isStreetMode = !enabled;
    _securitySettings.homeModeEnabled = enabled;
    _securitySettings.streetModeEnabled = !enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setStreetMode(bool enabled) {
    _isStreetMode = enabled;
    _isHomeMode = !enabled;
    _securitySettings.streetModeEnabled = enabled;
    _securitySettings.homeModeEnabled = !enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setMotionThreshold(double threshold) {
    _securitySettings.motionThreshold = threshold;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setPanicThreshold(double threshold) {
    _securitySettings.panicThreshold = threshold;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setAudioAnalysis(bool enabled) {
    _securitySettings.audioAnalysisEnabled = enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setPocketDetection(bool enabled) {
    _securitySettings.pocketDetectionEnabled = enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setSoundAlarm(bool enabled) {
    _securitySettings.soundAlarmEnabled = enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setTwilioSettings({
    required bool enabled,
    required String accountSid,
    required String authToken,
    required String fromNumber,
  }) {
    _securitySettings.twilioEnabled = enabled;
    _securitySettings.twilioAccountSid = accountSid;
    _securitySettings.twilioAuthToken = authToken;
    _securitySettings.twilioFromNumber = fromNumber;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setLastDetectedSound(String sound) {
    _lastDetectedSound = sound;
    notifyListeners();
  }

  // Save methods
  Future<void> _savePhoneNumbers() async {
    final prefs = await SharedPreferences.getInstance();
    // Convert to JSON and save
  }

  Future<void> _saveAlertHistory() async {
    final prefs = await SharedPreferences.getInstance();
    // Convert to JSON and save
  }

  Future<void> _saveSecuritySettings() async {
    final prefs = await SharedPreferences.getInstance();
    // Convert to JSON and save
  }
}
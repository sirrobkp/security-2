import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import '../models/security_settings.dart';
import '../services/alert_storage_service.dart';

class AppState extends ChangeNotifier {
  /// Street Mode is switched OFF app-wide: it is hidden in Settings AND the app is
  /// pinned to Home mode. Pinning matters: camera detection only runs in Home mode,
  /// so someone who had previously saved Street Mode (with the option now hidden)
  /// would otherwise be stuck with detection silently off and no way back.
  static const bool streetModeAvailable = false;

  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx',
  );
  
  String _activeTab = 'monitor';
  bool _isConnected = false;
  String _rtspUrl = '';
  String _videoSource = 'camera';
  String? _uploadedVideoPath;
  Alert? _currentThreat;
  int _unreadAlertCount = 0;
  final List<Alert> _alertHistory = [];
  // Permanent on-device alert storage (shared singleton with AlertService).
  final AlertStorageService _alertStorage = AlertStorageService();
  List<PhoneNumber> _phoneNumbers = [];
  final Map<String, bool> _detectionSettings = {
    'motion': true,
    'fire': true,
  };
  
  SecuritySettings _securitySettings = SecuritySettings();
  bool _isHomeMode = true;
  bool _isStreetMode = false;
  bool _isAudioAnalyzing = false;
  String _lastDetectedSound = '';
  bool _sosEnabled = true;
  
  // RTSP Configs
  List<Map<String, String>> _rtspConfigs = [];

  // Getters
  String get activeTab => _activeTab;
  bool get isConnected => _isConnected;
  String get rtspUrl => _rtspUrl;
  int get unreadAlertCount => _unreadAlertCount;
  String get videoSource => _videoSource;
  String? get uploadedVideoPath => _uploadedVideoPath;
  Alert? get currentThreat => _currentThreat;
  List<Alert> get alertHistory => _alertHistory;
  List<PhoneNumber> get phoneNumbers => _phoneNumbers;
  Map<String, bool> get detectionSettings => _detectionSettings;
  SecuritySettings get securitySettings => _securitySettings;
  bool get isHomeMode => _isHomeMode;
  bool get isStreetMode => _isStreetMode;
  bool get isAudioAnalyzing => _isAudioAnalyzing;
  String get lastDetectedSound => _lastDetectedSound;
  List<Map<String, String>> get rtspConfigs => _rtspConfigs;
  bool get sosEnabled => _sosEnabled;

  AppState() {
    // Pocket detection is off app-wide (see StreetModeService.pocketDetectionSupported).
    // Settings are not restored from storage, so this default always applies.
    _securitySettings.pocketDetectionEnabled = false;
    if (!streetModeAvailable) {
      _securitySettings.homeModeEnabled = true;
      _securitySettings.streetModeEnabled = false;
    }
    _loadSettings();
    _loadFromFirestore();
    loadAlertHistory();
  }

  /// Restores saved alerts into memory on startup. This was the missing step:
  /// alerts were being written to storage but never read back.
  Future<void> loadAlertHistory() async {
    try {
      await _migrateLegacyAlertHistory();

      final saved = await _alertStorage.load();
      // An alert can arrive while this load is still running; keep it and
      // don't add a second copy.
      final liveIds = _alertHistory.map((a) => a.id).toSet();
      _alertHistory.addAll(saved.where((a) => !liveIds.contains(a.id)));
      _alertHistory.sort((a, b) => b.timestamp.compareTo(a.timestamp));
      // Restored alerts are old news: _unreadAlertCount is deliberately
      // left alone so the badge doesn't jump after every restart.
      notifyListeners();
      print('✅ Loaded ${_alertHistory.length} saved alerts from local storage');
    } catch (e) {
      print('❌ Error loading alert history: $e');
    }
  }

  /// One-time import of alerts that the OLD code saved to SharedPreferences
  /// under 'alert_history' but never loaded back. Without this, the alerts
  /// that already exist on a user's phone would be orphaned.
  Future<void> _migrateLegacyAlertHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('alert_history');
    if (raw == null) return;

    dynamic decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (e) {
      // Unreadable: leave the key untouched rather than destroy the data.
      print('⚠️ Legacy alert history is unreadable, leaving it in place: $e');
      return;
    }
    if (decoded is! List) return;

    final legacy = <Alert>[];
    int failed = 0;
    for (final entry in decoded) {
      try {
        legacy.add(Alert.fromJson(Map<String, dynamic>.from(entry as Map)));
      } catch (_) {
        failed++;
      }
    }

    if (legacy.isNotEmpty) {
      await _alertStorage.addAll(legacy);
    }

    // Only delete the old copy once everything in it was imported. If
    // addAll threw, we never get here and the import retries next launch.
    if (failed == 0) {
      await prefs.remove('alert_history');
      print('📦 Migrated ${legacy.length} legacy alerts to permanent storage');
    } else {
      print('⚠️ $failed legacy alert entries could not be read; keeping the old copy');
    }
  }

  Future<void> _loadFromFirestore() async {
    try {
      final userId = FirebaseAuth.instance.currentUser?.uid;
      if (userId == null) return;
      
      final doc = await _firestore.collection('users').doc(userId).get();
      if (doc.exists) {
        final data = doc.data();
        if (data != null) {
          // Load phone numbers
          final contacts = data['emergencyContacts'] as List? ?? [];
          _phoneNumbers = contacts.map((c) => PhoneNumber.fromJson(c as Map<String, dynamic>)).toList();
          
          // Load RTSP configs with proper type conversion
          final rtsp = data['rtspConfigs'] as List? ?? [];
          _rtspConfigs = rtsp.map((item) {
            final map = item as Map<String, dynamic>;
            return {
              'name': map['name']?.toString() ?? '',
              'url': map['url']?.toString() ?? '',
            };
          }).toList();
          
          // Load other settings
          _videoSource = data['videoSource']?.toString() ?? 'camera';
          _uploadedVideoPath = data['uploadedVideoPath']?.toString();
          _isHomeMode = streetModeAvailable ? (data['isHomeMode'] ?? true) : true;
          _isStreetMode = !_isHomeMode;
          _sosEnabled = data['sosEnabled'] ?? true;
          
          notifyListeners();
          print('✅ Data loaded from Firestore: ${_rtspConfigs.length} RTSP configs, SOS: $_sosEnabled');
        }
      }
    } catch (e) {
      print('❌ Error loading from Firestore: $e');
    }
  }

  void markAlertsAsRead() {
    if (_unreadAlertCount > 0) {
      _unreadAlertCount = 0;
      notifyListeners();
      print('🔔 Alerts marked as read, badge cleared');
    }
  }

  Future<void> _saveToFirestore() async {
    try {
      final userId = FirebaseAuth.instance.currentUser?.uid;
      if (userId == null) return;
      
      final rtspConfigsForFirestore = _rtspConfigs.map((config) => {
        'name': config['name'],
        'url': config['url'],
      } as Map<String, dynamic>).toList();
      
      await _firestore.collection('users').doc(userId).set({
        'emergencyContacts': _phoneNumbers.map((p) => p.toJson()).toList(),
        'rtspConfigs': rtspConfigsForFirestore,
        'videoSource': _videoSource,
        'uploadedVideoPath': _uploadedVideoPath,
        'isHomeMode': _isHomeMode,
        'sosEnabled': _sosEnabled,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      
      print('✅ Data saved to Firestore, SOS: $_sosEnabled');
    } catch (e) {
      print('❌ Error saving to Firestore: $e');
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    _rtspUrl = prefs.getString('rtsp_url') ?? '';
    _videoSource = prefs.getString('video_source') ?? 'camera';
    _uploadedVideoPath = prefs.getString('uploaded_video_path');
    _isHomeMode = streetModeAvailable ? (prefs.getBool('is_home_mode') ?? true) : true;
    _isStreetMode = !_isHomeMode;
    _sosEnabled = prefs.getBool('sos_enabled') ?? true;
    notifyListeners();
  }

  void saveRtspConfigs(List<Map<String, String>> configs) {
    _rtspConfigs = configs;
    if (configs.isNotEmpty) {
      _rtspUrl = configs.first['url'] ?? '';
    }
    _saveToFirestore();
    notifyListeners();
  }

  /// Sets RTSP URLs from a list of URL strings, formatting them into structured configs
  void setRtspUrls(List<String> urls) {
    _rtspConfigs = urls.asMap().entries.map((entry) {
      final idx = entry.key;
      final url = entry.value;
      return {
        'name': 'RTSP Cam ${idx + 1}',
        'url': url,
      };
    }).toList();

    if (urls.isNotEmpty) {
      _rtspUrl = urls.first;
      setRtspUrl(urls.first);
    }

    _saveToFirestore();
    notifyListeners();
  }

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
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setString('rtsp_url', url));
    notifyListeners();
  }

  void setVideoSource(String source) {
    _videoSource = source;
    _saveToFirestore();
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setString('video_source', source));
    notifyListeners();
  }

  void setUploadedVideoPath(String path) {
    _uploadedVideoPath = path;
    _saveToFirestore();
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setString('uploaded_video_path', path));
    notifyListeners();
  }

  void setCurrentThreat(Alert? threat) {
    _currentThreat = threat;
    if (threat != null) {
      _alertHistory.insert(0, threat);
      _unreadAlertCount++;
      // AlertService also saves every alert it creates; saving the same id
      // twice is a no-op. This write covers any path that reaches here
      // without going through AlertService.
      _persistAlert(threat);
    }
    notifyListeners();
  }

  void dismissCurrentThreat() {
    _currentThreat = null;
    notifyListeners();
  }

  Future<void> addPhoneNumber(PhoneNumber phone) async {
    _phoneNumbers.add(phone);
    await _saveToFirestore();
    await _savePhoneNumbers();
    notifyListeners();
  }

  Future<void> removePhoneNumber(String id) async {
    _phoneNumbers.removeWhere((p) => p.id == id);
    await _saveToFirestore();
    await _savePhoneNumbers();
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
    _saveToFirestore();
    _savePhoneNumbers();
    notifyListeners();
  }

  void toggleDetectionSetting(String key) {
    _detectionSettings[key] = !(_detectionSettings[key] ?? false);
    notifyListeners();
  }

  /// Permanently deletes ALL alerts and their snapshot images from this
  /// device. (Was `void`; returning a Future is source-compatible with any
  /// existing callers.)
  Future<void> clearAlertHistory() async {
    _alertHistory.clear();
    _currentThreat = null;
    notifyListeners();
    await _alertStorage.clear();
  }

  /// Permanently deletes one alert and its snapshot image from this device.
  Future<void> deleteAlert(String id) async {
    _alertHistory.removeWhere((a) => a.id == id);
    if (_currentThreat?.id == id) _currentThreat = null;
    notifyListeners();
    await _alertStorage.delete(id);
  }

  void setHomeMode(bool enabled) {
    if (!streetModeAvailable) enabled = true; // Street Mode is off: always Home
    _isHomeMode = enabled;
    _isStreetMode = !enabled;
    _securitySettings.homeModeEnabled = enabled;
    _securitySettings.streetModeEnabled = !enabled;
    _saveSecuritySettings();
    _saveToFirestore();
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setBool('is_home_mode', enabled));
    notifyListeners();
  }

  void setStreetMode(bool enabled) {
    if (!streetModeAvailable) enabled = false; // Street Mode is off: stay in Home
    _isStreetMode = enabled;
    _isHomeMode = !enabled;
    _securitySettings.streetModeEnabled = enabled;
    _securitySettings.homeModeEnabled = !enabled;
    _saveSecuritySettings();
    _saveToFirestore();
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setBool('is_home_mode', !enabled));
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
    // Pocket detection is switched off app-wide; ignore requests to enable it.
    _securitySettings.pocketDetectionEnabled = false;
    _saveSecuritySettings();
    notifyListeners();
    print('📱 Pocket detection stays OFF (requested: $enabled)');
  }

  void setSoundAlarm(bool enabled) {
    _securitySettings.soundAlarmEnabled = enabled;
    _saveSecuritySettings();
    notifyListeners();
  }

  void setSosEnabled(bool enabled) {
    _sosEnabled = enabled;
    _securitySettings.sosEnabled = enabled;
    _saveToFirestore();
    _saveSecuritySettings();
    final prefs = SharedPreferences.getInstance();
    prefs.then((pref) => pref.setBool('sos_enabled', enabled));
    notifyListeners();
    print('🆘 SOS enabled set to: $enabled');
  }

  void setTwilioEnabled(bool enabled) {
    _securitySettings.twilioEnabled = enabled;
    _saveSecuritySettings();
    notifyListeners();
    print('📱 Twilio WhatsApp ${enabled ? "ENABLED" : "DISABLED"} for camera detections');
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

  Future<void> _savePhoneNumbers() async {
    final prefs = await SharedPreferences.getInstance();
    final jsonList = _phoneNumbers.map((p) => p.toJson()).toList();
    await prefs.setString('phone_numbers', jsonEncode(jsonList));
  }

  /// Never throws: a storage problem must not break alert handling.
  Future<void> _persistAlert(Alert alert) async {
    try {
      await _alertStorage.add(alert);
    } catch (e) {
      print('❌ Error saving alert to local storage: $e');
    }
  }

  Future<void> _saveSecuritySettings() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('security_settings', jsonEncode(_securitySettings.toJson()));
  }
}
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/location_service.dart';
import '../services/home_mode_service.dart';
import '../services/street_mode_service.dart';
import '../services/alert_service.dart';
import '../services/audio_recorder_service.dart';
import '../models/alert.dart';
import '../providers/app_state.dart';

class DetectionProvider extends ChangeNotifier {
  CameraController? _cameraController;
  bool _isCameraInitialized = false;
  bool _isCameraStarted = false;
  bool _isRtspStarted = false;
  bool _isDetecting = false;
  bool _isMotionDetected = false;
  double _motionIntensity = 0.0;

  // TEMPORAL DEBOUNCE FILTER
  int _consecutiveMotionFrames = 0;
  static const int _requiredMotionFrames = 3; // ~300ms sustained motion required

  // SOS related variables
  Timer? _sosTimer;
  bool _sosEnabled = true;
  bool _isSosTriggered = false;
  bool _volumeListenerInitialized = false;
  bool _sosServicesInitialized = false;

  // Frame processing throttling (~10 FPS to keep CPU cool)
  DateTime _lastFrameTime = DateTime.now();

  // Services
  final HomeModeService _homeModeService = HomeModeService();
  final StreetModeService _streetModeService = StreetModeService();
  final AlertService _alertService = AlertService();

  // AppState reference
  AppState? _appState;

  // Getters
  CameraController? get cameraController => _cameraController;
  bool get isCameraInitialized => _isCameraInitialized;
  bool get isCameraStarted => _isCameraStarted;
  bool get isRtspStarted => _isRtspStarted;
  bool get isDetecting => _isDetecting;
  bool get isMotionDetected => _isMotionDetected;
  double get motionIntensity => _motionIntensity;
  bool get isSosTriggered => _isSosTriggered;
  bool get sosEnabled => _sosEnabled;

  // Grace Period & HomeModeService Exponents
  HomeModeService get homeModeService => _homeModeService;
  bool get isGracePeriodActive => _homeModeService.isGracePeriodActive;
  int get gracePeriodSecondsRemaining => _homeModeService.gracePeriodSecondsRemaining;

  Future<void> initializeServices() async {
    print('🚀 [Lifecycle] Initializing structural device permissions...');
    try {
      var cameraStatus = await Permission.camera.status;
      if (!cameraStatus.isGranted) {
        cameraStatus = await Permission.camera.request();
      }

      if (!cameraStatus.isGranted) {
        print('❌ [Lifecycle] Camera hardware access denied by OS permissions.');
        _isCameraInitialized = false;
        notifyListeners();
        return;
      }

      if (!_isCameraInitialized) {
        await initCamera();
      }

      if (_isCameraInitialized) {
        await _homeModeService.initialize();
        await _streetModeService.initialize();
        _setupCallbacks();
        print('✅ [Lifecycle] Background execution threads synchronized cleanly.');
      }
    } catch (e) {
      print('❌ [Lifecycle] Exception raised during synchronized initialization sequence: $e');
    }
  }

  Future<void> initCamera() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw Exception('No cameras available');

      CameraDescription? backCamera;
      for (var cam in cameras) {
        if (cam.lensDirection == CameraLensDirection.back) {
          backCamera = cam;
          break;
        }
      }

      final selectedCamera = backCamera ?? cameras.first;
      _cameraController = CameraController(
        selectedCamera,
        ResolutionPreset.medium,
        enableAudio: false,
      );

      await _cameraController!.initialize();

      _isCameraInitialized = true;
      _isCameraStarted = false;
      notifyListeners();

    } catch (e) {
      print('❌ Camera initialization error: $e');
      _isCameraInitialized = false;
      notifyListeners();
    }
  }

  Future<void> _initSOSServices() async {
    if (_sosServicesInitialized) return;

    print('🆘 Initializing SOS services...');
    try {
      await LocationService.requestLocationPermission();
      await AudioRecorderService.initialize();
      _sosServicesInitialized = true;
      print('✅ SOS services initialized');
    } catch (e) {
      print('❌ Failed to initialize SOS services: $e');
    }
  }

  void initVolumeListener() {
    if (_volumeListenerInitialized) return;

    print('🎯 INITIALIZING VOLUME LISTENER');
    _volumeListenerInitialized = true;
    _streetModeService.initVolumeListener();
    _initSOSServices();
  }

  void startSosListener() {
    initVolumeListener();
  }

  void stopSosListener() {
    print('🛑 Stopping SOS listener');
  }

  Future<void> initializeModels() async {
    try {
      await _homeModeService.initialize();
      print('✅ Home Mode Service initialized - Smart motion detection only');
    } catch (e) {
      print('❌ Failed to initialize models: $e');
    }
  }

  void startArmingGracePeriod({int durationSeconds = 60}) {
    _homeModeService.startArmingGracePeriod(durationSeconds: durationSeconds);
    notifyListeners();
  }

  void cancelGracePeriod() {
    _homeModeService.cancelGracePeriod();
    notifyListeners();
  }

  Future<void> startCamera() async {
    if (!_isCameraInitialized || _cameraController == null) {
      print('⚠️ Cannot start camera - not initialized');
      return;
    }

    if (_isCameraStarted) return;

    try {
      await _homeModeService.initialize();

      await _cameraController!.startImageStream((image) {
        if (_isDetecting) {
          _processFrameForDetection(image);
        }
      });
      _isCameraStarted = true;
      notifyListeners();
    } catch (e) {
      print('❌ Failed to start camera stream: $e');
    }
  }

  Future<void> stopCamera() async {
    if (!_isCameraStarted) return;

    try {
      await _cameraController?.stopImageStream();
      _isCameraStarted = false;
      _isDetecting = false;
      _consecutiveMotionFrames = 0;

      cancelGracePeriod();
      await _homeModeService.terminateIsolate();
      _homeModeService.reset();

      notifyListeners();
    } catch (e) {
      print('❌ Failed to stop camera stream: $e');
    }
  }

  Future<void> startRtspStream() async {
    try {
      await _homeModeService.initialize();
      _isRtspStarted = true;
      _isDetecting = true;
      notifyListeners();
    } catch (e) {
      print('❌ Failed to start RTSP detection pipeline: $e');
    }
  }

  Future<void> stopRtspStream() async {
    _isRtspStarted = false;
    _isDetecting = false;
    _consecutiveMotionFrames = 0;
    cancelGracePeriod();
    await _homeModeService.terminateIsolate();
    _homeModeService.reset();
    notifyListeners();
  }

  void processRtspFrame(Uint8List frameBytes, int width, int height) {
    if (!_isDetecting) return;
    if (!(_appState?.isHomeMode ?? true)) return;

    final now = DateTime.now();
    if (now.difference(_lastFrameTime).inMilliseconds < 100) return;
    _lastFrameTime = now;

    _homeModeService.detectMotionFromBytes(frameBytes, width, height);
  }

  void setPocketDetection(bool enabled) {
    if (_appState == null) return;

    _appState!.securitySettings.pocketDetectionEnabled = enabled;
    _appState!.setPocketDetection(enabled);

    _streetModeService.setPocketDetectionEnabled(enabled);
    notifyListeners();
  }

  void startDetection() {
    if (!_isCameraStarted && !_isRtspStarted) return;
    if (_isDetecting) return;
    _isDetecting = true;
    _consecutiveMotionFrames = 0;
    notifyListeners();
  }

  void stopDetection() {
    _isDetecting = false;
    _consecutiveMotionFrames = 0;
    cancelGracePeriod();
    _homeModeService.reset();
    notifyListeners();
  }

  void setSosEnabled(bool enabled) {
    _sosEnabled = enabled;
    _appState?.setSosEnabled(enabled);
    notifyListeners();
  }

  Future<void> triggerSos() async {
    if (!_sosEnabled || _isSosTriggered) return;

    _isSosTriggered = true;

    Position? location = await LocationService.getCurrentLocation();
    String address = '';
    if (location != null) {
      address = await LocationService.getAddressFromLatLng(location);
    }

    _triggerSOSAlert(location: location, address: address);
    await _startPostSOSRecording();

    _sosTimer = Timer(const Duration(seconds: 30), () {
      _isSosTriggered = false;
    });

    notifyListeners();
  }

  Future<void> _startPostSOSRecording() async {
    await Future.delayed(const Duration(seconds: 2));
    final recordingPath = await AudioRecorderService.startRecording();
    if (recordingPath != null) {
      await Future.delayed(const Duration(seconds: 30));
      await _stopAndSendAudioRecording();
    }
  }

  Future<void> _stopAndSendAudioRecording() async {
    try {
      final audioPath = await AudioRecorderService.stopRecording();
      if (audioPath != null && _appState != null) {
        final audioFile = File(audioPath);
        await _alertService.triggerAlert(
          type: 'sos_audio',
          confidence: 100,
          phoneNumbers: _appState!.phoneNumbers,
          snapshot: null,
          audioFile: audioFile,
          playSound: false,
        );
      }
    } catch (e) {
      print('❌ Error stopping audio recording: $e');
    }
  }

  void _setupCallbacks() {
    _homeModeService.onMotionDetected = (hasMotion) {
      _isMotionDetected = hasMotion;
      _motionIntensity = hasMotion ? 0.8 : 0.0;

      // Reset temporal counter immediately if frame has no motion or is a shake frame
      if (!hasMotion) {
        _consecutiveMotionFrames = 0;
      }
      notifyListeners();
    };

    _homeModeService.onObjectsDetected = (detections) {
      _handleThreatDetections(detections);
    };

    _homeModeService.onGracePeriodTick = (secondsRemaining) {
      notifyListeners();
    };

    _homeModeService.onArmed = () {
      notifyListeners();
    };

    _streetModeService.onTheftDetected = () {
      final theftAlert = Alert(
        id: DateTime.now().millisecondsSinceEpoch.toString(),
        type: 'theft',
        confidence: 100,
        timestamp: DateTime.now(),
      );
      _appState?.setCurrentThreat(theftAlert);
      _alertService.forcePlayAlarm();
    };

    _streetModeService.onSOSTriggered = () {
      triggerSos();
    };

    _streetModeService.onSoundDetected = (soundType, File? audioFile) {
      _appState?.setLastDetectedSound(soundType);
      _triggerSoundAlert(soundType, audioFile);
    };

    _streetModeService.onPanicDetected = () {
      _triggerPanicAlert();
    };

    _streetModeService.onPocketStateChanged = (inPocket) {
      if (!inPocket && _appState?.currentThreat != null) {
        _alertService.playAlarm();
      }
    };

    _streetModeService.onAlarmMutedChanged = (muted) {
      if (muted) {
        _alertService.stopAlarm();
      }
      notifyListeners();
    };

    _alertService.onAlertCreated = (alert) {
      _appState?.setCurrentThreat(alert);
    };
  }

  void setAppState(AppState appState) {
    _appState = appState;
    _sosEnabled = appState.sosEnabled;

    final isPocketEnabled = appState.securitySettings.pocketDetectionEnabled;
    _streetModeService.setPocketDetectionEnabled(isPocketEnabled);

    updateDetectionSettings();
  }

  void updateDetectionSettings() {
    if (_appState == null) return;

    _homeModeService.setMotionDetectionEnabled(
      _appState!.detectionSettings['motion'] ?? true
    );
    _homeModeService.setFireDetectionEnabled(
      _appState!.detectionSettings['fire'] ?? true
    );
  }

  void toggleDetectionSetting(String key) {
    _appState?.toggleDetectionSetting(key);
    updateDetectionSettings();
  }

  void _processFrameForDetection(CameraImage cameraImage) {
    if (!_isDetecting) return;
    if (!(_appState?.isHomeMode ?? true)) return;

    final now = DateTime.now();
    // Throttle frame processing to max 10 FPS (100ms interval) for thermal management
    if (now.difference(_lastFrameTime).inMilliseconds < 100) return;
    _lastFrameTime = now;

    _homeModeService.detectMotion(cameraImage);
  }

  void _triggerSOSAlert({Position? location, String? address}) {
    _triggerAlert(
      type: 'sos',
      confidence: 100,
      location: location,
      address: address,
    );
  }

  /// Evaluates detected motion with Temporal Debouncing
  void _handleThreatDetections(List<Map<String, dynamic>> detections) {
    if (!(_appState?.detectionSettings['motion'] ?? true)) return;

    bool personDetectedThisFrame = false;
    double highestConfidence = 0.0;

    for (final detection in detections) {
      final label = detection['label'].toString().toLowerCase();
      final confidence = (detection['confidence'] as double) * 100;

      if (label.contains('person')) {
        personDetectedThisFrame = true;
        highestConfidence = confidence;
      } else if (label.contains('fire') || label.contains('smoke')) {
        if (_appState?.detectionSettings['fire'] ?? true) {
          _triggerAlert(type: 'fire', confidence: confidence.round());
        }
      }
    }

    // Apply 3-frame (~300ms) temporal persistence check
    if (personDetectedThisFrame) {
      _consecutiveMotionFrames++;
      print('📈 Sustained motion frame: $_consecutiveMotionFrames / $_requiredMotionFrames');

      if (_consecutiveMotionFrames >= _requiredMotionFrames) {
        print('🚶 Intrusion verified after 300ms sustained motion!');
        _triggerAlert(type: 'intrusion', confidence: highestConfidence.round());
        _consecutiveMotionFrames = 0; // Reset after alert
      }
    } else {
      _consecutiveMotionFrames = 0; // Reset instantly if a frame fails motion test
    }
  }

  void _triggerSoundAlert(String soundType, [File? audioFile]) {
    if (!(_appState?.securitySettings.audioAnalysisEnabled ?? false)) return;

    String alertType;
    switch (soundType) {
      case 'gunshot':
        if (_appState?.detectionSettings['weapon'] ?? true) {
          alertType = 'weapon';
        } else {
          return;
        }
        break;
      case 'scream':
      case 'aggressive_voice':
        if (_appState?.detectionSettings['intrusion'] ?? true) {
          alertType = 'intrusion';
        } else {
          return;
        }
        break;
      default:
        return;
    }

    _triggerAlert(type: alertType, confidence: 85, audioFile: audioFile);
  }

  void _triggerPanicAlert() {
    if (_appState?.detectionSettings['intrusion'] ?? true) {
      _triggerAlert(type: 'intrusion', confidence: 100);
    }
  }

  void triggerPanicAlert() {
    _triggerPanicAlert();
  }

  Future<void> _triggerAlert({
    required String type,
    required int confidence,
    File? audioFile,
    Position? location,
    String? address,
  }) async {
    if (_appState == null) return;

    final isCameraDetection = type == 'intrusion' || type == 'fire' || type == 'weapon';

    final bool shouldPlaySound =
        type == 'sos' || type == 'theft'
        ? true
        : (isCameraDetection && _appState!.securitySettings.soundAlarmEnabled && !_streetModeService.isAlarmMuted);

    final bool shouldSendWhatsApp =
        type == 'sos' || type == 'theft'
        ? true
        : (isCameraDetection && _appState!.securitySettings.twilioEnabled);

    Uint8List? snapshot;
    if (_cameraController != null && _cameraController!.value.isInitialized && _isCameraStarted) {
      try {
        final image = await _cameraController!.takePicture();
        final bytes = await image.readAsBytes();
        snapshot = bytes;
      } catch (e) {
        print('❌ Failed to capture snapshot: $e');
      }
    }

    await _alertService.triggerAlert(
      type: type,
      confidence: confidence,
      phoneNumbers: _appState!.phoneNumbers,
      snapshot: snapshot,
      audioFile: audioFile,
      playSound: shouldPlaySound,
      sendWhatsApp: shouldSendWhatsApp,
      location: location,
      address: address,
    );
  }

  void setMotionThreshold(double threshold) {
    _homeModeService.setMotionThreshold(threshold);
  }

  void setPanicThreshold(double threshold) {
    _streetModeService.setPanicThreshold(threshold);
  }

  bool get isAlarmMuted => _streetModeService.isAlarmMuted;

  void toggleAlarmMute() {
    _streetModeService.toggleMute();
  }

  @override
  void dispose() {
    _sosTimer?.cancel();
    stopCamera();
    stopRtspStream();
    _cameraController?.dispose();
    _homeModeService.dispose();
    _streetModeService.dispose();
    _alertService.dispose();
    AudioRecorderService.dispose();
    super.dispose();
  }
}
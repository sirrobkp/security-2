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
import '../services/fire_review_service.dart';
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
  
  // SOS related variables
  Timer? _sosTimer;
  bool _sosEnabled = true;
  bool _isSosTriggered = false;
  bool _volumeListenerInitialized = false;
  bool _sosServicesInitialized = false;
  
  // Frame processing - UI thread only does minimal work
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

  // CRITICAL FIX: Enforce sequential pipeline setup to avoid race conditions with native permissions
  // ── Fire approval flow ────────────────────────────────────────────────
  // A fire/smoke detection does NOT alarm by itself. It is sent to the admin
  // (with a snapshot); only when the admin approves does the alert fire here.
  final FireReviewService _fireReviewService = FireReviewService();
  String? _userId;
  String? _pendingFireReviewId;
  Uint8List? _pendingFireSnapshot;
  int _pendingFireConfidence = 0;
  StreamSubscription<String>? _fireReviewSub;
  Timer? _fireReviewTimeout;
  bool _fireReviewStarting = false;
  DateTime _lastFireReviewAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// How long to wait for the admin before giving up on a request.
  static const Duration _fireReviewTimeoutDuration = Duration(minutes: 10);

  /// Minimum gap between requests (also applied after the admin answers), so a
  /// rejected false positive isn't immediately re-sent over and over.
  static const Duration _fireReviewCooldown = Duration(minutes: 2);

  /// What to do if the admin never answers. false = the request just expires
  /// and NO alarm sounds. Set true to sound the alarm anyway on timeout.
  static const bool _alertOnFireReviewTimeout = false;

  /// true  = a fire detection is sent to the admin and only alarms once approved.
  /// false = no admin step: the alert fires as soon as HomeModeService reports
  ///         a fire. Those reports have ALREADY passed the service's automatic
  ///         double check (persistence + spatial consistency + flicker over
  ///         several fresh frames), so this is not a raw single-frame alarm.
  /// Smoke is ignored in both modes.
  ///
  /// TEMPORARILY false: admin approval is switched off in favour of the
  /// automatic double check. All the admin-review code below is left in place
  /// untouched — set this back to true to restore it.
  static const bool _requireFireApproval = false;

  bool get hasPendingFireReview => _pendingFireReviewId != null;

  void setCurrentUserId(String? uid) => _userId = uid;

  Future<void>? _initFuture;

  /// Safe to call from anywhere: concurrent callers share one run, and a
  /// finished run clears itself so a later call can retry (e.g. after the
  /// user grants camera permission in system settings).
  Future<void> initializeServices() {
    return _initFuture ??=
        _initializeServicesImpl().whenComplete(() => _initFuture = null);
  }

  Future<void> _initializeServicesImpl() async {
    print('🚀 [Lifecycle] Initializing structural device permissions...');
    try {
      // 1. Resolve camera access permissions explicitly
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

      // 2. Safely initialize native hardware layer
      if (!_isCameraInitialized) {
        await initCamera();
      }

      // 3. Only spawn background Isolates once main thread permission loops completely finish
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
    // Idempotent: a stray second call must never dispose/replace a live controller.
    if (_isCameraInitialized && _cameraController?.value.isInitialized == true) return;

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

      // A previous failed attempt may have left a dead controller behind.
      await _cameraController?.dispose();
      _cameraController = null;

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

  /// Triggers the 1-minute arming delay (Grace Period)
  void startArmingGracePeriod({int durationSeconds = 60}) {
    _homeModeService.startArmingGracePeriod(durationSeconds: durationSeconds);
    notifyListeners();
  }

  /// Cancels the arming delay if camera is stopped early
  void cancelGracePeriod() {
    _homeModeService.cancelGracePeriod();
    notifyListeners();
  }

  /// Returns true only if the preview + image stream are actually running.
  /// Callers must check this before marking the app as "connected".
  Future<bool> startCamera() async {
    // If startup init is still running (permission prompt, isolate spawn),
    // wait for it instead of racing it.
    final pendingInit = _initFuture;
    if (pendingInit != null) await pendingInit;

    if (!_isCameraInitialized || _cameraController == null) {
      print('⚠️ startCamera: camera not initialized, (re)creating controller...');
      await initCamera();
      if (!_isCameraInitialized) {
        // First-run / permission path: full init (asks for permission if needed).
        await initializeServices();
      }
    }

    if (!_isCameraInitialized ||
        _cameraController == null ||
        !_cameraController!.value.isInitialized) {
      print('❌ startCamera: camera unavailable (permission denied or init failed)');
      return false;
    }

    if (_isCameraStarted) return true;

    try {
      // Refresh the communication isolate channel immediately before the stream runs
      await _homeModeService.initialize();

      // Defensive: a stale stream from an interrupted stop would make
      // startImageStream throw "already streaming".
      if (_cameraController!.value.isStreamingImages) {
        await _cameraController!.stopImageStream();
      }

      await _cameraController!.startImageStream((image) {
        if (_isDetecting) {
          _processFrameForDetection(image);
        }
      });
      _isCameraStarted = true;
      notifyListeners();
      return true;
    } catch (e, st) {
      print('❌ Failed to start camera stream: $e\n$st');
      _isCameraStarted = false;
      notifyListeners();
      return false;
    }
  }

  Future<void> stopCamera() async {
    // Flip state FIRST so the UI and the frame handler stop immediately, even
    // if a native call below hangs or throws. (Previously any exception from
    // stopImageStream() skipped these lines, leaving the app "running".)
    _isDetecting = false;
    _isCameraStarted = false;
    cancelGracePeriod();
    _cancelPendingFireReview();
    notifyListeners();

    final controller = _cameraController;

    try {
      if (controller != null &&
          controller.value.isInitialized &&
          controller.value.isStreamingImages) {
        await controller.stopImageStream().timeout(const Duration(seconds: 3));
      }
    } catch (e) {
      print('⚠️ stopImageStream: $e');
    }

    try {
      await _homeModeService.terminateIsolate();
    } catch (e) {
      print('⚠️ terminateIsolate: $e');
    }
    _homeModeService.reset();

    // Release the camera hardware too (camera indicator off, battery saved).
    // startCamera() re-creates the controller on the next start.
    if (controller != null) {
      _cameraController = null;
      _isCameraInitialized = false;
      notifyListeners(); // unmounts CameraPreview before we dispose its controller
      try {
        await WidgetsBinding.instance.endOfFrame
            .timeout(const Duration(milliseconds: 500));
      } catch (_) {}
      try {
        await controller.dispose();
      } catch (e) {
        print('⚠️ camera dispose: $e');
      }
    }

    notifyListeners();
  }

  /// Start RTSP streaming mode with background isolate initialization
  Future<void> startRtspStream() async {
    try {
      await _homeModeService.initialize();
      _isRtspStarted = true;
      _isDetecting = true;
      notifyListeners();
      print('✅ RTSP stream and detection pipeline initialized');
    } catch (e) {
      print('❌ Failed to start RTSP detection pipeline: $e');
    }
  }

  /// Stop RTSP streaming mode
  Future<void> stopRtspStream() async {
    _isRtspStarted = false;
    _isDetecting = false;
    cancelGracePeriod();
    _cancelPendingFireReview();
    await _homeModeService.terminateIsolate();
    _homeModeService.reset();
    notifyListeners();
  }

  /// Process incoming snapshot frames from RTSP camera feed
  void processRtspFrame(Uint8List frameBytes, int width, int height) {
    if (!_isDetecting) return;
    if (!(_appState?.isHomeMode ?? true)) return;

    final now = DateTime.now();
    if (now.difference(_lastFrameTime).inMilliseconds < 200) return;
    _lastFrameTime = now;

    // [frameBytes] is an ENCODED snapshot (PNG from VLC), not raw pixels, so it
    // goes down the decode path. width/height are ignored: the real size is
    // read from the decoded image.
    _homeModeService.detectMotionFromEncoded(frameBytes);
  }

  void setPocketDetection(bool enabled) {
    if (_appState == null) return;
    
    print('📦 Updating pocket detection to: $enabled');
    _appState!.securitySettings.pocketDetectionEnabled = enabled;
    _appState!.setPocketDetection(enabled); 
    
    _streetModeService.setPocketDetectionEnabled(enabled);
    notifyListeners();
  }

  void startDetection() {
    if (!_isCameraStarted && !_isRtspStarted) {
      print('⚠️ Cannot start detection - video source not started');
      return;
    }
    if (_isDetecting) return;
    _isDetecting = true;
    print('🎯 Detection started');
    notifyListeners();
  }

  void stopDetection() {
    _isDetecting = false;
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
    if (!_sosEnabled) {
      print('⚠️ SOS is disabled');
      return;
    }
    
    if (_isSosTriggered) return;

    _isSosTriggered = true;
    print('🆘🆘🆘 SOS TRIGGERED! 🆘🆘🆘');
    
    Position? location;
    String address = '';
    
    print('📍 Getting location for SOS...');
    location = await LocationService.getCurrentLocation();
    if (location != null) {
      address = await LocationService.getAddressFromLatLng(location);
      print('📍 SOS Location: ${location.latitude}, ${location.longitude}');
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
    print('🔧 Setting up callbacks...');
    
    _homeModeService.onMotionDetected = (hasMotion) {
      _isMotionDetected = hasMotion;
      _motionIntensity = hasMotion ? 0.8 : 0.0;
      notifyListeners();
    };
    
    _homeModeService.onObjectsDetected = (detections) {
      print('🔴🔴🔴🔴🔴 PERSON DETECTED BY MOTION! 🔴🔴🔴🔴🔴');
      _handleThreatDetections(detections);
    };

    // Grace Period listeners to notify UI rebuilds during arming
    _homeModeService.onGracePeriodTick = (secondsRemaining) {
      notifyListeners();
    };

    _homeModeService.onArmed = () {
      notifyListeners();
    };

    _streetModeService.onTheftDetected = () {
      print('🔴🔴🔴 THEFT DETECTED - PLAYING ALARM! 🔴🔴🔴');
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
    
    print('✅ Callbacks set up complete');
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
    
    print('📋 Detection settings synced: motion=${_appState!.detectionSettings['motion']}, fire=${_appState!.detectionSettings['fire']}');
  }

  void toggleDetectionSetting(String key) {
    _appState?.toggleDetectionSetting(key);
    updateDetectionSettings();
  }

  void _processFrameForDetection(CameraImage cameraImage) {
    if (!_isDetecting) return;
    if (!(_appState?.isHomeMode ?? true)) return;
    
    final now = DateTime.now();
    if (now.difference(_lastFrameTime).inMilliseconds < 33) return;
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

  void _handleThreatDetections(List<Map<String, dynamic>> detections) {
    // Results can still arrive from the isolate right after Disconnect.
    if (!_isDetecting) {
      print('⏭️ Detection stopped - ignoring late result');
      return;
    }

    if (!(_appState?.detectionSettings['motion'] ?? true)) {
      print('⏭️ Motion detection disabled - ignoring detection');
      return;
    }

    for (final detection in detections) {
      final label = detection['label'].toString().toLowerCase();
      final confidence = ((detection['confidence'] as double) * 100).round();

      if (label.contains('person')) {
        print('🚶 Person detected! Confidence: $confidence%');
        _triggerAlert(type: 'intrusion', confidence: confidence);
      } else if (label.contains('fire')) {
        // Fire only — smoke is ignored (the fire model's smoke class is not even evaluated).
        if (_appState?.detectionSettings['fire'] ?? true) {
          if (_requireFireApproval) {
            print('🔥 $label suspected ($confidence%) — requesting admin approval');
            _requestFireApproval(label, confidence);
          } else {
            print('🔥 Fire VERIFIED by automatic double check! Confidence: $confidence%');
            _triggerAlert(type: 'fire', confidence: confidence);
          }
        } else {
          print('⏭️ Fire detection disabled - ignoring');
        }
      }
    }
  }

  // ── Fire approval flow ────────────────────────────────────────────────

  Future<void> _requestFireApproval(String label, int confidence) async {
    if (_pendingFireReviewId != null || _fireReviewStarting) return; // one at a time
    final now = DateTime.now();
    if (now.difference(_lastFireReviewAt) < _fireReviewCooldown) return;

    final uid = _userId;
    if (uid == null) {
      print('❌ Fire review: no signed-in user id set — cannot send request');
      return;
    }

    _fireReviewStarting = true;
    _lastFireReviewAt = now;
    try {
      final snapshot = await _captureSnapshot();
      if (!_isDetecting) return; // disconnected while we were taking the photo

      final handle = _fireReviewService.submit(
        userId: uid,
        label: label,
        confidence: confidence,
        image: snapshot,
      );
      _pendingFireReviewId = handle.id;
      _pendingFireSnapshot = snapshot;
      _pendingFireConfidence = confidence;

      // Don't block on the server ack (offline-safe) — just react to failure.
      handle.written.catchError((Object e) {
        print('❌ Fire review request failed to send: $e');
        if (_pendingFireReviewId == handle.id) _clearFireReview();
      });

      _fireReviewSub = _fireReviewService.watchStatus(handle.id).listen(
        _onFireReviewStatus,
        onError: (Object e) => print('⚠️ Fire review listener error: $e'),
      );
      _fireReviewTimeout = Timer(_fireReviewTimeoutDuration, _onFireReviewTimeout);

      print('🔥 Fire review ${handle.id} sent — waiting for admin approval');
      notifyListeners();
    } catch (e) {
      print('❌ Fire review error: $e');
    } finally {
      _fireReviewStarting = false;
    }
  }

  void _onFireReviewStatus(String status) {
    final id = _pendingFireReviewId;
    if (id == null) return;

    if (status == 'approved') {
      final snapshot = _pendingFireSnapshot;
      final confidence = _pendingFireConfidence;
      _clearFireReview(startCooldown: true);
      print('🔥🔥🔥 Admin CONFIRMED the fire — triggering alert');
      _triggerAlert(type: 'fire', confidence: confidence, snapshot: snapshot);
      _fireReviewService.markAlerted(id);
    } else if (status == 'rejected') {
      _clearFireReview(startCooldown: true);
      print('✅ Admin marked the fire detection as a false alarm — no alert');
    }
    // 'pending' (and anything else): keep waiting.
  }

  void _onFireReviewTimeout() {
    final id = _pendingFireReviewId;
    if (id == null) return;
    final snapshot = _pendingFireSnapshot;
    final confidence = _pendingFireConfidence;

    print('⏱️ No admin answer for fire review $id within '
        '${_fireReviewTimeoutDuration.inMinutes} min');
    _fireReviewService.setStatus(id, 'expired');
    _clearFireReview(startCooldown: true);

    if (_alertOnFireReviewTimeout) {
      _triggerAlert(type: 'fire', confidence: confidence, snapshot: snapshot);
    }
  }

  /// Called when detection stops: withdraw a still-waiting request.
  void _cancelPendingFireReview() {
    final id = _pendingFireReviewId;
    if (id == null) return;
    _fireReviewService.setStatus(id, 'cancelled');
    _clearFireReview();
  }

  void _clearFireReview({bool startCooldown = false}) {
    _fireReviewSub?.cancel();
    _fireReviewSub = null;
    _fireReviewTimeout?.cancel();
    _fireReviewTimeout = null;
    _pendingFireReviewId = null;
    _pendingFireSnapshot = null;
    _pendingFireConfidence = 0;
    if (startCooldown) _lastFireReviewAt = DateTime.now();
    notifyListeners();
  }

  Future<Uint8List?> _captureSnapshot() async {
    if (_cameraController != null &&
        _cameraController!.value.isInitialized &&
        _isCameraStarted) {
      try {
        final image = await _cameraController!
            .takePicture()
            .timeout(const Duration(seconds: 4));
        return await image.readAsBytes();
      } catch (e) {
        print('❌ Failed to capture snapshot: $e');
      }
    }
    return null;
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
    Uint8List? snapshot,
    File? audioFile,
    Position? location,
    String? address,
  }) async {
    print('🚨🚨🚨 _triggerAlert CALLED! type="$type", confidence=$confidence 🚨🚨🚨');
    
    if (_appState == null) {
      print('❌ _appState is null!');
      return;
    }
    
    final isCameraDetection = type == 'intrusion' || type == 'fire' || type == 'weapon';
    
    final bool shouldPlaySound = 
        type == 'sos' || type == 'theft'
        ? true
        : (isCameraDetection && _appState!.securitySettings.soundAlarmEnabled && !_streetModeService.isAlarmMuted);
    
    final bool shouldSendWhatsApp =
        type == 'sos' || type == 'theft'
        ? true
        : (isCameraDetection && _appState!.securitySettings.twilioEnabled);
    
    // Use the snapshot we were handed (e.g. the one the admin approved);
    // otherwise take a fresh one.
    snapshot ??= await _captureSnapshot();
    
    print('📤 Sending alert to AlertService...');
    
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
    
    print('✅ Alert sent to AlertService successfully!');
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
    _fireReviewSub?.cancel();
    _fireReviewTimeout?.cancel();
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
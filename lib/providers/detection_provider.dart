import 'dart:async';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:camera/camera.dart';
import '../services/home_mode_service.dart';
import '../services/street_mode_service.dart';
import '../services/alert_service.dart';
import '../models/alert.dart';
import '../providers/app_state.dart';

class DetectionProvider extends ChangeNotifier {
  CameraController? _cameraController;
  bool _isInitialized = false;
  bool _isDetecting = false;
  bool _isMotionDetected = false;
  double _motionIntensity = 0.0;
  
  // Services
  final HomeModeService _homeModeService = HomeModeService();
  final StreetModeService _streetModeService = StreetModeService();
  final AlertService _alertService = AlertService();
  
  // Streams
  StreamSubscription? _cameraImageSubscription;
  
  // AppState reference
  AppState? _appState;

  // Getters
  CameraController? get cameraController => _cameraController;
  bool get isInitialized => _isInitialized;
  bool get isDetecting => _isDetecting;
  bool get isMotionDetected => _isMotionDetected;
  double get motionIntensity => _motionIntensity;

  Future<void> initialize() async {
    // Don't set loading state during potential build phase
    try {
      // Initialize services
      await _homeModeService.initialize();
      await _streetModeService.initialize();
      
      // Set up callbacks
      void _setupCallbacks() {
        // Home mode callbacks
        _homeModeService.onMotionDetected = (hasMotion) {
          _isMotionDetected = hasMotion;
          _motionIntensity = hasMotion ? 0.8 : 0.0;
          notifyListeners();
        };
        
        _homeModeService.onObjectsDetected = (detections) {
          _handleThreatDetections(detections);
        };
        
        // Street mode callbacks - ALL RESTORED
        _streetModeService.onSoundDetected = (soundType) {
          _appState?.setLastDetectedSound(soundType);
          _triggerSoundAlert(soundType);
        };
        
        _streetModeService.onPanicDetected = () {
          _triggerPanicAlert();
        };
        
        _streetModeService.onPocketStateChanged = (inPocket) { // RESTORED
          print('📱 Pocket state changed: $inPocket');
          // You can use this to adjust sensitivity or trigger actions
          if (inPocket) {
            // Phone is in pocket - maybe reduce screen brightness
            // Or enable power saving mode
          } else {
            // Phone is out of pocket - normal operation
          }
        };
        
        // Alert service callback
        _alertService.onAlertCreated = (alert) {
          _appState?.setCurrentThreat(alert);
        };
      }
      
      // Initialize camera - do this after a short delay
      Future.microtask(() async {
        try {
          final cameras = await availableCameras();
          if (cameras.isEmpty) {
            throw Exception('No cameras available');
          }

          _cameraController = CameraController(
            cameras.first,
            ResolutionPreset.high,
            enableAudio: false,
          );

          await _cameraController!.initialize();
          _isInitialized = true;
          notifyListeners();
        } catch (e) {
          debugPrint('Error initializing camera: $e');
          _isInitialized = false;
          notifyListeners();
        }
      });
      
    } catch (e) {
      debugPrint('Error initializing detection: $e');
      _isInitialized = false;
      notifyListeners();
    }
  }

  void _setupCallbacks() {
    // Home mode callbacks
    _homeModeService.onMotionDetected = (hasMotion) {
      _isMotionDetected = hasMotion;
      _motionIntensity = hasMotion ? 0.8 : 0.0;
      notifyListeners();
    };
    
    _homeModeService.onObjectsDetected = (detections) {
      _handleThreatDetections(detections);
    };
    
    // Street mode callbacks
    _streetModeService.onSoundDetected = (soundType) {
      _appState?.setLastDetectedSound(soundType);
      _triggerSoundAlert(soundType);
    };
    
    _streetModeService.onPanicDetected = () {
      _triggerPanicAlert(); // This is now defined below
    };
    
    _streetModeService.onPocketStateChanged = (inPocket) {
      print('📱 Pocket state: $inPocket');
      // Can be used to adjust sensitivity
    };
    
    // Alert service callback
    _alertService.onAlertCreated = (alert) {
      _appState?.setCurrentThreat(alert);
    };
  }

  void setAppState(AppState appState) {
    _appState = appState;
  }

  Future<void> startDetection() async {
    if (!_isInitialized || _isDetecting) return;

    _isDetecting = true;
    notifyListeners();

    try {
      if (_appState?.isHomeMode ?? true) {
        // Home mode: Start with motion detection
        await _cameraController!.startImageStream((CameraImage image) async {
          if (_isDetecting) {
            // First check for motion
            bool hasMotion = _homeModeService.detectMotion(image);
            
            // If motion detected, run YOLO
            if (hasMotion) {
              final threats = await _homeModeService.runYoloDetection(image);
              if (threats.isNotEmpty) {
                _handleThreatDetections(threats);
              }
            }
          }
        });
      } else {
        // Street mode: Start all sensors
        _streetModeService.startMonitoring(); // Removed await since it's not async
        
        // Also run camera for visual verification
        await _cameraController!.startImageStream((CameraImage image) {
          // Just capture frames for snapshots if needed
        });
      }
    } catch (e) {
      debugPrint('Error starting detection: $e');
      _isDetecting = false;
      notifyListeners();
    }
  }

  void _handleThreatDetections(List<Map<String, dynamic>> detections) {
    for (final detection in detections) {
      final label = detection['label'].toString().toLowerCase();
      final confidence = (detection['confidence'] as double) * 100;
      
      String alertType;
      if (label.contains('fire') || label.contains('smoke')) {
        alertType = 'fire';
      } else if (label.contains('knife') || label.contains('gun') || label.contains('scissors')) {
        alertType = 'weapon';
      } else if (label.contains('person')) {
        alertType = 'intrusion';
      } else {
        continue;
      }
      
      _triggerAlert(
        type: alertType,
        confidence: confidence.round(),
      );
    }
  }

  void _triggerSoundAlert(String soundType) {
    String alertType;
    switch (soundType) {
      case 'gunshot':
        alertType = 'weapon';
        break;
      case 'scream':
      case 'aggressive_voice':
        alertType = 'intrusion';
        break;
      default:
        return;
    }
    
    _triggerAlert(
      type: alertType,
      confidence: 85,
    );
  }

  // Fixed: Added this missing method
  void _triggerPanicAlert() {
    _triggerAlert(
      type: 'intrusion',
      confidence: 100,
    );
  }

  // Fixed: Added this missing method for public access
  void triggerPanicAlert() {
    _triggerPanicAlert();
  }

  Future<void> _triggerAlert({
    required String type,
    required int confidence,
  }) async {
    if (_appState == null) return;
    
    // Capture snapshot
    Uint8List? snapshot;
    if (_cameraController != null && _cameraController!.value.isInitialized) {
      try {
        final image = await _cameraController!.takePicture();
        final bytes = await image.readAsBytes();
        snapshot = bytes;
      } catch (e) {
        print('❌ Failed to capture snapshot: $e');
      }
    }
    
    // Trigger alert service
    await _alertService.triggerAlert(
      type: type,
      confidence: confidence,
      phoneNumbers: _appState!.phoneNumbers,
      snapshot: snapshot,
      playSound: _appState!.securitySettings.soundAlarmEnabled,
    );
  }

  void stopDetection() {
    _isDetecting = false;
    _cameraController?.stopImageStream();
    _streetModeService.stopMonitoring();
    _homeModeService.reset();
    notifyListeners();
  }

  void setMotionThreshold(double threshold) {
    _homeModeService.setMotionThreshold(threshold);
  }

  void setPanicThreshold(double threshold) {
    _streetModeService.setPanicThreshold(threshold);
  }

  @override
  void dispose() {
    stopDetection();
    _cameraController?.dispose();
    _homeModeService.dispose();
    _streetModeService.dispose();
    _alertService.dispose();
    super.dispose();
  }
}
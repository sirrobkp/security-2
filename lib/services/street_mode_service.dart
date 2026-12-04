import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:path_provider/path_provider.dart';
import 'package:proximity_sensor/proximity_sensor.dart';

class StreetModeService {
  /// Pocket detection is switched OFF app-wide. While this is false the
  /// proximity sensor is never started, the alarm is never auto-muted for being
  /// "in a pocket", and the "phone taken out of pocket" theft alert cannot fire.
  /// It is the single source of truth: even if old saved settings or another
  /// caller asks for pocket detection, setPocketDetectionEnabled() overrides it.
  static const bool pocketDetectionSupported = false;

  // Sensors
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<int>? _proximitySubscription;
  
  // SOS Method Channel
  static const MethodChannel _sosChannel = MethodChannel('com.securevision/sos');
  
  // State
  double _currentAcceleration = 0.0;
  bool _isInPocket = false;
  String _lastDetectedSound = '';
  int _proximityValue = -1;
  int _lastProximityValue = -1;  // Track previous value for direction detection
  
  // Alarm mute state
  bool _isAlarmMuted = false;
  bool _pocketDetectionEnabled = false; // off by default (see pocketDetectionSupported)
  bool _wasManuallyMuted = false;
  bool _volumeListenerActive = false;
  
  // Simple proximity-based theft detection
  bool _wasInPocket = false;
  bool _isInitialized = false;
  bool _isProcessingTheft = false; // Debounce flag to prevent event loops
  
  // Thresholds
  double _panicThreshold = 15.0;
  bool _audioAnalysisEnabled = false;
  
  // Callbacks
  Function()? onSOSTriggered;
  Function(String soundType, File? audioFile)? onSoundDetected;
  Function()? onPanicDetected;
  Function(bool inPocket)? onPocketStateChanged;
  Function(bool muted)? onAlarmMutedChanged;
  Function()? onTheftDetected;
  
  // Getters
  double get currentAcceleration => _currentAcceleration;
  bool get isInPocket => _isInPocket;
  String get lastDetectedSound => _lastDetectedSound;
  int get proximityValue => _proximityValue;
  bool get isAlarmMuted => _isAlarmMuted;
  
  // Initialize volume listener ONCE
  void initVolumeListener() {
    if (_volumeListenerActive) {
      print('🎯 Volume listener already active');
      return;
    }
    
    print('🎯🎯🎯 INITIALIZING VOLUME LISTENER (ALWAYS ACTIVE) 🎯🎯🎯');
    _volumeListenerActive = true;
    _sosChannel.setMethodCallHandler(_handleSosCall);
    _sosChannel.invokeMethod('startSosListener');
  }
  
  Future<bool> initialize() async {
    try {
      await Permission.sensors.request();
      
      // If setup flags specify starting active, initialize native tracking streams
      if (_pocketDetectionEnabled) {
        _startProximityListener();
      }
      
      print('✅ Street Mode Service initialized');
      return true;
      
    } catch (e) {
      print('❌ Street Mode initialization error: $e');
      return false;
    }
  }

  // FIX: Dynamic hardware binding loop. Attaches a live native listener when active.
  void _startProximityListener() {
    if (!pocketDetectionSupported) return; // feature is off app-wide
    if (_proximitySubscription != null) return;

    print('📡 Activating Native Proximity Sensor hardware channel...');
    try {
      _proximitySubscription = ProximitySensor.events.listen((int distance) {
        _proximityValue = distance;
        
        if (!_isInitialized) {
          _isInitialized = true;
          _wasInPocket = (distance != 0);
          print('📱 INITIALIZED: _wasInPocket = $_wasInPocket (first reading=$distance)');
        }
        
        String pocketState = (distance != 0) ? "IN POCKET" : "OUT OF POCKET";
        print('📱 Proximity changed: value=$distance ($pocketState)');
        
        Future.delayed(Duration.zero, () {
          if (_pocketDetectionEnabled && !_wasManuallyMuted) {
            _checkTheftDetection();
          }
        });
        
        _lastProximityValue = distance;
      });
      print('✅ Proximity hardware hook attached successfully.');
    } catch (e) {
      print('⚠️ Proximity sensor hardware could not bind: $e');
    }
  }

  // FIX: Completely tears down native listeners so iOS releases control of display dimming
  void _stopProximityListener() {
    if (_proximitySubscription != null) {
      print('🛑 Canceling Proximity Hardware Channel subscription to prevent screen blackouts.');
      _proximitySubscription!.cancel();
      _proximitySubscription = null;
    }
    // Safety resets
    _isInitialized = false;
    _proximityValue = -1;
    _lastProximityValue = -1;
  }
  
  // VOLUME BUTTON HANDLER (2 presses = mute/unmute, 3 presses = SOS)
  Future<void> _handleSosCall(MethodCall call) async {
    if (call.method == 'onSosTriggered') {
      print('🚨 SOS triggered from native side!');
      onSOSTriggered?.call();
    }
    else if (call.method == 'onMuteToggle') {
      print('🔊 Volume button: 2 presses detected - TOGGLE MUTE');
      _wasManuallyMuted = !_wasManuallyMuted;
      
      if (_wasManuallyMuted) {
        print('🔊 User MANUALLY MUTED alarm (2 volume presses)');
      } else {
        print('🔊 User MANUALLY UNMUTED alarm (2 volume presses)');
      }
      
      _setAlarmMuted(_wasManuallyMuted);
    }
  }
  
  void _setAlarmMuted(bool muted) {
    if (_isAlarmMuted != muted) {
      _isAlarmMuted = muted;
      print('🔊 Alarm mute changed: ${muted ? "MUTED" : "UNMUTED"}');
      onAlarmMutedChanged?.call(muted);
    }
  }
  
  // Proximity-based theft detection (automatic)
  void _checkTheftDetection() {
    if (_isProcessingTheft) return;

    print('🔴🔴🔴 _checkTheftDetection() WAS CALLED! 🔴🔴🔴');
    print('🔴 _wasInPocket = $_wasInPocket');
    print('🔴 _proximityValue = $_proximityValue');
    
    bool isNowInPocket = (_proximityValue != 0);
    bool isNowOutOfPocket = (_proximityValue == 0);
    
    print('🔴 isNowInPocket = $isNowInPocket');
    print('🔴 isNowOutOfPocket = $isNowOutOfPocket');
    print('🔴 Condition (was in pocket AND now out of pocket) = ${_wasInPocket && isNowOutOfPocket}');
    
    if (_wasInPocket && isNowOutOfPocket) {
      _isProcessingTheft = true; 
      print('🚨🚨🚨 PHONE REMOVED FROM POCKET - THEFT ALERT! 🚨🚨🚨');
      
      _wasManuallyMuted = false;
      _setAlarmMuted(false);
      
      Future.microtask(() {
        print('🔴 Calling onTheftDetected callback...');
        onTheftDetected?.call();
        _isProcessingTheft = false; 
      });
    } else {
      print('📱 No theft detected: condition not met');
    }
    
    if (!_wasManuallyMuted) {
      if (_wasInPocket != isNowInPocket) {
        _isInPocket = isNowInPocket;
        print('📱 Pocket state changed: ${_isInPocket ? "IN POCKET" : "OUT OF POCKET"}');
        onPocketStateChanged?.call(_isInPocket);
        
        if (_isInPocket) {
          print('🔊 Phone IN pocket - Auto MUTING alarm');
          _setAlarmMuted(true);
        } else {
          print('🔊 Phone OUT of pocket - Auto UNMUTING alarm');
          _setAlarmMuted(false);
        }
      }
    } else {
      print('📱 Manual mute active - ignoring auto pocket mute/unmute');
    }
    
    _wasInPocket = isNowInPocket;
  }
  
  void toggleMute() {
    _wasManuallyMuted = !_wasManuallyMuted;
    _setAlarmMuted(_wasManuallyMuted);
  }
  
  void testTheftDetection() {
    if (!pocketDetectionSupported) {
      print('🧪 Theft test ignored: pocket detection is switched off.');
      return;
    }
    print('🧪 MANUAL THEFT TEST - Simulating phone removal from pocket');
    _wasInPocket = true;
    _checkTheftDetection();
    _wasInPocket = false;
    _checkTheftDetection();
  }
  
  // FIX: Dynamic UI switch binding entry point. Switches native engine channels dynamically.
  void setPocketDetectionEnabled(bool enabled) {
    final effective = pocketDetectionSupported && enabled;
    _pocketDetectionEnabled = effective;
    print('📱 Pocket detection ${effective ? "enabled" : "disabled"}');

    if (effective) {
      _startProximityListener();
      return;
    }

    _stopProximityListener();
    final wasInPocket = _isInPocket;
    _isInPocket = false;
    _wasInPocket = false;

    // The alarm may have been auto-muted because the phone was "in a pocket".
    // With the feature off it must not stay muted by that rule (a deliberate
    // manual mute with the volume buttons is left alone).
    if (!_wasManuallyMuted) _setAlarmMuted(false);

    // Only announce a change if there was one: the listener re-plays the alarm
    // when told the phone left a pocket while a threat is active.
    if (wasInPocket) onPocketStateChanged?.call(false);
  }
  
  void setAudioAnalysisEnabled(bool enabled) {
    _audioAnalysisEnabled = enabled;
    if (!enabled) {
      _stopAudioAnalysis();
    } else {
      _startAudioAnalysis();
    }
  }
  
  void startMonitoring() {
    print('🎯 Starting street mode monitoring with PROXIMITY THEFT DETECTION...');
    
    _accelerometerSubscription = accelerometerEvents.listen((AccelerometerEvent event) {
      _currentAcceleration = sqrt(
        event.x * event.x + event.y * event.y + event.z * event.z
      );
      
      if (_currentAcceleration > _panicThreshold && !_isInPocket && !_isAlarmMuted && !_wasManuallyMuted) {
        print('🚨 Fall/Panic detected! Acceleration: ${_currentAcceleration.toStringAsFixed(1)}');
        onPanicDetected?.call();
      }
    });
    
    if (_audioAnalysisEnabled) {
      _startAudioAnalysis();
    }
  }
  
  void _startAudioAnalysis() async {
    print('🎤 Audio analysis started');
  }
  
  void _stopAudioAnalysis() {
    print('🎤 Audio analysis stopped');
  }
  
  void setPanicThreshold(double threshold) {
    _panicThreshold = threshold;
  }
  
  void stopMonitoring() {
    print('🛑 Stopping street mode monitoring...');
    _accelerometerSubscription?.cancel();
    _stopProximityListener(); // Clears proximity hook on termination
    _stopAudioAnalysis();
  }
  
  void dispose() {
    stopMonitoring();
  } 
}
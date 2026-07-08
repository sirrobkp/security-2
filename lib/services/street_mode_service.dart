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
  bool _pocketDetectionEnabled = true;
  bool _wasManuallyMuted = false;
  bool _volumeListenerActive = false;
  
  // Simple proximity-based theft detection
  bool _wasInPocket = false;
  bool _isInitialized = false;
  bool _isProcessingTheft = false; // CRITICAL FIX: Debounce flag to prevent hardware/UI event loop locks
  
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
      
      try {
        _proximitySubscription = ProximitySensor.events.listen((int distance) {
          _proximityValue = distance;
          
          // CRITICAL FIX: Initialize _wasInPocket on first reading
          if (!_isInitialized) {
            _isInitialized = true;
            // FIXED: For your real phone, value != 0 means IN pocket
            // On your device: 0 = OUT of pocket, >0 = IN pocket
            _wasInPocket = (distance != 0);
            print('📱 INITIALIZED: _wasInPocket = $_wasInPocket (first reading=$distance)');
          }
          
          // FIXED: Determine pocket state for printing based on your phone's behavior
          String pocketState = (distance != 0) ? "IN POCKET" : "OUT OF POCKET";
          print('📱 Proximity changed: value=$distance ($pocketState)');
          
          // CRITICAL IOS SAFETY PRODUCER: Offload business logic check away from the 
          // immediate hardware sensor event thread to protect screen waking.
          Future.delayed(Duration.zero, () {
            if (_pocketDetectionEnabled && !_wasManuallyMuted) {
              _checkTheftDetection();
            }
          });
          
          _lastProximityValue = distance;
        });
        print('✅ Proximity sensor initialized');
      } catch (e) {
        print('⚠️ Proximity sensor not available: $e');
      }
      
      print('✅ Street Mode Service initialized');
      return true;
      
    } catch (e) {
      print('❌ Street Mode initialization error: $e');
      return false;
    }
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
    // Drop execution immediately if we are currently mid-alert callback frame loop
    if (_isProcessingTheft) return;

    // Debug logging
    print('🔴🔴🔴 _checkTheftDetection() WAS CALLED! 🔴🔴🔴');
    print('🔴 _wasInPocket = $_wasInPocket');
    print('🔴 _proximityValue = $_proximityValue');
    
    // FIXED: For your real phone: 0 = OUT of pocket (far), !=0 = IN pocket (near)
    bool isNowInPocket = (_proximityValue != 0);
    bool isNowOutOfPocket = (_proximityValue == 0);
    
    print('🔴 isNowInPocket = $isNowInPocket');
    print('🔴 isNowOutOfPocket = $isNowOutOfPocket');
    print('🔴 Condition (was in pocket AND now out of pocket) = ${_wasInPocket && isNowOutOfPocket}');
    
    // THEFT DETECTED: Phone was just taken OUT of pocket (was in pocket, now out)
    if (_wasInPocket && isNowOutOfPocket) {
      _isProcessingTheft = true; // Lock the execution gate to block sensor flicker
      print('🚨🚨🚨 PHONE REMOVED FROM POCKET - THEFT ALERT! 🚨🚨🚨');
      
      _wasManuallyMuted = false;
      _setAlarmMuted(false);
      
      // CRITICAL HARDWARE ISOLATION: Runs the massive UI callback changes completely 
      // safe inside the next rendering cycle so the iOS/Android hardware can clear its screen states.
      Future.microtask(() {
        print('🔴 Calling onTheftDetected callback...');
        onTheftDetected?.call();
        // print('🔴 Calling onPanicDetected callback...');
        // onPanicDetected?.call();
        _isProcessingTheft = false; // Open gate back up once callbacks safely clear
      });
    } else {
      print('📱 No theft detected: condition not met');
    }
    
    // Update pocket state for auto mute/unmute (only if not manually overridden)
    if (!_wasManuallyMuted) {
      if (_wasInPocket != isNowInPocket) {
        _isInPocket = isNowInPocket;
        print('📱 Pocket state changed: ${_isInPocket ? "IN POCKET" : "OUT OF POCKET"}');
        onPocketStateChanged?.call(_isInPocket);
        
        // FIXED: In pocket = MUTE alarm, Out of pocket = UNMUTE alarm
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
    
    // Update state for next comparison
    _wasInPocket = isNowInPocket;
  }
  
  // Public method for UI button to toggle mute
  void toggleMute() {
    _wasManuallyMuted = !_wasManuallyMuted;
    _setAlarmMuted(_wasManuallyMuted);
  }
  
  // Public method to manually trigger theft detection (for testing)
  void testTheftDetection() {
    print('🧪 MANUAL THEFT TEST - Simulating phone removal from pocket');
    _wasInPocket = true;
    _checkTheftDetection();
    _wasInPocket = false;
    _checkTheftDetection();
  }
  
  void setPocketDetectionEnabled(bool enabled) {
    _pocketDetectionEnabled = enabled;
    print('📱 Pocket detection ${enabled ? "enabled" : "disabled"}');
    if (!enabled) {
      _isInPocket = false;
      _wasInPocket = false;
      onPocketStateChanged?.call(false);
    }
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
      
      // Fall detection (only if not manually muted and not in pocket)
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
    _proximitySubscription?.cancel();
    _stopAudioAnalysis();
  }
  
  void dispose() {
    stopMonitoring();
  } 
}
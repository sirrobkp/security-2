import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tflite_flutter/tflite_flutter.dart';

class StreetModeService {
  // Sensors
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  
  // Audio
  FlutterSoundRecorder? _audioRecorder;
  StreamSubscription<Uint8List>? _audioSubscription;
  final List<double> _audioBuffer = [];
  Timer? _analysisTimer;
  
  // TFLite Model for sound classification
  Interpreter? _soundClassifier;
  bool _isModelLoaded = false;
  
  // Sound types
  static const List<String> soundLabels = [
    'scream',
    'aggressive_voice',
    'gunshot',
    'normal',
    'silence'
  ];
  
  // State
  double _currentAcceleration = 0.0;
  bool _isInPocket = false;
  String _lastDetectedSound = '';
  
  // For pocket detection - store recent acceleration values
  final List<double> _recentAccelerations = [];
  static const int _maxSamples = 30; // Store last 3 seconds (assuming 10Hz sampling)
  
  // Thresholds
  double _panicThreshold = 15.0;
  
  // Callbacks
  Function(String soundType)? onSoundDetected;
  Function()? onPanicDetected;
  Function(bool inPocket)? onPocketStateChanged;
  
  // Getters
  double get currentAcceleration => _currentAcceleration;
  bool get isInPocket => _isInPocket;
  String get lastDetectedSound => _lastDetectedSound;
  
  Future<bool> initialize() async {
    try {
      // Request permissions
      await Permission.sensors.request();
      var micStatus = await Permission.microphone.request();
      
      if (!micStatus.isGranted) {
        print('❌ Microphone permission denied');
        return false;
      }
      
      // Load sound classification model
      await _loadSoundModel();
      
      // Initialize audio recorder
      _audioRecorder = FlutterSoundRecorder();
      await _audioRecorder!.openRecorder();
      
      print('✅ Street Mode Service initialized');
      return true;
      
    } catch (e) {
      print('❌ Street Mode initialization error: $e');
      return false;
    }
  }
  
  Future<void> _loadSoundModel() async {
    try {
      _soundClassifier = await Interpreter.fromAsset('assets/models/sound_classifier.tflite');
      _isModelLoaded = true;
      print('✅ Sound classification model loaded');
    } catch (e) {
      print('❌ Failed to load sound model: $e');
    }
  }
  
  void startMonitoring() {
    print('🎯 Starting street mode monitoring...');
    
    // Start accelerometer monitoring
    _accelerometerSubscription = accelerometerEvents.listen((AccelerometerEvent event) {
      // Calculate magnitude of acceleration
      _currentAcceleration = sqrt(
        event.x * event.x + event.y * event.y + event.z * event.z
      );
      
      // Store recent acceleration for pocket detection
      _recentAccelerations.add(_currentAcceleration);
      if (_recentAccelerations.length > _maxSamples) {
        _recentAccelerations.removeAt(0);
      }
      
      // Check for panic (sudden high acceleration)
      if (_currentAcceleration > _panicThreshold) {
        print('🚨 Panic detected! Acceleration: ${_currentAcceleration.toStringAsFixed(1)}');
        onPanicDetected?.call();
      }
      
      // Detect pocket state based on acceleration patterns
      _detectPocketState();
    });
    
    // Start audio analysis
    _startAudioAnalysis();
  }
  
  void _detectPocketState() {
    if (_recentAccelerations.length < 10) return; // Need enough samples
    
    bool wasInPocket = _isInPocket;
    
    // Calculate average acceleration over recent samples
    double avgAccel = _recentAccelerations.reduce((a, b) => a + b) / _recentAccelerations.length;
    
    // Calculate variance (how much acceleration is changing)
    double variance = _recentAccelerations
        .map((a) => pow(a - avgAccel, 2))
        .reduce((a, b) => a + b) / _recentAccelerations.length;
    
    // Pocket detection logic:
    // - When in pocket, acceleration is generally low but has some variation (walking)
    // - When out of pocket and still, variance is very low
    // - When in use, variance is high (picking up, moving around)
    
    if (avgAccel < 1.5) {
      // Low acceleration - either still or in pocket
      if (variance > 0.2 && variance < 0.8) {
        // Moderate variance with low acceleration = in pocket while walking
        _isInPocket = true;
      } else if (variance < 0.1) {
        // Very low variance with low acceleration = device sitting still (not in pocket)
        _isInPocket = false;
      } else {
        // High variance with low acceleration = being handled
        _isInPocket = false;
      }
    } else {
      // High acceleration - device is being used actively
      _isInPocket = false;
    }
    
    // Special case: if acceleration is very low for extended period, probably not in pocket
    if (avgAccel < 0.3 && variance < 0.05) {
      _isInPocket = false; // Device is resting on a table
    }
    
    if (wasInPocket != _isInPocket) {
      print('📱 Pocket state changed: ${_isInPocket ? 'In pocket' : 'Out of pocket'}');
      print('   Avg Accel: ${avgAccel.toStringAsFixed(2)}, Variance: ${variance.toStringAsFixed(3)}');
      onPocketStateChanged?.call(_isInPocket);
    }
  }
  
  void _startAudioAnalysis() async {
    if (_audioRecorder == null) return;
    
    try {
      final controller = StreamController<Uint8List>();
      
      await _audioRecorder!.startRecorder(
        toStream: controller.sink,
        codec: Codec.pcm16,
        sampleRate: 16000,
        numChannels: 1,
      );
      
      _audioSubscription = controller.stream.listen((Uint8List buffer) {
        _handleAudioData(buffer);
      });
      
      _analysisTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
        if (_audioBuffer.length > 16000) {
          _analyzeAudioWithModel();
        }
      });
      
      print('🎤 Audio analysis started');
      
    } catch (e) {
      print('❌ Failed to start audio analysis: $e');
    }
  }
  
  void _handleAudioData(Uint8List buffer) {
    Float32List samples = _convertToFloat32(buffer);
    _audioBuffer.addAll(samples);
    
    if (_audioBuffer.length > 48000) {
      _audioBuffer.removeRange(0, _audioBuffer.length - 48000);
    }
  }
  
  Float32List _convertToFloat32(Uint8List bytes) {
    final samples = Float32List(bytes.length ~/ 2);
    for (int i = 0; i < samples.length; i++) {
      int sample = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
      if (sample > 32767) sample -= 65536;
      samples[i] = sample / 32768.0;
    }
    return samples;
  }
  
  void _analyzeAudioWithModel() {
    if (!_isModelLoaded || _soundClassifier == null || _audioBuffer.length < 16000) return;
    
    try {
      List<double> inputSamples = _audioBuffer.sublist(
        _audioBuffer.length - 16000,
        _audioBuffer.length,
      );
      
      var input = [inputSamples];
      var output = List.filled(1 * soundLabels.length, 0.0).reshape([1, soundLabels.length]);
      
      _soundClassifier!.run(input, output);
      
      double maxConfidence = 0;
      int maxIndex = 0;
      
      for (int i = 0; i < soundLabels.length; i++) {
        double confidence = output[0][i];
        if (confidence > maxConfidence) {
          maxConfidence = confidence;
          maxIndex = i;
        }
      }
      
      if (maxConfidence > 0.7) {
        String detectedSound = soundLabels[maxIndex];
        
        if (detectedSound != 'normal' && detectedSound != 'silence') {
          if (detectedSound != _lastDetectedSound) {
            _lastDetectedSound = detectedSound;
            print('🔊 Sound detected: $detectedSound (${(maxConfidence * 100).round()}%)');
            onSoundDetected?.call(detectedSound);
          }
        }
      }
      
    } catch (e) {
      print('❌ Audio analysis error: $e');
    }
  }
  
  void setPanicThreshold(double threshold) {
    _panicThreshold = threshold;
  }
  
  void stopMonitoring() {
    print('🛑 Stopping street mode monitoring...');
    
    _accelerometerSubscription?.cancel();
    _analysisTimer?.cancel();
    _audioSubscription?.cancel();
    _audioRecorder?.stopRecorder();
    _audioBuffer.clear();
    _recentAccelerations.clear();
  }
  
  void dispose() {
    stopMonitoring();
    _audioRecorder?.closeRecorder();
    _soundClassifier?.close();
  }
}
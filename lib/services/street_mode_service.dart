import 'dart:async';
import 'dart:math';
import 'dart:typed_data';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:path_provider/path_provider.dart';
import 'package:proximity_sensor/proximity_sensor.dart';

class StreetModeService {
  // Sensors
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<int>? _proximitySubscription;
  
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
  File? _currentAudioFile;
  bool _isRecordingForAlert = false;
  int _proximityValue = 0;
  
  // For pocket detection - store recent acceleration values
  final List<double> _recentAccelerations = [];
  static const int _maxSamples = 30;
  
  // Thresholds
  double _panicThreshold = 15.0;
  
  // Callbacks
  Function(String soundType, File? audioFile)? onSoundDetected;
  Function()? onPanicDetected;
  Function(bool inPocket)? onPocketStateChanged;
  
  // Getters
  double get currentAcceleration => _currentAcceleration;
  bool get isInPocket => _isInPocket;
  String get lastDetectedSound => _lastDetectedSound;
  int get proximityValue => _proximityValue;
  
  Future<bool> initialize() async {
    try {
      await Permission.sensors.request();
      var micStatus = await Permission.microphone.request();
      
      if (!micStatus.isGranted) {
        print('❌ Microphone permission denied');
        return false;
      }
      
      await _loadSoundModel();
      
      _audioRecorder = FlutterSoundRecorder();
      await _audioRecorder!.openRecorder();
      
      // Check proximity sensor availability
      try {
        _proximitySubscription = ProximitySensor.events.listen((int distance) {
          _proximityValue = distance;
          print('📱 Proximity: ${distance == 0 ? "NEAR (in pocket)" : "FAR (out of pocket)"}');
          _updatePocketState();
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
    
    _accelerometerSubscription = accelerometerEvents.listen((AccelerometerEvent event) {
      _currentAcceleration = sqrt(
        event.x * event.x + event.y * event.y + event.z * event.z
      );
      
      _recentAccelerations.add(_currentAcceleration);
      if (_recentAccelerations.length > _maxSamples) {
        _recentAccelerations.removeAt(0);
      }
      
      if (_currentAcceleration > _panicThreshold) {
        print('🚨 Panic detected! Acceleration: ${_currentAcceleration.toStringAsFixed(1)}');
        onPanicDetected?.call();
      }
      
      _updatePocketState();
    });
    
    _startAudioAnalysis();
  }
  
  void _updatePocketState() {
    bool wasInPocket = _isInPocket;
    
    // Combine multiple signals for pocket detection
    bool proximityNear = _proximityValue == 0;
    
    // Calculate acceleration-based detection
    if (_recentAccelerations.length < 10) return;
    
    double avgAccel = _recentAccelerations.reduce((a, b) => a + b) / _recentAccelerations.length;
    double variance = _recentAccelerations
        .map((a) => pow(a - avgAccel, 2))
        .reduce((a, b) => a + b) / _recentAccelerations.length;
    
    bool lowMovement = avgAccel < 1.5;
    bool moderateVariance = variance > 0.2 && variance < 0.8;
    bool veryLowVariance = variance < 0.1;
    
    // Proximity sensor is most reliable when available
    if (proximityNear) {
      _isInPocket = true;
    } else {
      // Fallback to acceleration-based detection
      if (lowMovement && moderateVariance) {
        _isInPocket = true;
      } else if (lowMovement && veryLowVariance) {
        _isInPocket = false;
      } else {
        _isInPocket = false;
      }
    }
    
    // Special case: device on table
    if (avgAccel < 0.3 && variance < 0.05 && !proximityNear) {
      _isInPocket = false;
    }
    
    if (wasInPocket != _isInPocket) {
      print('📱 Pocket state changed: ${_isInPocket ? 'In pocket' : 'Out of pocket'}');
      print('   Proximity: ${proximityNear ? "NEAR" : "FAR"}, Accel: ${avgAccel.toStringAsFixed(2)}, Variance: ${variance.toStringAsFixed(3)}');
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
  
  Future<File?> _recordAudioForAlert() async {
    if (_isRecordingForAlert) return null;
    _isRecordingForAlert = true;
    
    try {
      final directory = await getTemporaryDirectory();
      final filePath = '${directory.path}/alert_audio_${DateTime.now().millisecondsSinceEpoch}.m4a';
      final audioFile = File(filePath);
      
      await _audioRecorder?.stopRecorder();
      
      await _audioRecorder!.startRecorder(
        toFile: filePath,
        codec: Codec.aacMP4,
      );
      
      await Future.delayed(const Duration(seconds: 5));
      
      await _audioRecorder!.stopRecorder();
      
      _startAudioAnalysis();
      
      return audioFile;
      
    } catch (e) {
      print('❌ Failed to record audio: $e');
      return null;
    } finally {
      _isRecordingForAlert = false;
    }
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
            
            _recordAudioForAlert().then((audioFile) {
              onSoundDetected?.call(detectedSound, audioFile);
            });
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
    _proximitySubscription?.cancel();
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
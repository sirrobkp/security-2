import 'dart:async';
import 'dart:math';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:permission_handler/permission_handler.dart';
import 'dart:typed_data';
import 'package:shared_preferences/shared_preferences.dart';

class StreetModeService {
  // Sensors
  StreamSubscription<AccelerometerEvent>? _accelerometerSubscription;
  StreamSubscription<UserAccelerometerEvent>? _userAccelerometerSubscription;
  
  // Note: Light sensor might not be available on all devices
  // We'll use accelerometer for pocket detection as fallback
  
  // Audio
  FlutterSoundRecorder? _audioRecorder;
  
  // State
  double _currentAcceleration = 0.0;
  double _lightLevel = 0.0;
  bool _isInPocket = false;
  String _lastDetectedSound = '';
  
  // Thresholds
  double _panicThreshold = 15.0;
  double _screamThreshold = 0.8;
  double _gunshotThreshold = 0.9;
  double _aggressiveVoiceThreshold = 0.6;
  
  // Timer for periodic audio analysis
  Timer? _audioAnalysisTimer;
  List<double> _audioBuffer = [];
  
  // Callbacks
  Function(String soundType)? onSoundDetected;
  Function()? onPanicDetected;
  Function(bool inPocket)? onPocketStateChanged;
  
  // Getters
  double get currentAcceleration => _currentAcceleration;
  double get lightLevel => _lightLevel;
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
      
      // Load thresholds from SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      _panicThreshold = prefs.getDouble('panic_threshold') ?? 15.0;
      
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
  
  void startMonitoring() {
    print('🎯 Starting street mode monitoring...');
    
    // Start accelerometer monitoring
    _accelerometerSubscription = accelerometerEvents.listen((AccelerometerEvent event) {
      _currentAcceleration = sqrt(
        event.x * event.x + event.y * event.y + event.z * event.z
      );
      
      // Check for panic (sudden high acceleration)
      if (_currentAcceleration > _panicThreshold) {
        print('🚨 Panic detected! Acceleration: ${_currentAcceleration.toStringAsFixed(1)}');
        onPanicDetected?.call();
      }
      
      // Simple pocket detection based on movement patterns
      // When in pocket, acceleration tends to be more chaotic but lower magnitude
      bool wasInPocket = _isInPocket;
      _isInPocket = _currentAcceleration < 2.0 && _currentAcceleration > 0.5;
      
      if (wasInPocket != _isInPocket) {
        print('📱 Pocket state changed: ${_isInPocket ? 'In pocket' : 'Out of pocket'}');
        onPocketStateChanged?.call(_isInPocket);
      }
    });
    
    // Start audio analysis with DSP
    _startAudioAnalysis();
  }
  
  void _startAudioAnalysis() async {
    if (_audioRecorder == null) return;
    
    try {
      // Start recording to stream
      await _audioRecorder!.startRecorder(
        toStream: _audioStreamHandler,
        codec: Codec.pcm16, // Raw PCM for DSP analysis
        sampleRate: 16000,   // 16kHz for audio analysis
        numChannels: 1,
      );
      
      print('🎤 Audio analysis started');
      
      // Set up periodic analysis timer
      _audioAnalysisTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
        if (_audioBuffer.isNotEmpty) {
          _analyzeAudioBuffer();
        }
      });
      
    } catch (e) {
      print('❌ Failed to start audio analysis: $e');
    }
  }
  
  // Fixed: Changed parameter type to match expected StreamSink
  final StreamSink<Uint8List> _audioStreamHandler = StreamController<Uint8List>.broadcast().sink;
  
  // Fixed: Added this method to handle audio data
  void feedAudioData(Uint8List buffer) {
    // Convert bytes to float samples and add to buffer
    Float32List samples = _convertToFloat32(buffer);
    _audioBuffer.addAll(samples);
    
    // Keep buffer size manageable (last 2 seconds of audio at 16kHz = 32000 samples)
    if (_audioBuffer.length > 32000) {
      _audioBuffer = _audioBuffer.sublist(_audioBuffer.length - 32000);
    }
  }
  
  void _analyzeAudioBuffer() {
    if (_audioBuffer.isEmpty) return;
    
    try {
      // Take a window of recent audio (last 200ms = 3200 samples at 16kHz)
      int windowSize = 3200;
      List<double> window = _audioBuffer.length > windowSize 
          ? _audioBuffer.sublist(_audioBuffer.length - windowSize)
          : _audioBuffer;
      
      // Calculate RMS amplitude
      double rms = _calculateRMS(window);
      
      // Simple frequency analysis (zero-crossing rate)
      double estimatedFreq = _estimateFrequency(window);
      
      // Detect sound types based on amplitude and frequency
      _analyzeSoundTypes(rms, estimatedFreq);
      
    } catch (e) {
      print('❌ Audio analysis error: $e');
    }
  }
  
  Float32List _convertToFloat32(Uint8List bytes) {
    // Convert 16-bit PCM to float32 normalized to [-1, 1]
    final samples = Float32List(bytes.length ~/ 2);
    for (int i = 0; i < samples.length; i++) {
      int sample = bytes[i * 2] | (bytes[i * 2 + 1] << 8);
      if (sample > 32767) sample -= 65536;
      samples[i] = sample / 32768.0;
    }
    return samples;
  }
  
  double _calculateRMS(List<double> samples) {
    double sum = 0.0;
    for (var sample in samples) {
      sum += sample * sample;
    }
    return sqrt(sum / samples.length);
  }
  
  double _estimateFrequency(List<double> samples) {
    // Zero-crossing rate for frequency estimation
    int zeroCrossings = 0;
    for (int i = 1; i < samples.length; i++) {
      if (samples[i] * samples[i - 1] < 0) zeroCrossings++;
    }
    
    // Convert to frequency (Hz)
    return (zeroCrossings * 16000 / samples.length) / 2;
  }
  
  void _analyzeSoundTypes(double rms, double freq) {
    String detectedSound = '';
    
    // Gunshot: very high amplitude, broad frequency (200-2000 Hz)
    if (rms > 0.85 && freq > 200 && freq < 2000) {
      detectedSound = 'gunshot';
    }
    // Scream: very high amplitude, high frequency (800-3000 Hz)
    else if (rms > 0.75 && freq > 800) {
      detectedSound = 'scream';
    }
    // Aggressive voice: high amplitude, mid-high frequency (200-800 Hz)
    else if (rms > 0.6 && freq > 200 && freq < 800) {
      detectedSound = 'aggressive_voice';
    }
    
    if (detectedSound.isNotEmpty && detectedSound != _lastDetectedSound) {
      _lastDetectedSound = detectedSound;
      print('🔊 Sound detected: $detectedSound (RMS: ${rms.toStringAsFixed(2)}, Freq: ${freq.toStringAsFixed(0)}Hz)');
      onSoundDetected?.call(detectedSound);
    }
  }
  
  void setPanicThreshold(double threshold) {
    _panicThreshold = threshold;
    SharedPreferences.getInstance().then((prefs) {
      prefs.setDouble('panic_threshold', threshold);
    });
  }
  
  void stopMonitoring() {
    print('🛑 Stopping street mode monitoring...');
    
    _accelerometerSubscription?.cancel();
    _audioAnalysisTimer?.cancel();
    _audioRecorder?.stopRecorder();
    
    _accelerometerSubscription = null;
    _audioAnalysisTimer = null;
    _audioBuffer.clear();
  }
  
  void dispose() {
    stopMonitoring();
    _audioRecorder?.closeRecorder();
    _audioRecorder = null;
  }
}
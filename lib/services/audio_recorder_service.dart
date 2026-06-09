import 'dart:async';
import 'dart:io';
import 'package:flutter_sound/flutter_sound.dart';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';

class AudioRecorderService {
  static FlutterSoundRecorder? _recorder;
  static String? _currentRecordingPath;
  static bool _isRecording = false;
  static Timer? _recordingTimer;
  static bool _isInitialized = false;

  static Future<bool> requestMicrophonePermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  static Future<bool> initialize() async {
    if (_isInitialized) return true;
    
    try {
      _recorder = FlutterSoundRecorder();
      await _recorder!.openRecorder();
      _isInitialized = true;
      print('✅ Audio recorder initialized');
      return true;
    } catch (e) {
      print('❌ Error initializing recorder: $e');
      return false;
    }
  }

  static Future<String?> startRecording() async {
    try {
      // Check if already recording
      if (_isRecording) {
        print('⚠️ Already recording, stopping previous recording');
        await stopRecording();
      }

      // Initialize recorder if not already
      if (!_isInitialized) {
        final initialized = await initialize();
        if (!initialized) {
          print('❌ Failed to initialize recorder');
          return null;
        }
      }

      // Request microphone permission
      final hasPermission = await requestMicrophonePermission();
      if (!hasPermission) {
        print('❌ Microphone permission denied');
        return null;
      }

      // Create directory for recordings
      final directory = await getApplicationDocumentsDirectory();
      final recordingsDir = Directory('${directory.path}/sos_recordings');
      if (!await recordingsDir.exists()) {
        await recordingsDir.create();
      }

      // Generate filename with timestamp
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final filePath = '${recordingsDir.path}/sos_recording_$timestamp.aac';
      
      // Start recording
      await _recorder!.startRecorder(
        toFile: filePath,
        codec: Codec.aacADTS,
        bitRate: 128000,
        sampleRate: 44100,
        numChannels: 1,
      );
      
      _currentRecordingPath = filePath;
      _isRecording = true;
      
      print('🎙️ Audio recording started: $filePath');
      
      // Auto-stop after 30 seconds (max recording duration)
      _recordingTimer = Timer(const Duration(seconds: 30), () async {
        if (_isRecording) {
          print('⏹️ Auto-stopping recording after 30 seconds');
          await stopRecording();
        }
      });
      
      return filePath;
    } catch (e) {
      print('❌ Error starting recording: $e');
      return null;
    }
  }

  static Future<String?> stopRecording() async {
    try {
      if (!_isRecording || _recorder == null) {
        print('⚠️ No active recording to stop');
        return null;
      }

      _recordingTimer?.cancel();
      
      final path = await _recorder!.stopRecorder();
      _isRecording = false;
      
      print('🎙️ Audio recording stopped: $path');
      
      // Verify file exists and has content
      if (path != null && path.isNotEmpty) {
        final file = File(path);
        if (await file.exists()) {
          final size = await file.length();
          if (size > 0) {
            print('✅ Recording saved: ${size} bytes');
            return path;
          } else {
            print('⚠️ Recording file is empty');
            await file.delete();
            return null;
          }
        }
      }
      
      // Fallback: use the stored path
      if (_currentRecordingPath != null) {
        final file = File(_currentRecordingPath!);
        if (await file.exists()) {
          final size = await file.length();
          if (size > 0) {
            print('✅ Recording saved (from stored path): ${size} bytes');
            return _currentRecordingPath;
          }
        }
      }
      
      return null;
    } catch (e) {
      print('❌ Error stopping recording: $e');
      _isRecording = false;
      return null;
    }
  }

  static Future<void> cancelRecording() async {
    try {
      if (_isRecording && _recorder != null) {
        await _recorder!.stopRecorder();
        _isRecording = false;
        
        // Delete the recording file if it exists
        if (_currentRecordingPath != null) {
          final file = File(_currentRecordingPath!);
          if (await file.exists()) {
            await file.delete();
            print('🗑️ Recording cancelled and deleted');
          }
        }
      }
      _recordingTimer?.cancel();
      _currentRecordingPath = null;
    } catch (e) {
      print('❌ Error cancelling recording: $e');
    }
  }

  static Future<void> dispose() async {
    await cancelRecording();
    if (_recorder != null) {
      await _recorder!.closeRecorder();
      _recorder = null;
    }
    _isInitialized = false;
    print('🎙️ Audio recorder disposed');
  }

  static bool get isRecording => _isRecording;
}
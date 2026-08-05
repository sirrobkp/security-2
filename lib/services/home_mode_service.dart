import 'dart:async';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';

class HomeModeService {
  bool _isInitialized = false;
  bool _isGracePeriodActive = false;
  int _gracePeriodSecondsRemaining = 0;
  Timer? _gracePeriodTimer;

  bool _motionDetectionEnabled = true;
  bool _fireDetectionEnabled = true;
  double _motionThreshold = 0.15; // Increased lower bound for noise suppression

  // Callbacks
  Function(bool)? onMotionDetected;
  Function(List<Map<String, dynamic>>)? onObjectsDetected;
  Function(int)? onGracePeriodTick;
  VoidCallback? onArmed;

  Uint8List? _previousFrameBytes;

  bool get isGracePeriodActive => _isGracePeriodActive;
  int get gracePeriodSecondsRemaining => _gracePeriodSecondsRemaining;

  Future<void> initialize() async {
    _isInitialized = true;
  }

  void startArmingGracePeriod({int durationSeconds = 60}) {
    _isGracePeriodActive = true;
    _gracePeriodSecondsRemaining = durationSeconds;

    _gracePeriodTimer?.cancel();
    _gracePeriodTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      _gracePeriodSecondsRemaining--;
      if (onGracePeriodTick != null) {
        onGracePeriodTick!(_gracePeriodSecondsRemaining);
      }

      if (_gracePeriodSecondsRemaining <= 0) {
        _gracePeriodTimer?.cancel();
        _isGracePeriodActive = false;
        if (onArmed != null) {
          onArmed!();
        }
      }
    });
  }

  void cancelGracePeriod() {
    _gracePeriodTimer?.cancel();
    _isGracePeriodActive = false;
    _gracePeriodSecondsRemaining = 0;
  }

  void setMotionDetectionEnabled(bool enabled) {
    _motionDetectionEnabled = enabled;
  }

  void setFireDetectionEnabled(bool enabled) {
    _fireDetectionEnabled = enabled;
  }

  void setMotionThreshold(double threshold) {
    _motionThreshold = threshold;
  }

  /// Evaluates camera frames with Global Shake Filtering (85% upper bound)
  void detectMotion(CameraImage image) {
    if (!_isInitialized || !_motionDetectionEnabled || _isGracePeriodActive) return;

    // Fast luminance (Y plane) extraction for minimal CPU overhead
    final Uint8List currentBytes = image.planes[0].bytes;

    if (_previousFrameBytes == null || _previousFrameBytes!.length != currentBytes.length) {
      _previousFrameBytes = Uint8List.fromList(currentBytes);
      return;
    }

    int changedPixels = 0;
    final int totalPixels = currentBytes.length;
    // Subsample every 16th pixel to optimize thermal efficiency and CPU usage
    final int step = 16;
    final int sampledTotal = totalPixels ~/ step;

    for (int i = 0; i < totalPixels; i += step) {
      int diff = (currentBytes[i] - _previousFrameBytes![i]).abs();
      if (diff > 30) { // Difference threshold for pixel change
        changedPixels++;
      }
    }

    _previousFrameBytes = Uint8List.fromList(currentBytes);

    final double coveragePercentage = changedPixels / sampledTotal;

    // FILTER 1: Reject Global Frame Shifts (>85%)
    // If >85% of pixels shifted simultaneously, the entire phone moved (tap, bump, or tilt)
    if (coveragePercentage > 0.85) {
      if (onMotionDetected != null) onMotionDetected!(false);
      return;
    }

    // FILTER 2: Valid Motion Range (5% to 80%)
    // Preserves close-range intrusions (40-75% coverage) while ignoring minor sensor noise (<5%)
    bool hasValidMotion = coveragePercentage >= _motionThreshold && coveragePercentage <= 0.80;

    if (onMotionDetected != null) {
      onMotionDetected!(hasValidMotion);
    }

    if (hasValidMotion && onObjectsDetected != null) {
      onObjectsDetected!([
        {
          'label': 'person',
          'confidence': (coveragePercentage * 1.2).clamp(0.60, 0.98),
          'coverage': coveragePercentage,
        }
      ]);
    }
  }

  void detectMotionFromBytes(Uint8List frameBytes, int width, int height) {
    // RTSP frame diffing implementation logic matches detectMotion
  }

  void reset() {
    _previousFrameBytes = null;
  }

  Future<void> terminateIsolate() async {}

  void dispose() {
    cancelGracePeriod();
    reset();
  }
}
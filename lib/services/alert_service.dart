import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:path_provider/path_provider.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import 'twilio_whatsapp_service.dart';
import 'location_service.dart';
import 'alert_storage_service.dart';

class AlertService {
  final AudioPlayer _audioPlayer = AudioPlayer();

  // Permanent local storage for alert history (shared singleton).
  final AlertStorageService _storage = AlertStorageService();
  bool _isPlayingAlarm = false;
  Timer? _alarmTimer;
  
  // Callbacks
  Function(Alert)? onAlertCreated;
  
  // Twilio service is created directly with hardcoded credentials
  final TwilioWhatsAppService _twilioService = TwilioWhatsAppService();
  
  Future<String?> _saveSnapshotImage(Uint8List snapshotBytes, String alertType) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final alertsDir = Directory('${directory.path}/alerts');
      if (!await alertsDir.exists()) {
        await alertsDir.create();
      }
      
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = '${alertType}_$timestamp.jpg';
      final filePath = '${alertsDir.path}/$fileName';
      
      final file = File(filePath);
      await file.writeAsBytes(snapshotBytes);
      
      print('📸 Snapshot saved to: $filePath');
      return filePath;
    } catch (e) {
      print('❌ Failed to save snapshot: $e');
      return null;
    }
  }
  
  Future<void> triggerAlert({
    required String type,
    required int confidence,
    required List<PhoneNumber> phoneNumbers,
    Uint8List? snapshot,
    File? audioFile,
    bool playSound = true,
    bool sendWhatsApp = true,
    Position? location,
    String? address,
  }) async {
    // Save snapshot image to local storage if it's a camera detection
    String? savedImagePath;
    if (snapshot != null && (type == 'intrusion' || type == 'fire' || type == 'weapon')) {
      savedImagePath = await _saveSnapshotImage(snapshot, type);
    }
    
    final alert = Alert(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: type,
      confidence: confidence,
      timestamp: DateTime.now(),
      imagePath: savedImagePath,
    );
    
    // Start saving to permanent local storage immediately. It is not awaited
    // here so a slow disk can never delay the alarm; it is awaited at the end
    // of this method so the alert is on disk before triggerAlert returns.
    final persistFuture = _persistAlert(alert);

    // Callback for UI
    onAlertCreated?.call(alert);
    
    // Play sound alarm
    if (playSound) {
      await _playAlarmSound();
    }
    
    // Send WhatsApp alerts via Twilio
    if (sendWhatsApp && phoneNumbers.isNotEmpty) {
      await _sendWhatsAppAlerts(alert, phoneNumbers, snapshot, audioFile, location, address);
    }

    await persistFuture;
  }

  /// Never throws: a storage problem must not stop the alarm or WhatsApp.
  Future<void> _persistAlert(Alert alert) async {
    try {
      await _storage.add(alert);
    } catch (e) {
      print('❌ Failed to save alert to local storage: $e');
    }
  }
  
  Future<void> _sendWhatsAppAlerts(
    Alert alert,
    List<PhoneNumber> phoneNumbers,
    Uint8List? snapshot,
    File? audioFile,
    Position? location,
    String? address,
  ) async {
    print('📱 Sending WhatsApp alerts to ${phoneNumbers.length} recipients...');
    
    // Create message based on alert type
    final message = _twilioService.createAlertMessage(
      type: alert.type,
      confidence: alert.confidence,
      timestamp: alert.timestamp,
      address: address,
      latitude: location?.latitude,
      longitude: location?.longitude,
    );
    
    // Send to all emergency contacts
    for (final phone in phoneNumbers) {
      final success = await _twilioService.sendAlert(
        toNumber: phone.number,
        message: message,
        snapshotImage: snapshot,
        audioFile: audioFile,
      );
      
      if (success) {
        print('✅ Alert sent to ${phone.name} (${phone.number})');
      } else {
        print('❌ Failed to send alert to ${phone.name}');
      }
      
      // Small delay between sends to avoid rate limiting
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }
  
  Future<void> forcePlayAlarm() async {
    if (_isPlayingAlarm) {
      await _audioPlayer.stop();
    }
    await _playAlarmSound();
  }
  
  Future<void> playAlarm() async {
    if (!_isPlayingAlarm) {
      await _playAlarmSound();
    }
  }
  
  Future<void> _playAlarmSound() async {
    if (_isPlayingAlarm) return;
    
    try {
      _isPlayingAlarm = true;
      
      // Play alarm sound in a loop
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.play(AssetSource('sounds/alarm.wav'));
      
      // Auto-stop after 30 seconds
      _alarmTimer = Timer(const Duration(seconds: 30), () {
        stopAlarm();
      });
      
    } catch (e) {
      print('❌ Error playing alarm: $e');
      _isPlayingAlarm = false;
    }
  }
  
  Future<void> stopAlarm() async {
    await _audioPlayer.stop();
    _alarmTimer?.cancel();
    _isPlayingAlarm = false;
  }
  
  void dispose() {
    stopAlarm();
    _audioPlayer.dispose();
    _alarmTimer?.cancel();
  }
}
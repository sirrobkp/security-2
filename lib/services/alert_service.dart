import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import 'twilio_whatsapp_service.dart';
import 'location_service.dart';

class AlertService {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlayingAlarm = false;
  Timer? _alarmTimer;
  
  // Callbacks
  Function(Alert)? onAlertCreated;
  
  // Twilio service is created directly with hardcoded credentials
  final TwilioWhatsAppService _twilioService = TwilioWhatsAppService();
  
  Future<void> triggerAlert({
    required String type,
    required int confidence,
    required List<PhoneNumber> phoneNumbers,
    Uint8List? snapshot,
    File? audioFile,
    bool playSound = true,
    Position? location,
    String? address,
  }) async {
    final alert = Alert(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      type: type,
      confidence: confidence,
      timestamp: DateTime.now(),
    );
    
    // Callback for UI
    onAlertCreated?.call(alert);
    
    // Play sound alarm
    if (playSound) {
      await _playAlarmSound();
    }
    
    // Send WhatsApp alerts via Twilio (always on, no initialization needed)
    if (phoneNumbers.isNotEmpty) {
      await _sendWhatsAppAlerts(alert, phoneNumbers, snapshot, audioFile, location, address);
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
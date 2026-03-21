import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import 'twilio_whatsapp_service.dart';

class AlertService {
  final AudioPlayer _audioPlayer = AudioPlayer();
  bool _isPlayingAlarm = false;
  Timer? _alarmTimer;
  
  // Callbacks
  Function(Alert)? onAlertCreated;
  
  TwilioWhatsAppService? _twilioService;
  
  void initializeTwilio({
    required String accountSid,
    required String authToken,
    required String fromNumber,
  }) {
    _twilioService = TwilioWhatsAppService(
      accountSid: accountSid,
      authToken: authToken,
      fromWhatsAppNumber: fromNumber,
    );
  }
  
  Future<void> triggerAlert({
    required String type,
    required int confidence,
    required List<PhoneNumber> phoneNumbers,
    Uint8List? snapshot,
    File? audioFile,
    bool playSound = true,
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
    
    // Send WhatsApp alerts
    if (_twilioService != null && phoneNumbers.isNotEmpty) {
      await _sendWhatsAppAlerts(alert, phoneNumbers, snapshot, audioFile);
    }
  }
  
  Future<void> _playAlarmSound() async {
    if (_isPlayingAlarm) return;
    
    try {
      _isPlayingAlarm = true;
      
      // Play alarm sound in a loop
      await _audioPlayer.setReleaseMode(ReleaseMode.loop);
      await _audioPlayer.play(AssetSource('sounds/alarm.mp3'));
      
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
  
  Future<void> _sendWhatsAppAlerts(
    Alert alert,
    List<PhoneNumber> phoneNumbers,
    Uint8List? snapshot,
    File? audioFile,
  ) async {
    if (_twilioService == null) return;
    
    final primaryNumbers = phoneNumbers.where((p) => p.isPrimary).toList();
    
    for (final phone in primaryNumbers) {
      final message = _twilioService!.createAlertMessage(
        type: alert.type,
        confidence: alert.confidence,
        timestamp: alert.timestamp,
      );
      
      await _twilioService!.sendAlert(
        toNumber: 'whatsapp:${phone.number}',
        message: message,
        snapshotImage: snapshot,
        audioFile: audioFile,
      );
      
      // Small delay between sends
      await Future.delayed(const Duration(milliseconds: 500));
    }
  }
  
  void dispose() {
    stopAlarm();
    _audioPlayer.dispose();
    _alarmTimer?.cancel();
  }
}
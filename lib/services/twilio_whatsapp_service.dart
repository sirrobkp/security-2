import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:path_provider/path_provider.dart';

class TwilioWhatsAppService {
  // Hardcoded credentials
  static const String accountSid = 'AC40019a7a99e51207d9880043d94c7473';
  static const String authToken = '16db7399a9aeee0792f8debc1135fa3f';
  static const String fromWhatsAppNumber = 'whatsapp:+14155238886'; // Twilio sandbox number
  
  // Firebase Storage
  final FirebaseStorage _storage = FirebaseStorage.instance;
  
  TwilioWhatsAppService();
  
  /// Send alert via Twilio WhatsApp with optional media
  Future<bool> sendAlert({
    required String toNumber,
    required String message,
    Uint8List? snapshotImage,
    File? audioFile,
  }) async {
    try {
      // Format phone number - remove spaces, dashes, and ensure it starts with whatsapp:
      String formattedNumber = toNumber.trim();
      if (!formattedNumber.startsWith('whatsapp:')) {
        // Remove any non-digit characters except +
        formattedNumber = formattedNumber.replaceAll(RegExp(r'[^\d+]'), '');
        formattedNumber = 'whatsapp:$formattedNumber';
      }
      
      print('📱 Sending WhatsApp alert to: $formattedNumber');
      
      List<String> mediaUrls = [];
      
      // Upload snapshot image to Firebase Storage if provided
      if (snapshotImage != null && snapshotImage.isNotEmpty) {
        final imageUrl = await _uploadToFirebase(snapshotImage, 'jpg');
        if (imageUrl != null) {
          mediaUrls.add(imageUrl);
          print('📸 Image uploaded to Firebase: $imageUrl');
        }
      }
      
      // Upload audio file to Firebase Storage if provided
      if (audioFile != null && await audioFile.exists()) {
        final audioUrl = await _uploadFileToFirebase(audioFile);
        if (audioUrl != null) {
          mediaUrls.add(audioUrl);
          print('🎵 Audio uploaded to Firebase: $audioUrl');
        }
      }
      
      // Send message via Twilio
      if (mediaUrls.isNotEmpty) {
        return await _sendWhatsAppMedia(formattedNumber, message, mediaUrls);
      } else {
        return await _sendWhatsAppText(formattedNumber, message);
      }
      
    } catch (e) {
      print('❌ Twilio WhatsApp error: $e');
      return false;
    }
  }
  
  /// Upload image bytes to Firebase Storage
  Future<String?> _uploadToFirebase(Uint8List bytes, String extension) async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'alert_$timestamp.$extension';
      final ref = _storage.ref().child('alerts/$fileName');
      
      // Upload bytes
      await ref.putData(bytes);
      
      // Get download URL
      final downloadUrl = await ref.getDownloadURL();
      return downloadUrl;
      
    } catch (e) {
      print('❌ Firebase upload error: $e');
      return null;
    }
  }
  
  /// Upload audio file to Firebase Storage
  Future<String?> _uploadFileToFirebase(File audioFile) async {
    try {
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final fileName = 'sos_audio_$timestamp.m4a';
      final ref = _storage.ref().child('sos_recordings/$fileName');
      
      // Upload file
      await ref.putFile(audioFile);
      
      // Get download URL
      final downloadUrl = await ref.getDownloadURL();
      return downloadUrl;
      
    } catch (e) {
      print('❌ Firebase audio upload error: $e');
      return null;
    }
  }
  
  /// Send text-only WhatsApp message
  Future<bool> _sendWhatsAppText(String toNumber, String message) async {
    final uri = Uri.parse(
      'https://api.twilio.com/2010-04-01/Accounts/$accountSid/Messages.json'
    );
    
    final auth = base64Encode(utf8.encode('$accountSid:$authToken'));
    
    try {
      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'Basic $auth',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'To': toNumber,
          'From': fromWhatsAppNumber,
          'Body': message,
        },
      );
      
      if (response.statusCode == 201) {
        print('✅ WhatsApp alert sent to $toNumber');
        return true;
      } else {
        print('❌ Twilio error: ${response.statusCode} - ${response.body}');
        return false;
      }
    } catch (e) {
      print('❌ Network error: $e');
      return false;
    }
  }
  
  /// Send WhatsApp message with media
  Future<bool> _sendWhatsAppMedia(String toNumber, String message, List<String> mediaUrls) async {
    final uri = Uri.parse(
      'https://api.twilio.com/2010-04-01/Accounts/$accountSid/Messages.json'
    );
    
    final auth = base64Encode(utf8.encode('$accountSid:$authToken'));
    
    try {
      final response = await http.post(
        uri,
        headers: {
          'Authorization': 'Basic $auth',
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'To': toNumber,
          'From': fromWhatsAppNumber,
          'Body': message,
          'MediaUrl': mediaUrls,
        },
      );
      
      if (response.statusCode == 201) {
        print('✅ WhatsApp alert with ${mediaUrls.length} media files sent to $toNumber');
        return true;
      } else {
        print('❌ Twilio media error: ${response.statusCode} - ${response.body}');
        return false;
      }
    } catch (e) {
      print('❌ Network error: $e');
      return false;
    }
  }
  
  /// Create alert message for different threat types
  String createAlertMessage({
    required String type,
    required int confidence,
    required DateTime timestamp,
    String? address,
    double? latitude,
    double? longitude,
  }) {
    final typeEmoji = _getAlertEmoji(type);
    final typeTitle = _getAlertTitle(type);
    
    // Special SOS message
    if (type == 'sos') {
      String locationText = '';
      if (latitude != null && longitude != null) {
        locationText = '''
📍 *EXACT LOCATION*
━━━━━━━━━━━━━━━━━
🗺️ Address: ${address ?? 'Getting address...'}
📍 Coordinates: ${latitude.toStringAsFixed(6)}, ${longitude.toStringAsFixed(6)}
🔗 Live Location: https://www.google.com/maps/search/?api=1&query=$latitude,$longitude

⚠️ This person needs immediate help at this location!
''';
      } else {
        locationText = '''
⚠️ *LOCATION UNAVAILABLE*
━━━━━━━━━━━━━━━━━
Unable to get exact location. Please contact the user immediately!
''';
      }
      
      return '''
$typeEmoji 🚨 *EMERGENCY SOS ALERT* 🚨 $typeEmoji

*SOS TRIGGERED - URGENT HELP NEEDED*
━━━━━━━━━━━━━━━━━━━━━━━━━━
⏰ Time: ${_formatDateTime(timestamp)}
🎯 Confidence: $confidence%
${locationText}
━━━━━━━━━━━━━━━━━━━━━━━━━━

‼️ IMMEDIATE ACTION REQUIRED ‼️
• User has manually triggered SOS
• Press volume button 3 times to trigger
• Call emergency services immediately

*PLEASE CONTACT THE USER RIGHT NOW!*

Powered by SecureVision AI - Emergency Alert System
''';
    }
    
    // Regular security alerts
    return '''
$typeEmoji *SECURITY ALERT* $typeEmoji

*$typeTitle DETECTED*
━━━━━━━━━━━━━━━━━
📊 Confidence: $confidence%
⏰ Time: ${_formatDateTime(timestamp)}
📍 Location: Security Camera
━━━━━━━━━━━━━━━━━

⚠️ IMMEDIATE ATTENTION REQUIRED

Powered by SecureVision AI
''';
  }
  
  String _getAlertEmoji(String type) {
    switch (type) {
      case 'weapon':
        return '🔴';
      case 'fire':
        return '🔥';
      case 'intrusion':
        return '🚨';
      case 'sos':
        return '🆘';
      case 'theft':
        return '👤';
      default:
        return '⚠️';
    }
  }
  
  String _getAlertTitle(String type) {
    switch (type) {
      case 'weapon':
        return 'WEAPON';
      case 'fire':
        return 'FIRE';
      case 'intrusion':
        return 'INTRUSION';
      case 'sos':
        return 'SOS';
      case 'theft':
        return 'THEFT';
      default:
        return 'THREAT';
    }
  }
  
  String _formatDateTime(DateTime timestamp) {
    return '${timestamp.day}/${timestamp.month}/${timestamp.year} '
           '${timestamp.hour.toString().padLeft(2, '0')}:'
           '${timestamp.minute.toString().padLeft(2, '0')}:'
           '${timestamp.second.toString().padLeft(2, '0')}';
  }
  
  /// Test if Twilio credentials are valid
  Future<bool> testCredentials() async {
    final uri = Uri.parse(
      'https://api.twilio.com/2010-04-01/Accounts/$accountSid'
    );
    
    final auth = base64Encode(utf8.encode('$accountSid:$authToken'));
    
    try {
      final response = await http.get(
        uri,
        headers: {'Authorization': 'Basic $auth'},
      );
      
      return response.statusCode == 200;
    } catch (e) {
      return false;
    }
  }
}
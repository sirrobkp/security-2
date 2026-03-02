import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class TwilioWhatsAppService {
  final String accountSid;
  final String authToken;
  final String fromWhatsAppNumber; // Format: 'whatsapp:+14155238886'
  
  TwilioWhatsAppService({
    required this.accountSid,
    required this.authToken,
    required this.fromWhatsAppNumber,
  });
  
  Future<bool> sendAlert({
    required String toNumber, // Format: 'whatsapp:+1234567890'
    required String message,
    Uint8List? snapshotImage,
  }) async {
    try {
      String mediaUrl = '';
      
      // If there's a snapshot, upload it first
      if (snapshotImage != null) {
        mediaUrl = await _uploadImage(snapshotImage);
        if (mediaUrl.isEmpty) {
          print('❌ Failed to upload image');
          // Continue with text-only message
        }
      }
      
      if (mediaUrl.isNotEmpty) {
        // Send with media
        return await _sendWhatsAppMedia(toNumber, message, mediaUrl);
      } else {
        // Send text only
        return await _sendWhatsAppText(toNumber, message);
      }
      
    } catch (e) {
      print('❌ Twilio WhatsApp error: $e');
      return false;
    }
  }
  
  Future<String> _uploadImage(Uint8List imageBytes) async {
    try {
      // Using a free image hosting service (replace with your preferred service)
      // This is a placeholder - you'll need to implement actual image hosting
      // Options: Imgur, Cloudinary, your own server, etc.
      
      // For now, return empty string (will send text only)
      return '';
      
    } catch (e) {
      print('❌ Image upload error: $e');
      return '';
    }
  }
  
  Future<bool> _sendWhatsAppText(String toNumber, String message) async {
    final uri = Uri.parse(
      'https://api.twilio.com/2010-04-01/Accounts/$accountSid/Messages.json'
    );
    
    // Create basic auth header
    String basicAuth = 'Basic ${base64Encode(utf8.encode('$accountSid:$authToken'))}';
    
    try {
      final response = await http.post(
        uri,
        headers: {
          'Authorization': basicAuth,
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
  
  Future<bool> _sendWhatsAppMedia(String toNumber, String message, String mediaUrl) async {
    final uri = Uri.parse(
      'https://api.twilio.com/2010-04-01/Accounts/$accountSid/Messages.json'
    );
    
    String basicAuth = 'Basic ${base64Encode(utf8.encode('$accountSid:$authToken'))}';
    
    try {
      final response = await http.post(
        uri,
        headers: {
          'Authorization': basicAuth,
          'Content-Type': 'application/x-www-form-urlencoded',
        },
        body: {
          'To': toNumber,
          'From': fromWhatsAppNumber,
          'Body': message,
          'MediaUrl': mediaUrl,
        },
      );
      
      if (response.statusCode == 201) {
        print('✅ WhatsApp alert with image sent to $toNumber');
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
  
  // Helper to create alert message
  String createAlertMessage({
    required String type,
    required int confidence,
    required DateTime timestamp,
    String? location,
  }) {
    String typeEmoji;
    switch (type) {
      case 'intrusion':
        typeEmoji = '🚨';
        break;
      case 'fire':
        typeEmoji = '🔥';
        break;
      case 'weapon':
        typeEmoji = '🔪';
        break;
      case 'scream':
        typeEmoji = '😱';
        break;
      case 'gunshot':
        typeEmoji = '🔫';
        break;
      default:
        typeEmoji = '⚠️';
    }
    
    return '''
$typeEmoji *SECURITY ALERT* $typeEmoji

Type: ${type.toUpperCase()}
Confidence: $confidence%
Time: ${_formatTimestamp(timestamp)}
${location != null ? 'Location: $location' : ''}

Please check immediately!''';
  }
  
  String _formatTimestamp(DateTime timestamp) {
    return '${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}:${timestamp.second.toString().padLeft(2, '0')}';
  }
}
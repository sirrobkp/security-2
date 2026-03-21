import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

class TwilioWhatsAppService {
  final String accountSid;
  final String authToken;
  final String fromWhatsAppNumber;

  TwilioWhatsAppService({
    required this.accountSid,
    required this.authToken,
    required this.fromWhatsAppNumber,
  });
  
  Future<bool> sendAlert({
    required String toNumber,
    required String message,
    Uint8List? snapshotImage,
    File? audioFile,
  }) async {
    try {
      List<String> mediaUrls = [];
      
      // Upload snapshot image if provided
      if (snapshotImage != null) {
        final imageUrl = await _uploadImage(snapshotImage);
        if (imageUrl.isNotEmpty) {
          mediaUrls.add(imageUrl);
        }
      }
      
      // Upload audio file if provided
      if (audioFile != null) {
        final audioUrl = await _uploadAudio(audioFile);
        if (audioUrl.isNotEmpty) {
          mediaUrls.add(audioUrl);
        }
      }
      
      if (mediaUrls.isNotEmpty) {
        return await _sendWhatsAppMedia(toNumber, message, mediaUrls);
      } else {
        return await _sendWhatsAppText(toNumber, message);
      }
      
    } catch (e) {
      print('❌ Twilio WhatsApp error: $e');
      return false;
    }
  }
  
  Future<String> _uploadImage(Uint8List imageBytes) async {
    try {
      // Using a free image hosting service
      // Replace with your preferred service (Imgur, Cloudinary, etc.)
      return '';
    } catch (e) {
      print('❌ Image upload error: $e');
      return '';
    }
  }
  
  Future<String> _uploadAudio(File audioFile) async {
    try {
      // Using a free audio hosting service
      // Replace with your preferred service
      return '';
    } catch (e) {
      print('❌ Audio upload error: $e');
      return '';
    }
  }
  
  Future<bool> _sendWhatsAppText(String toNumber, String message) async {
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
  
  Future<bool> _sendWhatsAppMedia(String toNumber, String message, List<String> mediaUrls) async {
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
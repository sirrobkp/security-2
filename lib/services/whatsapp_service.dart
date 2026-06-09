import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';
import 'dart:typed_data';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/alert.dart';
import '../models/phone_number.dart';
import 'location_service.dart'; // Add this import

class WhatsAppService {
  static Future<bool> sendAlert({
    required Alert alert,
    required List<PhoneNumber> recipients,
    Uint8List? snapshot,
  }) async {
    try {
      print('📱 Sending WhatsApp alerts to ${recipients.length} recipients...');

      // Get location for SOS alerts
      Position? location;
      String locationUrl = '';
      String address = '';

      if (alert.type == 'sos') {
        print('🆘 SOS Alert - Getting location...');
        location = await LocationService.getCurrentLocation();
        
        if (location != null) {
          locationUrl = LocationService.getGoogleMapsUrl(location.latitude, location.longitude);
          address = await LocationService.getAddressFromLatLng(location);
          print('📍 Location URL: $locationUrl');
          print('📍 Address: $address');
        } else {
          print('⚠️ Could not get location for SOS alert');
        }
      }

      // Save snapshot to temporary file
      String? imagePath;
      if (snapshot != null) {
        imagePath = await _saveSnapshot(snapshot, alert);
      }

      bool allSent = true;

      for (var recipient in recipients) {
        final success = await _sendToRecipient(
          recipient: recipient,
          alert: alert,
          imagePath: imagePath,
          location: location,
          locationUrl: locationUrl,
          address: address,
        );
        
        if (!success) allSent = false;
      }

      return allSent;
    } catch (e) {
      print('❌ WhatsApp send error: $e');
      return false;
    }
  }

  static Future<String?> _saveSnapshot(Uint8List snapshot, Alert alert) async {
    try {
      final directory = await getTemporaryDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final filePath = '${directory.path}/threat_${alert.type}_$timestamp.jpg';
      
      final file = File(filePath);
      await file.writeAsBytes(snapshot);
      
      print('💾 Snapshot saved: $filePath');
      return filePath;
    } catch (e) {
      print('❌ Failed to save snapshot: $e');
      return null;
    }
  }

  static Future<bool> _sendToRecipient({
    required PhoneNumber recipient,
    required Alert alert,
    String? imagePath,
    Position? location,
    String? locationUrl,
    String? address,
  }) async {
    try {
      // Format phone number (remove spaces, dashes, etc.)
      String formattedNumber = recipient.number.replaceAll(RegExp(r'[^\d+]'), '');
      
      // Create alert message with location for SOS
      String message = _createAlertMessage(
        alert, 
        location: location,
        locationUrl: locationUrl,
        address: address,
      );

      // Try WhatsApp Business API format
      final whatsappUrl = 'whatsapp://send?phone=$formattedNumber&text=${Uri.encodeComponent(message)}';
      
      if (await canLaunchUrl(Uri.parse(whatsappUrl))) {
        print('✅ Sending to ${recipient.name} ($formattedNumber)');
        await launchUrl(
          Uri.parse(whatsappUrl),
          mode: LaunchMode.externalApplication,
        );
        
        // Wait a bit before sending image if available
        if (imagePath != null) {
          await Future.delayed(const Duration(seconds: 2));
          await _shareImage(imagePath, recipient);
        }
        
        return true;
      } else {
        // Try alternative format
        final altUrl = 'https://wa.me/$formattedNumber?text=${Uri.encodeComponent(message)}';
        
        if (await canLaunchUrl(Uri.parse(altUrl))) {
          await launchUrl(Uri.parse(altUrl));
          
          if (imagePath != null) {
            await Future.delayed(const Duration(seconds: 2));
            await _shareImage(imagePath, recipient);
          }
          
          return true;
        }
      }

      print('⚠️ WhatsApp not available for ${recipient.name}');
      return false;
    } catch (e) {
      print('❌ Error sending to ${recipient.name}: $e');
      return false;
    }
  }

  static Future<void> _shareImage(String imagePath, PhoneNumber recipient) async {
    try {
      await Share.shareXFiles(
        [XFile(imagePath)],
        text: '🚨 Security Alert - Snapshot',
      );
    } catch (e) {
      print('❌ Failed to share image: $e');
    }
  }

  static String _createAlertMessage(
    Alert alert, {
    Position? location,
    String? locationUrl,
    String? address,
  }) {
    final emoji = _getAlertEmoji(alert.type);
    final typeTitle = _getAlertTitle(alert.type);
    
    // SOS Alert - Special message with location
    if (alert.type == 'sos') {
      String locationText = '';
      if (location != null && locationUrl != null) {
        locationText = '''
📍 *EXACT LOCATION*
━━━━━━━━━━━━━━━━━
🗺️ Address: ${address ?? 'Getting address...'}
📍 Coordinates: ${location.latitude.toStringAsFixed(6)}, ${location.longitude.toStringAsFixed(6)}
🔗 Live Location: $locationUrl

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
$emoji 🚨 *EMERGENCY SOS ALERT* 🚨 $emoji

*SOS TRIGGERED - URGENT HELP NEEDED*
━━━━━━━━━━━━━━━━━━━━━━━━━━
⏰ Time: ${_formatTime(alert.timestamp)}
🎯 Confidence: ${alert.confidence}%
${locationText}
━━━━━━━━━━━━━━━━━━━━━━━━━━

‼️ IMMEDIATE ACTION REQUIRED ‼️
• User has manually triggered SOS
• Press volume button 3 times to trigger
• Call emergency services immediately
• Share this location with authorities

*PLEASE CONTACT THE USER RIGHT NOW!*

Powered by SecureVision AI - Emergency Alert System
    ''';
    }
    
    // Regular security alerts
    return '''
$emoji *SECURITY ALERT* $emoji

*$typeTitle DETECTED*
━━━━━━━━━━━━━━━━━
📊 Confidence: ${alert.confidence}%
⏰ Time: ${_formatTime(alert.timestamp)}
📍 Location: Security Camera
━━━━━━━━━━━━━━━━━

⚠️ IMMEDIATE ATTENTION REQUIRED

Powered by SecureVision AI
    ''';
  }

  static String _getAlertEmoji(String type) {
    switch (type) {
      case 'weapon':
        return '🔴';
      case 'fire':
        return '🔥';
      case 'intrusion':
        return '🚨';
      case 'sos':
        return '🆘';
      default:
        return '⚠️';
    }
  }

  static String _getAlertTitle(String type) {
    switch (type) {
      case 'weapon':
        return 'WEAPON';
      case 'fire':
        return 'FIRE';
      case 'intrusion':
        return 'INTRUSION';
      case 'sos':
        return 'SOS';
      default:
        return 'THREAT';
    }
  }

  static String _formatTime(DateTime timestamp) {
    return '${timestamp.day}/${timestamp.month}/${timestamp.year} '
           '${timestamp.hour.toString().padLeft(2, '0')}:'
           '${timestamp.minute.toString().padLeft(2, '0')}:'
           '${timestamp.second.toString().padLeft(2, '0')}';
  }

  static Future<bool> isWhatsAppInstalled() async {
    const url = 'whatsapp://send?phone=';
    return await canLaunchUrl(Uri.parse(url));
  }
}
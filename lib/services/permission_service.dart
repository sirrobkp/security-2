import 'package:permission_handler/permission_handler.dart';
import 'package:flutter/material.dart';

class PermissionService {
  static Future<bool> requestCameraPermission() async {
    print('📷 Requesting camera permission...');
    
    final status = await Permission.camera.request();
    print('📷 Camera permission status: $status');
    
    if (status.isGranted) {
      print('✅ Camera permission granted');
      return true;
    } else if (status.isDenied) {
      print('⚠️ Camera permission denied');
      return false;
    } else if (status.isPermanentlyDenied) {
      print('❌ Camera permission permanently denied');
      // Show dialog to open app settings
      return false;
    }
    
    return false;
  }
  
  static Future<bool> requestMicrophonePermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }
  
  static Future<bool> requestAllPermissions() async {
    final cameraGranted = await requestCameraPermission();
    final micGranted = await requestMicrophonePermission();
    
    return cameraGranted && micGranted;
  }
  
  static Future<void> showPermissionDeniedDialog(BuildContext context) async {
    return showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1f2937),
        title: const Text(
          'Camera Permission Required',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'This app needs camera access to monitor your security cameras. '
          'Please enable camera permission in settings to use this feature.',
          style: TextStyle(color: Colors.white.withOpacity(0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF9ca3af)),
            ),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(context);
              openAppSettings();
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF3b82f6),
            ),
            child: const Text('Open Settings'),
          ),
        ],
      ),
    );
  }
}
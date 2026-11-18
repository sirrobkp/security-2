import 'dart:io';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:securevision_flutter/image_viewer.dart';
import '../models/alert.dart';

/// Logical size (px) of the square snapshot thumbnail. Used both for the box
/// and to decide how large the image needs to be decoded.
const double _kThumbnailSize = 60;

class AlertHistoryItem extends StatelessWidget {
  final Alert alert;
  const AlertHistoryItem({super.key, required this.alert});

  @override
  Widget build(BuildContext context) {
    final config = _getAlertConfig();
    final isCameraDetection = alert.isCameraDetection;
    final hasImage = alert.imagePath != null && File(alert.imagePath!).existsSync();

    // Decode the snapshot at thumbnail size instead of full resolution. The
    // box is square and the image is cropped with BoxFit.cover, so for a
    // landscape photo it is the HEIGHT that must reach the box size. Decoding
    // at 2x the box width keeps the thumbnail sharp for landscape images up to
    // 2:1 (and any portrait ones), while still using a small fraction of the
    // memory of a full-size decode. The fullscreen ImageViewer is unaffected
    // and still loads the original.
    final devicePixelRatio = MediaQuery.of(context).devicePixelRatio;
    final thumbnailDecodeWidth = (_kThumbnailSize * 2 * devicePixelRatio).round();

    return GestureDetector(
      onTap: () {
        // If it's a camera detection with an image, show the fullscreen image
        if (isCameraDetection && hasImage) {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => ImageViewer(
                imagePath: alert.imagePath!,
                title: _getAlertTitle(alert.type),
              ),
            ),
          );
        }
      },
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: (config['bgColor'] as Color).withOpacity(0.1),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: (config['borderColor'] as Color).withOpacity(0.2),
          ),
        ),
        child: Row(
          children: [
            // Thumbnail Image (only for camera detections)
            if (isCameraDetection)
              Container(
                width: _kThumbnailSize,
                height: _kThumbnailSize,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  color: Colors.grey[900],
                  border: Border.all(
                    color: (config['borderColor'] as Color).withOpacity(0.3),
                  ),
                ),
                child: hasImage
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.file(
                          File(alert.imagePath!),
                          fit: BoxFit.cover,
                          cacheWidth: thumbnailDecodeWidth,
                          errorBuilder: (context, error, stackTrace) {
                            return _buildPlaceholderIcon(config);
                          },
                        ),
                      )
                    : _buildPlaceholderIcon(config),
              ),
            // Alert Icon (for non-camera alerts)
            if (!isCameraDetection)
              Container(
                padding: const EdgeInsets.all(10),
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: config['colors'] as List<Color>,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  config['icon'] as IconData,
                  color: Colors.white,
                  size: 20,
                ),
              ),
            // Alert Details
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _getAlertTitle(alert.type),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: (config['borderColor'] as Color).withOpacity(0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          '${alert.confidence}%',
                          style: TextStyle(
                            color: config['borderColor'] as Color,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _formatTime(alert.timestamp),
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 11,
                    ),
                  ),
                  if (isCameraDetection && hasImage)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Tap to view image',
                        style: TextStyle(
                          color: (config['borderColor'] as Color).withOpacity(0.7),
                          fontSize: 10,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            // Arrow indicator for camera detections
            if (isCameraDetection && hasImage)
              Icon(
                Icons.chevron_right,
                color: Colors.white.withOpacity(0.3),
                size: 20,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildPlaceholderIcon(Map<String, dynamic> config) {
    return Center(
      child: Icon(
        config['icon'] as IconData,
        color: Colors.white.withOpacity(0.3),
        size: 24,
      ),
    );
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
        return 'ALERT';
    }
  }

  String _formatTime(DateTime timestamp) {
    final now = DateTime.now();
    final difference = now.difference(timestamp);
    
    if (difference.inSeconds < 60) {
      return '${difference.inSeconds} seconds ago';
    } else if (difference.inMinutes < 60) {
      return '${difference.inMinutes} minutes ago';
    } else if (difference.inHours < 24) {
      return '${difference.inHours} hours ago';
    } else {
      return '${timestamp.day}/${timestamp.month}/${timestamp.year} ${timestamp.hour.toString().padLeft(2, '0')}:${timestamp.minute.toString().padLeft(2, '0')}';
    }
  }

  Map<String, dynamic> _getAlertConfig() {
    switch (alert.type) {
      case 'intrusion':
        return {
          'bgColor': const Color(0xFFef4444),
          'borderColor': const Color(0xFFef4444),
          'colors': [const Color(0xFFef4444), const Color(0xFFdc2626)],
          'icon': Icons.person,
        };
      case 'fire':
        return {
          'bgColor': const Color(0xFFf97316),
          'borderColor': const Color(0xFFf97316),
          'colors': [const Color(0xFFf97316), const Color(0xFFea580c)],
          'icon': Icons.local_fire_department,
        };
      case 'weapon':
        return {
          'bgColor': const Color(0xFFa855f7),
          'borderColor': const Color(0xFFa855f7),
          'colors': [const Color(0xFFa855f7), const Color(0xFF9333ea)],
          'icon': Icons.gavel,
        };
      case 'sos':
        return {
          'bgColor': const Color(0xFF3b82f6),
          'borderColor': const Color(0xFF3b82f6),
          'colors': [const Color(0xFF3b82f6), const Color(0xFF2563eb)],
          'icon': Icons.sos,
        };
      case 'theft':
        return {
          'bgColor': const Color(0xFFf59e0b),
          'borderColor': const Color(0xFFf59e0b),
          'colors': [const Color(0xFFf59e0b), const Color(0xFFd97706)],
          'icon': FluentIcons.phone_12_regular,
        };
      default:
        return {
          'bgColor': Colors.grey,
          'borderColor': Colors.grey,
          'colors': [Colors.grey, Colors.grey.shade600],
          'icon': Icons.warning,
        };
    }
  }
}
import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';

/// A fire/smoke detection that is waiting for an admin to confirm it before
/// the real alarm is allowed to go off on the monitoring phone.
class FireReviewRequest {
  final String id;
  final String userId;
  final String label; // 'fire' or 'smoke'
  final int confidence; // 0-100
  final DateTime requestedAt;
  final Uint8List? imageBytes;

  const FireReviewRequest({
    required this.id,
    required this.userId,
    required this.label,
    required this.confidence,
    required this.requestedAt,
    this.imageBytes,
  });

  factory FireReviewRequest.fromDoc(String id, Map<String, dynamic> data) {
    // requestedAt is a server timestamp: it is null in the local snapshot
    // until the server has stamped it, so fall back to "now".
    final raw = data['requestedAt'];
    final requestedAt = raw is Timestamp ? raw.toDate() : DateTime.now();

    final img = data['image'];
    final Uint8List? bytes = img is Blob ? img.bytes : null;

    return FireReviewRequest(
      id: id,
      userId: (data['userId'] ?? '') as String,
      label: (data['label'] ?? 'fire') as String,
      confidence: ((data['confidence'] ?? 0) as num).toInt(),
      requestedAt: requestedAt,
      imageBytes: bytes,
    );
  }
}

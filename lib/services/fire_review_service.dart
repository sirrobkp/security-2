import 'dart:typed_data';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';

class FireReviewHandle {
  final String id;

  /// Completes when the server has accepted the write (or fails, e.g. on a
  /// permission error). Offline, it just stays pending until the device
  /// reconnects — callers should NOT block on it.
  final Future<void> written;
  FireReviewHandle(this.id, this.written);
}

/// Monitoring-phone side of the fire approval flow: submit a request (with
/// the snapshot) and watch it until an admin approves or rejects it.
class FireReviewService {
  final FirebaseFirestore _db = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx',
  );

  CollectionReference<Map<String, dynamic>> get _col => _db.collection('fireReviews');

  // Firestore documents are capped at 1 MiB; keep the image well under that.
  static const int maxImageBytes = 700 * 1024;

  FireReviewHandle submit({
    required String userId,
    required String label,
    required int confidence,
    Uint8List? image,
  }) {
    final doc = _col.doc();
    final data = <String, dynamic>{
      'userId': userId,
      'label': label,
      'confidence': confidence,
      'status': 'pending',
      'requestedAt': FieldValue.serverTimestamp(),
      'hasImage': false,
    };
    if (image != null && image.length <= maxImageBytes) {
      data['image'] = Blob(image);
      data['hasImage'] = true;
    }
    return FireReviewHandle(doc.id, doc.set(data));
  }

  /// Emits the request's status ('pending' | 'approved' | 'rejected' | ...).
  Stream<String> watchStatus(String id) {
    return _col
        .doc(id)
        .snapshots()
        .map((s) => (s.data()?['status'] as String?) ?? 'pending');
  }

  /// Best-effort status change from the monitoring phone ('cancelled' /
  /// 'expired'). Never throws.
  Future<void> setStatus(String id, String status) async {
    try {
      await _col.doc(id).set({
        'status': status,
        'resolvedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (e) {
      // ignore — the request is already unreachable from this device's side
    }
  }

  Future<void> markAlerted(String id) async {
    try {
      await _col.doc(id).set({
        'alertedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
    } catch (_) {}
  }
}

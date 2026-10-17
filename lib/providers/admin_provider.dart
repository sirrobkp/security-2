import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/subscription_model.dart';
import '../models/fire_review_request.dart';

/// Lightweight view of a user + their subscription, for the Admin mini app.
class AdminUserSummary {
  final String uid;
  final String email;
  final bool isSubscribed;
  final SubscriptionTier tier;
  final int maxCameras;
  final DateTime? expiryDate;

  AdminUserSummary({
    required this.uid,
    required this.email,
    required this.isSubscribed,
    required this.tier,
    required this.maxCameras,
    required this.expiryDate,
  });

  bool get isExpired => expiryDate != null && expiryDate!.isBefore(DateTime.now());

  factory AdminUserSummary.fromDoc(String uid, Map<String, dynamic> data) {
    final tierIndex = (data['subscriptionTier'] ?? 0) as int;
    DateTime? expiry;
    final rawExpiry = data['subscriptionExpiry'];
    if (rawExpiry is String) {
      expiry = DateTime.tryParse(rawExpiry);
    }
    return AdminUserSummary(
      uid: uid,
      email: (data['email'] ?? data['userEmail'] ?? 'Unknown') as String,
      isSubscribed: (data['isSubscribed'] ?? false) as bool,
      tier: SubscriptionTier.values[
          tierIndex.clamp(0, SubscriptionTier.values.length - 1)],
      maxCameras: (data['maxCameras'] ?? 1) as int,
      expiryDate: expiry,
    );
  }
}

/// Provider that powers the Admin mini app: lets an admin see every user's
/// subscription status, activate/deactivate subscriptions remotely, and
/// approve/reject pending bank-transfer payment requests submitted from the
/// Upgrade screen.
///
/// SECURITY: this reads/writes across ALL users, so only wire this screen up
/// behind an admin check (e.g. a Firestore custom claim or an `isAdmin` flag
/// on the signed-in user) before shipping. Firestore security rules should
/// also restrict these collections to admin UIDs.
class AdminProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx',
  );

  bool _isLoading = false;
  String? _errorMessage;
  List<AdminUserSummary> _users = [];
  List<PaymentRequestModel> _pendingRequests = [];

  // ---- Fire/smoke review requests (live) ----
  List<FireReviewRequest> _fireReviews = [];
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _fireReviewSub;

  List<FireReviewRequest> get fireReviews => _fireReviews;
  int get fireReviewCount => _fireReviews.length;

  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  List<AdminUserSummary> get users => _users;
  List<PaymentRequestModel> get pendingRequests => _pendingRequests;
  int get pendingCount => _pendingRequests.length;

  // ---- Users -------------------------------------------------------------

  Future<void> loadUsers() async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();
    try {
      final snapshot = await _firestore.collection('users').get();
      _users = snapshot.docs
          .map((d) => AdminUserSummary.fromDoc(
              d.id, Map<String, dynamic>.from(d.data())))
          .toList()
        ..sort((a, b) => a.email.compareTo(b.email));
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Remotely activates a subscription for [userId] at the given [tier].
  /// Creates a fresh subscription document (with a new expiry) and flips
  /// the user's `isSubscribed` flag on — the same shape the in-app payment
  /// flow writes, so the rest of the app (SubscriptionProvider) needs no
  /// changes to pick this up next time it loads.
  Future<bool> activateSubscription({
    required String userId,
    required SubscriptionTier tier,
    String paymentMethod = 'bank_transfer',
  }) async {
    _isLoading = true;
    notifyListeners();
    try {
      final subscription = SubscriptionModel.fromTier(
        userId: userId,
        tier: tier,
        paymentMethod: paymentMethod,
      );

      await _firestore
          .collection('subscriptions')
          .doc(subscription.id)
          .set(subscription.toJson(), SetOptions(merge: true));

      await _firestore.collection('users').doc(userId).set({
        'currentSubscriptionId': subscription.id,
        'subscriptionTier': tier.index,
        'maxCameras': subscription.maxCameras,
        'subscriptionExpiry': subscription.expiryDate.toIso8601String(),
        'isSubscribed': true,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await loadUsers();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  /// Remotely deactivates a user's subscription, dropping them back to Free.
  Future<bool> deactivateSubscription(String userId) async {
    _isLoading = true;
    notifyListeners();
    try {
      await _firestore.collection('users').doc(userId).set({
        'isSubscribed': false,
        'subscriptionTier': SubscriptionTier.free.index,
        'maxCameras': SubscriptionModel.tierCameraLimits[SubscriptionTier.free],
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      await loadUsers();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      _isLoading = false;
      notifyListeners();
      return false;
    }
  }

  // ---- Fire/smoke review requests ------------------------------------------

  /// Live-listens to pending fire reviews, so a new detection shows up on the
  /// admin's screen without a manual refresh. Safe to call repeatedly.
  void startFireReviewListener() {
    if (_fireReviewSub != null) return;
    _fireReviewSub = _firestore
        .collection('fireReviews')
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .listen((snap) {
      _fireReviews = snap.docs
          .map((d) => FireReviewRequest.fromDoc(d.id, Map<String, dynamic>.from(d.data())))
          .toList()
        ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
      notifyListeners();
    }, onError: (e) {
      _errorMessage = e.toString();
      notifyListeners();
    });
  }

  void stopFireReviewListener() {
    _fireReviewSub?.cancel();
    _fireReviewSub = null;
  }

  /// Best available label for a uid (from the loaded users list).
  String displayNameForUser(String uid) {
    for (final u in _users) {
      if (u.uid == uid) return u.email;
    }
    return uid.length > 8 ? 'User ${uid.substring(0, 8)}…' : uid;
  }

  /// Confirms the fire: the monitoring phone is watching this document and
  /// sounds the alarm / sends its alerts as soon as it sees 'approved'.
  Future<bool> approveFireReview(FireReviewRequest request) => _resolveFireReview(request, 'approved');

  /// Marks it a false alarm — no alert is triggered.
  Future<bool> rejectFireReview(FireReviewRequest request) => _resolveFireReview(request, 'rejected');

  Future<bool> _resolveFireReview(FireReviewRequest request, String status) async {
    try {
      await _firestore.collection('fireReviews').doc(request.id).set({
        'status': status,
        'resolvedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }

  @override
  void dispose() {
    stopFireReviewListener();
    super.dispose();
  }

  // ---- Pending bank-transfer requests -------------------------------------

  Future<void> loadPendingRequests() async {
    _isLoading = true;
    notifyListeners();
    try {
      final snapshot = await _firestore
          .collection('paymentRequests')
          .where('status', isEqualTo: 'pending')
          .get();

      _pendingRequests = snapshot.docs.map((d) {
        final data = Map<String, dynamic>.from(d.data());
        final raw = data['requestedAt'];
        DateTime requestedAt;
        if (raw is Timestamp) {
          requestedAt = raw.toDate();
        } else if (raw is String) {
          requestedAt = DateTime.tryParse(raw) ?? DateTime.now();
        } else {
          requestedAt = DateTime.now();
        }
        return PaymentRequestModel(
          id: data['id'] ?? d.id,
          userId: data['userId'] ?? '',
          userEmail: data['userEmail'] ?? '',
          tier: SubscriptionTier.values[(data['tier'] ?? 0) as int],
          amount: (data['amount'] ?? 0).toDouble(),
          reference: data['reference'] ?? '',
          status: PaymentRequestStatus.pending,
          requestedAt: requestedAt,
        );
      }).toList()
        ..sort((a, b) => b.requestedAt.compareTo(a.requestedAt));
    } catch (e) {
      _errorMessage = e.toString();
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// Approves a pending request: activates the subscription and marks the
  /// request as approved.
  Future<bool> approveRequest(PaymentRequestModel request) async {
    final ok = await activateSubscription(
      userId: request.userId,
      tier: request.tier,
      paymentMethod: 'bank_transfer',
    );
    if (ok) {
      await _firestore.collection('paymentRequests').doc(request.id).set({
        'status': 'approved',
        'resolvedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await loadPendingRequests();
    }
    return ok;
  }

  Future<bool> rejectRequest(PaymentRequestModel request) async {
    try {
      await _firestore.collection('paymentRequests').doc(request.id).set({
        'status': 'rejected',
        'resolvedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      await loadPendingRequests();
      return true;
    } catch (e) {
      _errorMessage = e.toString();
      notifyListeners();
      return false;
    }
  }
}

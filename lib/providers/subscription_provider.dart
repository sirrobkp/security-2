import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/subscription_model.dart';
import '../models/camera_config.dart';
import '../config/payment_config.dart';
import 'auth_provider.dart';

/// Subscription state for the signed-in user.
///
/// There is NO free plan: the app is usable only while a paid plan is active.
/// Plans are activated MANUALLY by an admin (the separate macOS admin app) after
/// the admin confirms the bank payment. This provider never activates anything
/// itself — it only creates a "payment request" and then waits.
class SubscriptionProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx', // Your designated database ID
  );
  bool _isProcessing = false;
  String? _loadedUserId;
  String? _errorMessage;
  SubscriptionModel? _currentSubscription;

  // The user's most recent payment request (any status), if they have one.
  PaymentRequestModel? _latestRequest;
  StreamSubscription<DocumentSnapshot<Map<String, dynamic>>>? _userSub;
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _requestSub;

  bool get isProcessing => _isProcessing;
  String? get errorMessage => _errorMessage;
  SubscriptionModel? get currentSubscription => _currentSubscription;

  /// True only for a valid, PAID plan. A leftover "free" record counts as no plan.
  bool get hasActiveSubscription {
    final s = _currentSubscription;
    if (s == null) return false;
    return s.isValid && !s.isFree;
  }

  int get maxAllowedCameras => hasActiveSubscription ? _currentSubscription!.maxCameras : 0;

  List<CameraConfig> get activeCameras {
    return List.generate(maxAllowedCameras, (index) {
      return CameraConfig(
        id: 'cam_$index',
        name: 'Camera ${index + 1}',
        type: CameraType.rtsp,
        isActive: true,
      );
    });
  }

  // ── Payment requests ─────────────────────────────────────────────────────

  PaymentRequestModel? get latestRequest => _latestRequest;

  /// A payment the user has reported and the admin hasn't confirmed yet.
  PaymentRequestModel? get pendingRequest =>
      _latestRequest?.status == PaymentRequestStatus.pending ? _latestRequest : null;

  /// The most recent request, if the admin rejected it.
  PaymentRequestModel? get rejectedRequest =>
      _latestRequest?.status == PaymentRequestStatus.rejected ? _latestRequest : null;

  /// Tells the admin "I've paid for [tier]". Creates a PENDING request — it does
  /// not activate anything. Returns true if the request was recorded.
  Future<bool> submitPaymentRequest({
    required AuthProvider authProvider,
    required SubscriptionTier tier,
  }) async {
    final user = authProvider.currentUser;
    if (user == null) {
      _errorMessage = 'You need to be signed in.';
      notifyListeners();
      return false;
    }
    if (!SubscriptionModel.sellablePlans.contains(tier)) {
      _errorMessage = 'That plan is not available.';
      notifyListeners();
      return false;
    }
    // Already waiting on one — don't create a duplicate.
    if (pendingRequest != null) return true;

    _isProcessing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final doc = _firestore.collection('paymentRequests').doc();
      final request = PaymentRequestModel(
        id: doc.id,
        userId: user.uid,
        userEmail: user.email ?? '',
        tier: tier,
        amount: SubscriptionModel.tierPrices[tier] ?? 0,
        reference: PaymentConfig.referenceFor(user.uid),
        status: PaymentRequestStatus.pending,
        requestedAt: DateTime.now(),
      );
      final data = request.toJson();
      data['requestedAt'] = FieldValue.serverTimestamp();
      data['resolvedAt'] = null;
      await doc.set(data);

      _latestRequest = request;
      print('🧾 Payment request ${request.id} created (${request.reference})');
      return true;
    } catch (e) {
      print('❌ Could not create payment request: $e');
      _errorMessage = 'Could not send your payment confirmation. '
          'Check your connection and try again.';
      return false;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  /// Withdraws the user's pending request (e.g. they picked the wrong plan).
  Future<bool> cancelPendingRequest() async {
    final request = pendingRequest;
    if (request == null) return true;
    try {
      await _firestore.collection('paymentRequests').doc(request.id).delete();
      _latestRequest = null;
      notifyListeners();
      return true;
    } catch (e) {
      print('❌ Could not cancel payment request: $e');
      _errorMessage = 'Could not cancel the request. Please try again.';
      notifyListeners();
      return false;
    }
  }

  Future<void> loadLatestRequest(String userId) async {
    try {
      final snap = await _firestore
          .collection('paymentRequests')
          .where('userId', isEqualTo: userId)
          .get();
      _latestRequest = _latestFrom(snap.docs);
    } catch (e) {
      print('⚠️ Could not load payment requests: $e');
    }
    notifyListeners();
  }

  PaymentRequestModel? _latestFrom(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    PaymentRequestModel? latest;
    for (final d in docs) {
      try {
        final r = _requestFromDoc(d.id, d.data());
        if (latest == null || r.requestedAt.isAfter(latest.requestedAt)) latest = r;
      } catch (_) {
        // One unreadable document shouldn't hide the rest.
      }
    }
    return latest;
  }

  PaymentRequestModel _requestFromDoc(String id, Map<String, dynamic> raw) {
    final data = Map<String, dynamic>.from(raw);
    for (final key in const ['requestedAt', 'resolvedAt']) {
      final v = data[key];
      if (v is Timestamp) data[key] = v.toDate().toIso8601String();
    }
    data['id'] = data['id'] ?? id;
    return PaymentRequestModel.fromJson(data);
  }

  // ── Live updates while the user is waiting ───────────────────────────────

  /// While the app is locked and waiting, listen for the admin activating the
  /// account (or answering the payment request) so the screen updates by itself.
  void startWatching(String userId) {
    stopWatching();
    _userSub = _firestore.collection('users').doc(userId).snapshots().listen(
      (_) => loadSubscription(userId),
      onError: (_) {},
    );
    _requestSub = _firestore
        .collection('paymentRequests')
        .where('userId', isEqualTo: userId)
        .snapshots()
        .listen((snap) {
      _latestRequest = _latestFrom(snap.docs);
      notifyListeners();
    }, onError: (_) {});
  }

  void stopWatching() {
    _userSub?.cancel();
    _userSub = null;
    _requestSub?.cancel();
    _requestSub = null;
  }

  // ── Retired: instant "payment" ───────────────────────────────────────────
  // Plans used to be granted instantly on the client (a simulated payment). That
  // would let anyone activate a paid plan for free, so it is gone: activation is
  // done by an admin. These stubs only exist so older call sites still compile.

  @Deprecated('Plans are activated manually by an admin. Use submitPaymentRequest().')
  Future<bool> processPayment({
    required AuthProvider authProvider,
    required SubscriptionTier tier,
    required String paymentMethod,
  }) async {
    _errorMessage = 'Plans are activated after your payment is confirmed.';
    notifyListeners();
    return false;
  }

  @Deprecated('Plans are activated manually by an admin. Use submitPaymentRequest().')
  Future<bool> simulatePayment({
    required AuthProvider authProvider,
    required SubscriptionTier tier,
  }) async {
    return processPayment(
      authProvider: authProvider,
      tier: tier,
      paymentMethod: 'simulation',
    );
  }

  // ── Loading the current subscription ─────────────────────────────────────

  // PROTECTED AGAINST PIGEON TYPE CAST ERRORS
  Future<void> loadSubscription(String userId) async {
    if (_loadedUserId != userId) {
      // A different account signed in: forget the previous one's plan.
      _loadedUserId = userId;
      _currentSubscription = null;
      _latestRequest = null;
    }
    try {
      print('📦 Loading subscription for user: $userId');

      final userDoc = await _firestore.collection('users').doc(userId).get();

      if (!userDoc.exists) {
        print('❌ User document not found');
        _currentSubscription = null;
        notifyListeners();
        return;
      }

      // SAFE MAP EXTRACTION: explicitly cast out of the document layer
      final Map<String, dynamic> userData = Map<String, dynamic>.from(userDoc.data() ?? {});
      final subscriptionId = userData['currentSubscriptionId'] as String?;
      final isSubscribed = (userData['isSubscribed'] ?? false) as bool;

      print('📊 User data: isSubscribed=$isSubscribed, subscriptionId=$subscriptionId');

      if (subscriptionId == null || !isSubscribed) {
        print('ℹ️ No active subscription found');
        _currentSubscription = null;
        notifyListeners();
        return;
      }

      final subDoc = await _firestore.collection('subscriptions').doc(subscriptionId).get();

      if (subDoc.exists) {
        final Map<String, dynamic> subData = Map<String, dynamic>.from(subDoc.data() ?? {});
        _currentSubscription = SubscriptionModel.fromJson(subData);

        print('✅ Subscription loaded: ${_currentSubscription?.tier}');
        print('📊 Expiry: ${_currentSubscription?.expiryDate}');
        print('📊 Valid: ${_currentSubscription?.isValid}');

        // The free plan no longer exists. An old free record is treated as "no plan".
        if (_currentSubscription!.isFree) {
          print('ℹ️ Legacy free subscription ignored — a paid plan is required');
          _currentSubscription = null;
        } else if (!_currentSubscription!.isValid) {
          print('⚠️ Subscription expired');
          _currentSubscription = null;
          try {
            await _firestore.collection('users').doc(userId).update({'isSubscribed': false});
          } catch (_) {
            // Rules may not let a user write this; the expiry check still locks the app.
          }
        }
      } else {
        print('❌ Subscription document not found');
        _currentSubscription = null;
      }
    } catch (e) {
      // Keep whatever we already knew: a brief network failure must not lock out
      // someone who has paid. (On a cold start there is nothing to keep.)
      print('❌ Error loading subscription: $e');
    }
    notifyListeners();
  }

  // Check if user can add more cameras
  bool canAddCamera(int currentCameraCount) {
    return currentCameraCount < maxAllowedCameras;
  }

  @override
  void dispose() {
    stopWatching();
    super.dispose();
  }
}

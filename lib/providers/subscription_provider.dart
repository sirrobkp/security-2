import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/subscription_model.dart';
import '../models/camera_config.dart';
import 'auth_provider.dart';

class SubscriptionProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx', // Your designated database ID
  );
  bool _isProcessing = false;
  String? _errorMessage;
  SubscriptionModel? _currentSubscription;

  bool get isProcessing => _isProcessing;
  String? get errorMessage => _errorMessage;
  SubscriptionModel? get currentSubscription => _currentSubscription;
  
  int get maxAllowedCameras {
    if (_currentSubscription == null) return 0;
    return _currentSubscription!.maxCameras;
  }
  
  bool get hasActiveSubscription {
    if (_currentSubscription == null) return false;
    return _currentSubscription!.isValid;
  }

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

  // Process payment for selected tier
  Future<bool> processPayment({
    required AuthProvider authProvider,
    required SubscriptionTier tier,
    required String paymentMethod,
  }) async {
    if (authProvider.currentUser == null) {
      _errorMessage = 'User not authenticated';
      return false;
    }

    _isProcessing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('💰 Processing payment for tier: $tier');
      
      // Simulate payment
      await Future.delayed(const Duration(seconds: 2));

      // Create subscription
      final subscription = SubscriptionModel.fromTier(
        userId: authProvider.currentUser!.uid,
        tier: tier,
        paymentMethod: paymentMethod,
      );

      print('📝 Creating subscription: ${subscription.id}');

      // Save to Firestore
      await _firestore
          .collection('subscriptions')
          .doc(subscription.id)
          .set(subscription.toJson(), SetOptions(merge: true));

      print('✅ Subscription saved to Firestore');

      // Update user document
      await _firestore
          .collection('users')
          .doc(authProvider.currentUser!.uid)
          .set({
            'currentSubscriptionId': subscription.id,
            'subscriptionTier': tier.index,
            'maxCameras': subscription.maxCameras,
            'subscriptionExpiry': subscription.expiryDate.toIso8601String(),
            'isSubscribed': true,
            'updatedAt': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));

      print('✅ User document updated');

      // Set current subscription
      _currentSubscription = subscription;
      
      // Force refresh auth provider
      await authProvider.checkAuthState();
      
      print('✅ Subscription process complete');
      return true;
      
    } catch (e) {
      print('❌ Payment error: $e');
      _errorMessage = e.toString();
      return false;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  // Submit a manual bank-transfer payment claim for approval.
  // This does NOT activate the subscription — an admin must approve it
  // from the Admin mini app (see admin_provider.dart) once the transfer
  // is confirmed in the bank account.
  Future<bool> submitPaymentRequest({
    required AuthProvider authProvider,
    required SubscriptionTier tier,
    required String reference,
  }) async {
    if (authProvider.currentUser == null) {
      _errorMessage = 'User not authenticated';
      return false;
    }

    _isProcessing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      final requestId = 'pr_${DateTime.now().millisecondsSinceEpoch}';
      final amount = SubscriptionModel.tierPrices[tier] ?? 0;

      print('🏦 Submitting bank payment request: $requestId for tier $tier');

      await _firestore.collection('paymentRequests').doc(requestId).set({
        'id': requestId,
        'userId': authProvider.currentUser!.uid,
        'userEmail': authProvider.currentUser?.email ?? '',
        'tier': tier.index,
        'amount': amount,
        'reference': reference,
        'status': 'pending',
        'requestedAt': FieldValue.serverTimestamp(),
      });

      print('✅ Payment request submitted');
      return true;
    } catch (e) {
      print('❌ Payment request error: $e');
      _errorMessage = e.toString();
      return false;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  // Simulate payment for testing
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

  // Load current subscription - PROTECTED AGAINST PIGEON TYPE CAST ERRORS
  Future<void> loadSubscription(String userId) async {
    try {
      print('📦 Loading subscription for user: $userId');
      
      // First, check if user has subscription in their document
      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (!userDoc.exists) {
        print('❌ User document not found');
        _currentSubscription = null;
        notifyListeners();
        return;
      }

      // SAFE MAP EXTRACTION: Explicitly casting out of the document layer to secure data types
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

      // Load the full subscription details
      final subDoc = await _firestore
          .collection('subscriptions')
          .doc(subscriptionId)
          .get();
      
      if (subDoc.exists) {
        // SAFE MAP EXTRACTION: Guarding the full subscription document payload parsing
        final Map<String, dynamic> subData = Map<String, dynamic>.from(subDoc.data() ?? {});
        _currentSubscription = SubscriptionModel.fromJson(subData);
        
        print('✅ Subscription loaded: ${_currentSubscription?.tier}');
        print('📊 Expiry: ${_currentSubscription?.expiryDate}');
        print('📊 Valid: ${_currentSubscription?.isValid}');
        
        // Check if expired
        if (!_currentSubscription!.isValid) {
          print('⚠️ Subscription expired');
          _currentSubscription = null;
          // Update user document
          await _firestore.collection('users').doc(userId).update({
            'isSubscribed': false,
          });
        }
      } else {
        print('❌ Subscription document not found');
        _currentSubscription = null;
      }
      
    } catch (e) {
      print('❌ Error loading subscription: $e');
      _currentSubscription = null;
    }
    notifyListeners();
  }

  // Check if user can add more cameras
  bool canAddCamera(int currentCameraCount) {
    return currentCameraCount < maxAllowedCameras;
  }
}
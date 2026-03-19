import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import '../models/subscription_model.dart';
import '../models/camera_config.dart';
import 'auth_provider.dart';

class SubscriptionProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(app: Firebase.app(),
      databaseId: 'nixx', // Your new database ID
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
      
      // Simulate payment (replace with actual payment processing)
      await Future.delayed(const Duration(seconds: 2));

      // Create subscription
      final subscription = SubscriptionModel.fromTier(
        userId: authProvider.currentUser!.uid,
        tier: tier,
        paymentMethod: paymentMethod,
      );

      print('📝 Creating subscription: ${subscription.id}');
      print('📊 Subscription data: ${subscription.toJson()}');

      // Save to Firestore with merge option to avoid conflicts
      await _firestore
          .collection('subscriptions')
          .doc(subscription.id)
          .set(subscription.toJson(), SetOptions(merge: true));

      print('✅ Subscription saved to Firestore');

      // Update user's current subscription
      final userUpdateData = {
        'currentSubscriptionId': subscription.id,
        'subscriptionTier': tier.index,
        'maxCameras': subscription.maxCameras,
        'subscriptionExpiry': subscription.expiryDate.toIso8601String(),
        'isSubscribed': true,
        'updatedAt': FieldValue.serverTimestamp(),
      };

      print('📝 Updating user document: $userUpdateData');

      await _firestore
          .collection('users')
          .doc(authProvider.currentUser!.uid)
          .set(userUpdateData, SetOptions(merge: true));

      print('✅ User document updated');

      // Verify the update
      final verifyUserDoc = await _firestore
          .collection('users')
          .doc(authProvider.currentUser!.uid)
          .get();

      if (verifyUserDoc.exists) {
        print('✅ Verified user document exists');
        print('📊 User data: ${verifyUserDoc.data()}');
      } else {
        print('❌ User document not found after update');
      }

      // Set current subscription
      _currentSubscription = subscription;
      
      // Force refresh user data in auth provider
      await authProvider.checkAuthState();
      
      print('✅ Subscription process complete');
      // Force a refresh of auth provider
      await authProvider.refreshUserData();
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

  // Load current subscription
  Future<void> loadSubscription(String userId) async {
    try {
      print('📦 Loading subscription for user: $userId');
      
      final userDoc = await _firestore.collection('users').doc(userId).get();
      
      if (!userDoc.exists) {
        print('❌ User document not found');
        _currentSubscription = null;
        notifyListeners();
        return;
      }

      final userData = userDoc.data();
      final subscriptionId = userData?['currentSubscriptionId'];
      
      if (subscriptionId == null) {
        print('ℹ️ No subscription ID found for user');
        _currentSubscription = null;
        notifyListeners();
        return;
      }

      print('📄 Found subscription ID: $subscriptionId');
      
      final subDoc = await _firestore
          .collection('subscriptions')
          .doc(subscriptionId)
          .get();
      
      if (subDoc.exists) {
        _currentSubscription = SubscriptionModel.fromJson(subDoc.data()!);
        print('✅ Subscription loaded: ${_currentSubscription?.tier}');
        print('📊 Expiry: ${_currentSubscription?.expiryDate}');
        print('📊 Valid: ${_currentSubscription?.isValid}');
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
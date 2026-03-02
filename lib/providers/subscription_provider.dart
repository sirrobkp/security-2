import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:http/http.dart' as http;
import '../models/subscription_model.dart';
import 'auth_provider.dart';

class SubscriptionProvider extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(app: Firebase.app(),
      databaseId: 'nixx', // Your new database ID
    );
  bool _isProcessing = false;
  String? _errorMessage;

  // Tanzanian Shilling (TZS) - 10,000 TZS
  static const double subscriptionAmount = 10000;
  static const String currency = 'TZS';
  
  // Flutterwave API Configuration
  static const String _flutterwavePublicKey = 'FLWPUBK-xxxxxxxxxxxxxxxxxxxxx'; // Replace with your key
  static const String _flutterwaveSecretKey = 'FLWSECK-xxxxxxxxxxxxxxxxxxxxx'; // Replace with your key
  static const String _flutterwaveEncryptionKey = 'xxxxxxxxxxxxxxxxxxxxx'; // Replace with your key

  bool get isProcessing => _isProcessing;
  String? get errorMessage => _errorMessage;

  // Method 1: Initialize Flutterwave payment (direct API call)
  Future<String?> initializePayment({
    required String email,
    required String phoneNumber,
    required String fullName,
    required double amount,
  }) async {
    try {
      final reference = _generateReference();
      
      final response = await http.post(
        Uri.parse('https://api.flutterwave.com/v3/payments'),
        headers: {
          'Authorization': 'Bearer $_flutterwaveSecretKey',
          'Content-Type': 'application/json',
        },
        body: jsonEncode({
          'tx_ref': reference,
          'amount': amount,
          'currency': currency,
          'redirect_url': 'https://your-app.com/payment-callback',
          'payment_options': 'card,ussd,mpesa',
          'meta': {
            'consumer_id': reference,
          },
          'customer': {
            'email': email,
            'phonenumber': phoneNumber,
            'name': fullName,
          },
          'customizations': {
            'title': 'SecureVision Subscription',
            'description': '30-day premium access',
            'logo': 'https://your-app.com/logo.png',
          },
        }),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data']['link']; // Payment link to open in browser
      } else {
        _errorMessage = 'Payment initialization failed';
        return null;
      }
    } catch (e) {
      _errorMessage = e.toString();
      return null;
    }
  }

  // Method 2: Verify payment status
  Future<bool> verifyPayment(String transactionId) async {
    try {
      final response = await http.get(
        Uri.parse('https://api.flutterwave.com/v3/transactions/$transactionId/verify'),
        headers: {
          'Authorization': 'Bearer $_flutterwaveSecretKey',
        },
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['data']['status'] == 'successful';
      }
      return false;
    } catch (e) {
      print('Verification error: $e');
      return false;
    }
  }

  // For demo/testing: Simulate successful payment
  Future<bool> simulatePayment({
    required AuthProvider authProvider,
  }) async {
    if (authProvider.currentUser == null) return false;

    _isProcessing = true;
    _errorMessage = null;
    notifyListeners();

    try {
      // Simulate payment delay
      await Future.delayed(const Duration(seconds: 2));

      // Create subscription record
      final subscription = SubscriptionModel(
        id: _generateReference(),
        userId: authProvider.currentUser!.uid,
        transactionId: 'SIM_${DateTime.now().millisecondsSinceEpoch}',
        purchaseDate: DateTime.now(),
        expiryDate: DateTime.now().add(const Duration(days: 30)),
        amount: subscriptionAmount,
        status: 'active',
        paymentMethod: 'simulation',
      );

      // Save to Firestore
      await _firestore
          .collection('subscriptions')
          .doc(subscription.id)
          .set(subscription.toJson());

      // Update user subscription status
      await _firestore
          .collection('users')
          .doc(authProvider.currentUser!.uid)
          .update({
            'isSubscribed': true,
            'subscriptionExpiry': subscription.expiryDate.toIso8601String(),
          });

      // Refresh user data
      await authProvider.checkAuthState();

      return true;
    } catch (e) {
      _errorMessage = e.toString();
      return false;
    } finally {
      _isProcessing = false;
      notifyListeners();
    }
  }

  String _generateReference() {
    return 'SECV_${DateTime.now().millisecondsSinceEpoch}_${DateTime.now().microsecondsSinceEpoch}';
  }

  Future<bool> checkSubscription(String userId) async {
    try {
      final subsQuery = await _firestore
          .collection('subscriptions')
          .where('userId', isEqualTo: userId)
          .where('status', isEqualTo: 'active')
          .orderBy('expiryDate', descending: true)
          .limit(1)
          .get();

      if (subsQuery.docs.isEmpty) return false;

      final subscription = SubscriptionModel.fromJson(subsQuery.docs.first.data());
      
      // Check if expired
      if (subscription.expiryDate.isBefore(DateTime.now())) {
        await _firestore.collection('users').doc(userId).update({
          'isSubscribed': false,
        });
        return false;
      }

      return true;
    } catch (e) {
      print('Error checking subscription: $e');
      return false;
    }
  }
}
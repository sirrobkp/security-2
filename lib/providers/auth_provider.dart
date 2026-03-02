import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:image_picker/image_picker.dart';
import '../models/user_model.dart';
import '../models/phone_number.dart';

class AuthProvider extends ChangeNotifier {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(app: Firebase.app(),
      databaseId: 'nixx', // Your new database ID
    );
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  UserModel? _currentUser;
  bool _isLoading = false;
  String? _errorMessage;

  // Getters
  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  bool get isAuthenticated => _currentUser != null;
  bool get isSubscribed => _currentUser?.isSubscribed ?? false;

  // Clear error
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  // Add this flag to track if we've attempted recovery
  bool _recoveryAttempted = false;

  Timer? _authStateDebounceTimer;
  bool _isAuthCheckInProgress = false;
  DateTime? _lastAuthCheck;
  static const Duration authCheckCooldown = Duration(seconds: 2);

  // Initialize auth state - WITH DEBOUNCING
  Future<void> checkAuthState() async {
    // Prevent multiple rapid checks
    if (_isAuthCheckInProgress) {
      print('⏳ Auth check already in progress, skipping...');
      return;
    }
    
    // Add cooldown to prevent rapid flipping
    if (_lastAuthCheck != null && 
        DateTime.now().difference(_lastAuthCheck!) < authCheckCooldown) {
      print('⏱️ Auth check cooldown, skipping...');
      return;
    }
    
    _isAuthCheckInProgress = true;
    _lastAuthCheck = DateTime.now();
    
    try {
      print('🔐 ===== CHECKING AUTH STATE =====');
      
      final user = _auth.currentUser;
      print('📱 Firebase currentUser: ${user?.uid ?? 'null'}');
      
      if (user != null) {
        print('✅ Found Firebase user: ${user.uid}');
        
        // Try to load user data
        await _loadUserData(user.uid);
        
        // If we have a user but no Firestore data, create temporary user from Auth
        if (_currentUser == null) {
          print('⚠️ Creating temporary user from Auth data');
          _currentUser = UserModel(
            uid: user.uid,
            email: user.email ?? '',
            displayName: user.displayName ?? 'User',
            isSubscribed: false,
            emergencyContacts: [],
          );
        }
      } else {
        print('❌ No Firebase user found');
        _currentUser = null;
      }
    } catch (e) {
      print('❌ Auth check error: $e');
      // Don't null out user on error - keep existing state if any
    } finally {
      _isAuthCheckInProgress = false;
      notifyListeners();
      print('🔓 Auth check complete - isAuthenticated: $isAuthenticated');
    }
  }

  // Load user data from Firestore - WITH ERROR TOLERANCE
  Future<void> _loadUserData(String uid) async {
    try {
      print('📦 Loading user data for: $uid');
      
      final doc = await _firestore.collection('users').doc(uid).get();
      
      if (doc.exists) {
        final data = doc.data();
        _currentUser = UserModel.fromJson(data!);
        print('✅ User loaded: ${_currentUser?.displayName}');
      } else {
        print('⚠️ No user document found');
        // Don't set _currentUser to null here - let calling method handle it
      }
    } catch (e) {
      print('❌ Error loading user data: $e');
      // Don't throw - just log and continue
      // User will be created from Auth data in checkAuthState
    }
  }


  // Update subscription status
  Future<void> _updateSubscriptionStatus(String uid, bool isSubscribed) async {
    await _firestore.collection('users').doc(uid).update({
      'isSubscribed': isSubscribed,
    });
    if (_currentUser != null) {
      _currentUser = UserModel(
        uid: _currentUser!.uid,
        email: _currentUser!.email,
        displayName: _currentUser!.displayName,
        photoURL: _currentUser!.photoURL,
        phoneNumber: _currentUser!.phoneNumber,
        isSubscribed: isSubscribed,
        subscriptionExpiry: null,
        emergencyContacts: _currentUser!.emergencyContacts,
        settings: _currentUser!.settings,
      );
    }
  }

  // Sign Up with Email/Password - VERIFIED VERSION
  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('📝 ===== SIGNING UP =====');
      
      // Create Auth user
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      print('✅ Auth user created: ${userCredential.user?.uid}');

      // Update display name
      await userCredential.user?.updateDisplayName(displayName);
      
      // Create Firestore document with verification
      // In your signUp method, after creating the user
      final newUser = UserModel(
        uid: userCredential.user!.uid,
        email: email,
        displayName: displayName.isNotEmpty ? displayName : 'User', // Ensure not empty
        isSubscribed: false,
        emergencyContacts: [],
      );

      // Try to write to Firestore with retry
      bool firestoreSuccess = false;
      for (int i = 0; i < 3; i++) {
        try {
          await _firestore
              .collection('users')
              .doc(userCredential.user!.uid)
              .set(newUser.toJson());
          
          // Verify the write
          final verifyDoc = await _firestore
              .collection('users')
              .doc(userCredential.user!.uid)
              .get();
              
          if (verifyDoc.exists) {
            firestoreSuccess = true;
            print('✅ Firestore document verified on attempt ${i + 1}');
            break;
          }
        } catch (e) {
          print('❌ Firestore attempt ${i + 1} failed: $e');
          if (i < 2) await Future.delayed(Duration(seconds: 1));
        }
      }

      if (!firestoreSuccess) {
        print('⚠️ Firestore write failed but Auth user exists');
        // Still set current user from Auth data
        _currentUser = newUser;
      } else {
        _currentUser = newUser;
      }

      // Save session
      await _secureStorage.write(key: 'uid', value: userCredential.user!.uid);
      
      print('✅ Sign up complete - User: ${_currentUser?.displayName}');
      return true;
      
    } catch (e) {
      print('❌ Signup error: $e');
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Sign In
  Future<bool> signIn({
    required String email,
    required String password,
  }) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('🔑 ===== SIGNING IN =====');
      print('📧 Email: $email');

      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      print('✅ Sign in successful: ${userCredential.user?.uid}');

      await _loadUserData(userCredential.user!.uid);
      await _secureStorage.write(key: 'uid', value: userCredential.user!.uid);
      print('💾 Session saved');

      print('✅ Sign in complete!');
      print('========================\n');
      return true;
    } on FirebaseAuthException catch (e) {
      print('❌ FirebaseAuthException: ${e.code}');
      print('❌ Message: ${e.message}');
      _errorMessage = _getErrorMessage(e.code);
      return false;
    } catch (e) {
      print('❌ Unexpected error: $e');
      print('❌ Error type: ${e.runtimeType}');
      _errorMessage = 'Login failed: ${e.toString()}';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Password Reset
  Future<bool> resetPassword(String email) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('📧 ===== RESET PASSWORD =====');
      print('Email: $email');

      await _auth.sendPasswordResetEmail(email: email);
      print('✅ Reset email sent');
      print('============================\n');
      return true;
    } on FirebaseAuthException catch (e) {
      print('❌ FirebaseAuthException: ${e.code}');
      _errorMessage = _getErrorMessage(e.code);
      return false;
    } catch (e) {
      print('❌ Error: $e');
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Update profile
  Future<bool> updateProfile({
    String? displayName,
    String? phoneNumber,
    XFile? profileImage,
  }) async {
    if (_currentUser == null) return false;

    _isLoading = true;
    notifyListeners();

    try {
      print('👤 ===== UPDATING PROFILE =====');

      String? photoURL = _currentUser!.photoURL;

      // Upload new profile image if provided
      if (profileImage != null) {
        print('📸 Uploading profile image...');
        final ref = _storage.ref().child(
            'profile_images/${_currentUser!.uid}_${DateTime.now().millisecondsSinceEpoch}.jpg'
        );
        await ref.putFile(File(profileImage.path));
        photoURL = await ref.getDownloadURL();
        print('✅ Image uploaded: $photoURL');
      }

      // Update Firestore
      final updates = <String, dynamic>{};
      if (displayName != null) updates['displayName'] = displayName;
      if (phoneNumber != null) updates['phoneNumber'] = phoneNumber;
      if (photoURL != null) updates['photoURL'] = photoURL;

      if (updates.isNotEmpty) {
        await _firestore
            .collection('users')
            .doc(_currentUser!.uid)
            .update(updates);
        print('✅ Firestore updated: $updates');
      }

      // Update Firebase Auth profile if displayName changed
      if (displayName != null) {
        await _auth.currentUser?.updateDisplayName(displayName);
        print('✅ Auth display name updated');
      }

      // Update local user
      _currentUser = UserModel(
        uid: _currentUser!.uid,
        email: _currentUser!.email,
        displayName: displayName ?? _currentUser!.displayName,
        photoURL: photoURL ?? _currentUser!.photoURL,
        phoneNumber: phoneNumber ?? _currentUser!.phoneNumber,
        isSubscribed: _currentUser!.isSubscribed,
        subscriptionExpiry: _currentUser!.subscriptionExpiry,
        emergencyContacts: _currentUser!.emergencyContacts,
        settings: _currentUser!.settings,
      );

      print('✅ Profile update complete');
      print('===========================\n');
      return true;
    } catch (e) {
      print('❌ Error updating profile: $e');
      _errorMessage = e.toString();
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Add emergency contact
  Future<void> addEmergencyContact(PhoneNumber contact) async {
    if (_currentUser == null) return;

    final updatedContacts = List<PhoneNumber>.from(_currentUser!.emergencyContacts)
      ..add(contact);

    await _firestore
        .collection('users')
        .doc(_currentUser!.uid)
        .update({
      'emergencyContacts': updatedContacts.map((c) => c.toJson()).toList(),
    });

    _currentUser = UserModel(
      uid: _currentUser!.uid,
      email: _currentUser!.email,
      displayName: _currentUser!.displayName,
      photoURL: _currentUser!.photoURL,
      phoneNumber: _currentUser!.phoneNumber,
      isSubscribed: _currentUser!.isSubscribed,
      subscriptionExpiry: _currentUser!.subscriptionExpiry,
      emergencyContacts: updatedContacts,
      settings: _currentUser!.settings,
    );

    notifyListeners();
  }

  // Remove emergency contact
  Future<void> removeEmergencyContact(String id) async {
    if (_currentUser == null) return;

    final updatedContacts = _currentUser!.emergencyContacts
        .where((c) => c.id != id)
        .toList();

    await _firestore
        .collection('users')
        .doc(_currentUser!.uid)
        .update({
      'emergencyContacts': updatedContacts.map((c) => c.toJson()).toList(),
    });

    _currentUser = UserModel(
      uid: _currentUser!.uid,
      email: _currentUser!.email,
      displayName: _currentUser!.displayName,
      photoURL: _currentUser!.photoURL,
      phoneNumber: _currentUser!.phoneNumber,
      isSubscribed: _currentUser!.isSubscribed,
      subscriptionExpiry: _currentUser!.subscriptionExpiry,
      emergencyContacts: updatedContacts,
      settings: _currentUser!.settings,
    );

    notifyListeners();
  }

  // Sign Out with cleanup
  Future<void> signOut() async {
    print('👋 Signing out...');
    await _auth.signOut();
    await _secureStorage.delete(key: 'uid');
    _currentUser = null;
    _authStateDebounceTimer?.cancel();
    notifyListeners();
  }

  @override
  void dispose() {
    _authStateDebounceTimer?.cancel();
    super.dispose();
  }

  // Helper for error messages
  String _getErrorMessage(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No user found with this email';
      case 'wrong-password':
        return 'Wrong password';
      case 'invalid-email':
        return 'Invalid email address';
      case 'user-disabled':
        return 'This account has been disabled';
      case 'email-already-in-use':
        return 'Email already registered';
      case 'weak-password':
        return 'Password is too weak';
      case 'network-request-failed':
        return 'Network error. Check your internet connection.';
      case 'too-many-requests':
        return 'Too many attempts. Try again later.';
      default:
        return 'Authentication failed: $code';
    }
  }
}
import 'dart:async';
import 'dart:io';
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
  final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(
    app: Firebase.app(),
    databaseId: 'nixx', // Your designated database ID
  );
  final FirebaseStorage _storage = FirebaseStorage.instance;
  final FlutterSecureStorage _secureStorage = const FlutterSecureStorage();

  UserModel? _currentUser;
  bool _isLoading = false;
  bool _isAuthenticated = false;
  String? _errorMessage;

  // Getters
  UserModel? get currentUser => _currentUser;
  bool get isLoading => _isLoading;
  bool get isAuthenticated => _isAuthenticated;
  String? get errorMessage => _errorMessage;

  // Clear error
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }

  Future<void> refreshUserData() async {
    final user = _auth.currentUser;
    if (user != null) {
      await _loadUserData(user.uid);
    }
  }

  /// Plan fields are left out: only an admin may write them, and the Firestore
  /// rules reject the whole document if a new user includes them.
  Map<String, dynamic> _newUserDocument(UserModel user) => user.toJson()
    ..remove('isSubscribed')
    ..remove('subscriptionExpiry');

  // Initialize auth state
  Future<void> checkAuthState() async {
    _isLoading = true;
    notifyListeners();

    try {
      print('🔐 Checking auth state...');
      final user = _auth.currentUser;
      
      if (user != null) {
        print('✅ Found user: ${user.uid}');
        print('📧 Email: ${user.email}');
        print('👤 DisplayName: ${user.displayName}');
        await _loadUserData(user.uid);
      } else {
        print('❌ No user found');
        _currentUser = null;
        _isAuthenticated = false;
      }
    } catch (e) {
      print('❌ Auth check error: $e');
      _currentUser = null;
      _isAuthenticated = false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Load user data from Firestore - BULLETPROOF CHANNELS FIX
  Future<void> _loadUserData(String uid) async {
    try {
      print('📦 Loading user data from Firestore for: $uid');
      
      final doc = await _firestore
          .collection('users')
          .doc(uid)
          .get(const GetOptions(source: Source.server));
      
      if (doc.exists) {
        // DEFENSIVE FIX: Explicitly cast the map payload to handle old Pigeon dynamic decoding mismatches
        final Map<String, dynamic> data = Map<String, dynamic>.from(doc.data() ?? {});
        print('📊 Firestore data found: $data');
        
        _currentUser = UserModel(
          uid: (data['uid'] ?? uid) as String,
          email: (data['email'] ?? '') as String,
          displayName: data['displayName'] as String?, // Force clear String boundary rules
          photoURL: data['photoURL'] as String?,       // Force clear String boundary rules
          phoneNumber: data['phoneNumber'] as String?, // Force clear String boundary rules
          isSubscribed: (data['isSubscribed'] ?? false) as bool,
          subscriptionExpiry: data['subscriptionExpiry'] != null
              ? DateTime.tryParse(data['subscriptionExpiry'] as String)
              : null,
          emergencyContacts: (data['emergencyContacts'] as List? ?? [])
              .map((e) => PhoneNumber.fromJson(Map<String, dynamic>.from(e as Map)))
              .where((e) => e.id.isNotEmpty)
              .toList(),
          settings: Map<String, dynamic>.from(data['settings'] as Map? ?? {}),
        );
        print('✅ User loaded from Firestore: ${_currentUser?.displayName ?? 'No name'}');
        _isAuthenticated = true;
      } else {
        print('⚠️ No Firestore document found for user');
        
        // Try to create from Auth data
        final user = _auth.currentUser;
        if (user != null) {
          print('🔄 Creating Firestore document from Auth data');
          print('📧 Auth email: ${user.email}');
          print('👤 Auth displayName: ${user.displayName}');
          
          final newUser = UserModel(
            uid: uid,
            email: user.email ?? '',
            displayName: user.displayName,
            photoURL: null,
            phoneNumber: null,
            isSubscribed: false,
            subscriptionExpiry: null,
            emergencyContacts: [],
            settings: {},
          );
          
          // Save to Firestore
          await _firestore
              .collection('users')
              .doc(uid)
              .set(_newUserDocument(newUser));
          
          _currentUser = newUser;
          _isAuthenticated = true;
          print('✅ Created Firestore document from Auth');
        } else {
          _currentUser = null;
          _isAuthenticated = false;
        }
      }
    } catch (e) {
      print('❌ Error loading user data: $e');
      
      // Pigeon error recovery - fallback system left perfectly intact
      final user = _auth.currentUser;
      if (user != null && user.uid == uid) {
        print('⚠️ Using Auth data as fallback');
        _currentUser = UserModel(
          uid: uid,
          email: user.email ?? '',
          displayName: user.displayName,
          photoURL: null,
          phoneNumber: null,
          isSubscribed: false,
          subscriptionExpiry: null,
          emergencyContacts: [],
          settings: {},
        );
        _isAuthenticated = true;
      }
    }
  }

  // Sign Up - FIXED VERSION with safe map allocations
  Future<bool> signUp({
    required String email,
    required String password,
    required String displayName,
  }) async {
    if (_isLoading) return false;
    
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('📝 ===== SIGNING UP =====');
      print('📧 Email: $email');
      print('👤 Display Name: $displayName');
      
      // Step 1: Create user in Firebase Auth
      final userCredential = await _auth.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      print('✅ Auth user created: ${userCredential.user?.uid}');

      // Step 2: Update display name in Auth
      await userCredential.user?.updateDisplayName(displayName);
      print('✅ Auth display name updated');
      
      // Step 3: Wait for Auth to propagate
      await Future.delayed(const Duration(milliseconds: 1000));
      
      // Step 4: Get updated user
      final updatedUser = _auth.currentUser;
      print('📱 Current Auth user: ${updatedUser?.uid}');
      print('📧 Auth email: ${updatedUser?.email}');
      print('👤 Auth displayName: ${updatedUser?.displayName}');

      // Step 5: Create UserModel
      final newUser = UserModel(
        uid: userCredential.user!.uid,
        email: email,
        displayName: displayName,
        photoURL: null,
        phoneNumber: null,
        isSubscribed: false,
        subscriptionExpiry: null,
        emergencyContacts: [],
        settings: {},
      );
      
      print('📝 UserModel created:');
      print('   UID: ${newUser.uid}');
      print('   Email: ${newUser.email}');
      print('   DisplayName: ${newUser.displayName}');

      // Step 6: Save to Firestore with retry
      bool firestoreSuccess = false;
      for (int i = 0; i < 3; i++) {
        try {
          print('📤 Attempt ${i + 1} to save to Firestore...');
          
          await _firestore
              .collection('users')
              .doc(userCredential.user!.uid)
              .set(_newUserDocument(newUser));
          
          print('✅ Firestore write successful on attempt ${i + 1}');
          firestoreSuccess = true;
          break;
        } catch (e) {
          print('❌ Firestore attempt ${i + 1} failed: $e');
          if (i < 2) {
            print('⏳ Waiting before retry...');
            await Future.delayed(const Duration(seconds: 2));
          }
        }
      }

      // Step 7: Verify Firestore write
      if (firestoreSuccess) {
        try {
          final verifyDoc = await _firestore
              .collection('users')
              .doc(userCredential.user!.uid)
              .get();
          
          if (verifyDoc.exists) {
            print('✅ Verification: Firestore document exists');
            print('📊 Saved data: ${verifyDoc.data()}');
          } else {
            print('⚠️ Verification: Document not found after write');
          }
        } catch (e) {
          print('⚠️ Verification failed: $e');
        }
      } else {
        print('⚠️ Firestore write failed after all retries');
      }

      // Step 8: Set current user
      _currentUser = newUser;
      _isAuthenticated = true;
      
      // Step 9: Save session
      await _secureStorage.write(key: 'uid', value: userCredential.user!.uid);
      
      print('✅ Sign up complete! User is authenticated');
      print('📱 Current user in provider: ${_currentUser?.displayName}');
      print('🔐 isAuthenticated: $_isAuthenticated');
      print('========================\n');
      
      return true;
      
    } on FirebaseAuthException catch (e) {
      print('❌ FirebaseAuthException: ${e.code} - ${e.message}');
      _errorMessage = _getErrorMessage(e.code);
      return false;
    } catch (e) {
      print('❌ Unexpected error: $e');
      print('❌ Error type: ${e.runtimeType}');
      
      // PIGEON ERROR RECOVERY - Kept safe and ready for any unhandled serialization runtime edge-cases
      if (e.toString().contains('Pigeon') || e.toString().contains('type cast')) {
        print('⚠️ Pigeon error detected - attempting recovery');
        await Future.delayed(const Duration(seconds: 3));
        
        final user = _auth.currentUser;
        if (user != null) {
          print('✅ Found user after Pigeon error: ${user.uid}');
          
          final newUser = UserModel(
            uid: user.uid,
            email: email,
            displayName: displayName,
            photoURL: null,
            phoneNumber: null,
            isSubscribed: false,
            subscriptionExpiry: null,
            emergencyContacts: [],
            settings: {},
          );
          
          try {
            await _firestore
                .collection('users')
                .doc(user.uid)
                .set(_newUserDocument(newUser));
            print('✅ Recovery: Firestore write successful');
          } catch (firestoreError) {
            print('⚠️ Recovery: Firestore write failed: $firestoreError');
          }
          
          _currentUser = newUser;
          _isAuthenticated = true;
          await _secureStorage.write(key: 'uid', value: user.uid);
          print('✅ Pigeon error recovery complete');
          return true;
        }
      }
      
      _errorMessage = 'Sign up failed. Please try again.';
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
    if (_isLoading) return false;
    
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      print('🔑 Signing in: $email');
      
      final userCredential = await _auth.signInWithEmailAndPassword(
        email: email,
        password: password,
      );

      await Future.delayed(const Duration(milliseconds: 1000));

      await _loadUserData(userCredential.user!.uid);
      await _secureStorage.write(key: 'uid', value: userCredential.user!.uid);
      
      print('✅ Sign in successful');
      return _isAuthenticated;
      
    } on FirebaseAuthException catch (e) {
      print('❌ FirebaseAuthException: ${e.code}');
      _errorMessage = _getErrorMessage(e.code);
      return false;
    } catch (e) {
      print('❌ Unexpected error: $e');
      
      // PIGEON ERROR RECOVERY DURING SIGN IN
      if (e.toString().contains('Pigeon') || e.toString().contains('type cast')) {
        print('⚠️ Pigeon error during signin - attempting recovery');
        await Future.delayed(const Duration(seconds: 2));
        final user = _auth.currentUser;
        if (user != null && user.email == email) {
          _currentUser = UserModel(
            uid: user.uid,
            email: email,
            displayName: user.displayName ?? email.split('@')[0],
            photoURL: null,
            phoneNumber: null,
            isSubscribed: false,
            subscriptionExpiry: null,
            emergencyContacts: [],
            settings: {},
          );
          _isAuthenticated = true;
          await _secureStorage.write(key: 'uid', value: user.uid);
          print('✅ Recovered from Pigeon error');
          return true;
        }
      }
      
      _errorMessage = 'Sign in failed. Please try again.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Update Profile
  Future<bool> updateProfile({
    String? displayName,
    String? phoneNumber,
    XFile? profileImage,
  }) async {
    if (_currentUser == null) return false;

    _isLoading = true;
    notifyListeners();

    try {
      print('👤 Updating profile...');
      
      String? photoURL = _currentUser!.photoURL;

      if (profileImage != null) {
        final ref = _storage.ref().child(
          'profile_images/${_currentUser!.uid}_${DateTime.now().millisecondsSinceEpoch}.jpg'
        );
        await ref.putFile(File(profileImage.path));
        photoURL = await ref.getDownloadURL();
      }

      final updates = <String, dynamic>{};
      if (displayName != null) updates['displayName'] = displayName;
      if (phoneNumber != null) updates['phoneNumber'] = phoneNumber;
      if (photoURL != null) updates['photoURL'] = photoURL;

      if (updates.isNotEmpty) {
        try {
          await _firestore
              .collection('users')
              .doc(_currentUser!.uid)
              .update(updates);
          print('✅ Firestore updated');
        } catch (e) {
          print('⚠️ Firestore update failed: $e');
        }
      }

      if (displayName != null) {
        await _auth.currentUser?.updateDisplayName(displayName);
        await Future.delayed(const Duration(milliseconds: 500));
      }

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

      print('✅ Profile updated');
      return true;
      
    } catch (e) {
      print('❌ Update profile error: $e');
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

  // Password Reset
  Future<bool> resetPassword(String email) async {
    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      await _auth.sendPasswordResetEmail(email: email);
      return true;
    } on FirebaseAuthException catch (e) {
      // Don't reveal whether an address is registered.
      if (e.code == 'user-not-found') return true;
      _errorMessage = _getErrorMessage(e.code);
      return false;
    } catch (e) {
      print('❌ Password reset error: $e');
      _errorMessage = 'We could not send the reset email. Please try again.';
      return false;
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Sign Out
  Future<void> signOut() async {
    await _auth.signOut();
    await _secureStorage.delete(key: 'uid');
    _currentUser = null;
    _isAuthenticated = false;
    notifyListeners();
    print('👤 Signed out');
  }

  // Helper for error messages
  String _getErrorMessage(String code) {
    switch (code) {
      // Current Firebase projects report a wrong password OR unknown email as
      // "invalid-credential".
      case 'invalid-credential':
      case 'INVALID_LOGIN_CREDENTIALS':
      case 'wrong-password':
      case 'user-not-found':
        return 'Incorrect email or password. Please try again.';
      case 'invalid-email':
        return 'That email address is not valid.';
      case 'user-disabled':
        return 'This account has been disabled. Please contact support.';
      case 'email-already-in-use':
        return 'An account with this email already exists. Sign in instead.';
      case 'weak-password':
        return 'Choose a stronger password with at least 6 characters.';
      case 'operation-not-allowed':
        return 'Email sign-in is not available right now.';
      case 'network-request-failed':
        return 'No internet connection. Check your network and try again.';
      case 'too-many-requests':
        return 'Too many attempts. Please wait a few minutes and try again.';
      default:
        return 'Something went wrong ($code). Please try again.';
    }
  }

  @override
  void dispose() {
    super.dispose();
  }
}
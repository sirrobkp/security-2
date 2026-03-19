import 'package:securevision_flutter/models/phone_number.dart';

class UserModel {
  final String uid;
  final String email;
  final String? displayName;  // Made nullable
  final String? photoURL;      // Made nullable
  final String? phoneNumber;   // Made nullable
  final bool isSubscribed;
  final DateTime? subscriptionExpiry;
  final List<PhoneNumber> emergencyContacts;
  final Map<String, dynamic> settings;

  UserModel({
    required this.uid,
    required this.email,
    this.displayName,
    this.photoURL,
    this.phoneNumber,
    this.isSubscribed = false,
    this.subscriptionExpiry,
    this.emergencyContacts = const [],
    this.settings = const {},
  });

  Map<String, dynamic> toJson() => {
    'uid': uid,
    'email': email,
    'displayName': displayName,
    'photoURL': photoURL,
    'phoneNumber': phoneNumber,
    'isSubscribed': isSubscribed,
    'subscriptionExpiry': subscriptionExpiry?.toIso8601String(),
    'emergencyContacts': emergencyContacts.map((e) => e.toJson()).toList(),
    'settings': settings,
  };

  factory UserModel.fromJson(Map<String, dynamic> json) {
    return UserModel(
      uid: json['uid'] ?? '',
      email: json['email'] ?? '',
      displayName: json['displayName'], // Can be null
      photoURL: json['photoURL'],       // Can be null
      phoneNumber: json['phoneNumber'], // Can be null
      isSubscribed: json['isSubscribed'] ?? false,
      subscriptionExpiry: json['subscriptionExpiry'] != null
          ? DateTime.parse(json['subscriptionExpiry'])
          : null,
      emergencyContacts: (json['emergencyContacts'] as List? ?? [])
          .map((e) => PhoneNumber.fromJson(e))
          .toList(),
      settings: json['settings'] ?? {},
    );
  }
}
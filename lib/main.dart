// ignore_for_file: unused_import
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:securevision_flutter/widgets/subscription_guard.dart';
import 'screens/home_screen.dart';
import 'screens/auth/login_screen.dart';
import 'screens/auth/signup_screen.dart';
import 'screens/auth/forgot_password_screen.dart';
import 'screens/profile/profile_screen.dart';
import 'screens/subscription/subscription_screen.dart';
import 'providers/app_state.dart';
import 'providers/detection_provider.dart';
import 'providers/auth_provider.dart';
import 'providers/subscription_provider.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, TargetPlatform;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  try {
    // Initialize Firebase
    FirebaseOptions options;
  
    if (Platform.isAndroid) {
      options = const FirebaseOptions(
        apiKey: "AIzaSyDB1ea1vGht1gnddHy5M4S9qRc-tBKliaU",
        appId: "1:423372568952:android:c1ed16b2826160077c308d",
        messagingSenderId: "423372568952",
        projectId: "polis-ce2cb",
        storageBucket: "polis-ce2cb.firebasestorage.app",
      );
    } else if (Platform.isIOS) {
      options = const FirebaseOptions(
        apiKey: "AIzaSyAVxvGeQT_tlKSl-9POnJcahbhtfYD5aPc",
        appId: "1:423372568952:ios:c6245e703e6f17a57c308d",
        messagingSenderId: "423372568952",
        projectId: "polis-ce2cb",
        storageBucket: "polis-ce2cb.firebasestorage.app",
        iosBundleId: "com.example.securevision",
      );
    } else if (Platform.isMacOS) {
      options = const FirebaseOptions(
        apiKey: "AIzaSyAVxvGeQT_tlKSl-9POnJcahbhtfYD5aPc",
        appId: "1:423372568952:ios:c6245e703e6f17a57c308d",
        messagingSenderId: "423372568952",
        projectId: "polis-ce2cb",
        storageBucket: "polis-ce2cb.firebasestorage.app",
      );
    } else {
      throw Exception("Unsupported platform");
    }
    
    await Firebase.initializeApp(options: options);
    
    print('✅ Firebase initialized');
  } catch (e) {
    print('❌ Firebase initialization error: $e');
  }

  if (defaultTargetPlatform == TargetPlatform.android) {
    print("⚙️ Applying Android-specific Firestore settings...");
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      host: 'firestore.googleapis.com',
      sslEnabled: true,
    );
    print("✅ Android Firestore settings applied.");
  }

  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF0a0e1a),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppState()),
        ChangeNotifierProvider(create: (_) => DetectionProvider()),
        ChangeNotifierProvider(create: (_) => AuthProvider()),
        ChangeNotifierProvider(create: (_) => SubscriptionProvider()),
      ],
      child: Consumer<DetectionProvider>(
        builder: (context, detectionProvider, child) {
          // Initialize SOS listener IMMEDIATELY when app loads
          WidgetsBinding.instance.addPostFrameCallback((_) {
            detectionProvider.initVolumeListener();
          });
          return MaterialApp(
            title: 'SecureVision',
            debugShowCheckedModeBanner: false,
            theme: ThemeData(
              useMaterial3: true,
              brightness: Brightness.dark,
              scaffoldBackgroundColor: const Color(0xFF0a0e1a),
              primaryColor: const Color(0xFF3b82f6),
              colorScheme: const ColorScheme.dark(
                primary: Color(0xFF3b82f6),
                secondary: Color(0xFF2563eb),
                surface: Color(0xFF111827),
              ),
            ),
            initialRoute: '/',
            routes: {
              '/': (context) => const AuthWrapper(),
              '/login': (context) => const LoginScreen(),
              '/signup': (context) => const SignUpScreen(),
              '/forgot-password': (context) => const ForgotPasswordScreen(),
              '/profile': (context) => const ProfileScreen(),
            },
          );
        },
      ),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool _isInitialized = false;

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    await authProvider.checkAuthState();
    
    if (mounted) {
      setState(() {
        _isInitialized = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    
    if (!_isInitialized || authProvider.isLoading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(
                color: Color(0xFF3b82f6),
              ),
              SizedBox(height: 16),
              Text(
                'Loading Nixx Ai...',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
    }
    
    if (authProvider.isAuthenticated) {
      return const SubscriptionGuard(
        requiresSubscription: true,
        child: HomeScreen(),
      );
    } else {
      return const LoginScreen();
    }
  }
}



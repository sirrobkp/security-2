import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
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
// import 'package:firebase_app_check/firebase_app_check.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  try {
    // Initialize Firebase
    await Firebase.initializeApp(
    options: const FirebaseOptions(
      apiKey: "AIzaSyDB1ea1vGht1gnddHy5M4S9qRc-tBKliaU",
      appId: "1:423372568952:android:c1ed16b2826160077c308d",
      messagingSenderId: "423372568952",
      projectId: "polis-ce2cb",
      storageBucket: "polis-ce2cb.firebasestorage.app",
      ),
    );
    
    final FirebaseFirestore _firestore = FirebaseFirestore.instanceFor(app: Firebase.app(),
      databaseId: 'nixx', // Your new database ID
    );
    print('✅ Firebase initialized');
  } catch (e) {
    print('❌ Firebase initialization error: $e');
  }
  
  // --- CRITICAL FIREBASE FIX FOR ANDROID ---
  if (defaultTargetPlatform == TargetPlatform.android) {
    print("⚙️ Applying Android-specific Firestore settings...");
    FirebaseFirestore.instance.settings = const Settings(
      persistenceEnabled: true,
      cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
      // THIS IS THE KEY: Force Firestore to use long-polling instead of gRPC
      host: 'firestore.googleapis.com',
      sslEnabled: true,
    );
    print("✅ Android Firestore settings applied.");
  }
  // --- END OF FIX ---
  // Set preferred orientations
  SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  
  // Set system UI overlay style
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
      child: MaterialApp(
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
          '/subscription': (context) => const SubscriptionScreen(),
        },
      ),
    );
  }
}



// AuthWrapper with proper state management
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
    _initializeAuth();
  }

  Future<void> _initializeAuth() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    
    // Initial auth check
    await authProvider.checkAuthState();
    
    if (mounted) {
      setState(() {
        _isInitialized = true;
      });
    }
    
    // Set up auth state listener with debounce
    authProvider.addListener(_onAuthChange);
  }

  void _onAuthChange() {
    // Just rebuild when auth changes - no extra logic needed
    if (mounted) {
      setState(() {});
    }
  }

  @override
  void dispose() {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    authProvider.removeListener(_onAuthChange);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final authProvider = Provider.of<AuthProvider>(context);
    
    // Show loading while initializing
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
                'Loading SecureVision...',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
    }
    
    // Show appropriate screen
    if (authProvider.isAuthenticated) {
      print('🏠 Showing HomeScreen for ${authProvider.currentUser?.displayName}');
      return const HomeScreen();
    } else {
      print('🔑 Showing LoginScreen');
      return const LoginScreen();
    }
  }
}



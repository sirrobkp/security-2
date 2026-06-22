import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:securevision_flutter/screens/upgrade_screen.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/header.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/subscription_guard.dart';
import 'monitor_tab.dart';
import 'alerts_tab.dart';
import 'settings_tab.dart';
import 'profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final detectionProvider = context.read<DetectionProvider>();
      final appState = context.read<AppState>();
      
      // Initialize services
      await detectionProvider.initializeServices();
      detectionProvider.setAppState(appState);
      
      // Load detection models FIRST
      await detectionProvider.initializeModels();
      
      // Initialize camera
      await detectionProvider.initCamera();
      
      // Auto-start camera and detection if in home mode
      if (appState.isHomeMode) {
        await detectionProvider.startCamera();
        detectionProvider.startDetection();
      } else if (appState.isStreetMode) {
        await detectionProvider.startCamera();
        // Street mode uses sensors, not camera detection
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubscriptionGuard(
      requiresSubscription: true,
      child: Consumer2<AppState, AuthProvider>(
        builder: (context, appState, authProvider, child) {
          return Scaffold(
            body: Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF0a0e1a),
                    Color(0xFF111827),
                    Color(0xFF1e3a8a),
                  ],
                ),
              ),
              child: SafeArea(
                bottom: false,
                child: Column(
                  children: [
                    Header(
                      isConnected: appState.isConnected,
                      user: authProvider.currentUser,
                      onMenuClick: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (context) => const ProfileScreen(),
                          ),
                        );
                      },
                    ),
                    
                    Expanded(
                      child: _buildCurrentTab(appState.activeTab),
                    ),
                    
                    BottomNav(
                      activeTab: appState.activeTab,
                      onTabChange: (tab) => appState.setActiveTab(tab),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildCurrentTab(String activeTab) {
    switch (activeTab) {
      case 'monitor':
        return const MonitorTab();
      case 'alerts':
        return const AlertsTab();
      case 'settings':
        return const SettingsTab();
      case 'upgrade':  
        return SubscriptionGuard(
          requiresSubscription: false,
          child: const UpgradeScreen(), // You'll need to create this or reuse the plan selection
        );
      default:
        return const MonitorTab();
    }
  }
}
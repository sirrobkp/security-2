import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
// import 'package:securevision_flutter/screens/admin_panel_screen.dart';
import 'package:securevision_flutter/screens/upgrade_screen.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/header.dart';
import '../widgets/bottom_nav.dart';
import '../widgets/subscription_guard.dart';
import 'monitor_tab.dart';
import 'alerts_tab.dart';
import 'profile/profile_screen.dart';
import 'package:securevision_flutter/screens/settings_tab.dart';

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
      final authProvider = context.read<AuthProvider>();
      
      // initializeServices() already does everything needed, in order:
      // camera permission -> initCamera() -> model isolate -> callbacks.
      // (DON'T start camera or detection here.)
      // Calling initializeModels()/initCamera() again afterwards re-spawned the
      // isolate and replaced/disposed the CameraController, which could blank
      // the preview and reset isCameraStarted if Start Camera was tapped meanwhile.
      await detectionProvider.initializeServices();
      detectionProvider.setAppState(appState);
      // Needed to tag fire-approval requests with the owner of this device.
      detectionProvider.setCurrentUserId(authProvider.currentUser?.uid);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SubscriptionGuard(
      requiresSubscription: true,
      child: Consumer2<AppState, AuthProvider>(
        builder: (context, appState, authProvider, child) {
          return Scaffold(
            // The page runs to the bottom of the screen, behind the floating bar.
            extendBody: true,
            bottomNavigationBar: BottomNav(
              activeTab: appState.activeTab,
              onTabChange: (tab) => appState.setActiveTab(tab),
            ),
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
        return const UpgradeScreen();
      case 'chat':
        return const ProfileScreen();
      default:
        return const MonitorTab();
    }
  }
}
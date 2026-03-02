import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../providers/detection_provider.dart';
import '../providers/auth_provider.dart';
import '../widgets/header.dart';
import '../widgets/bottom_nav.dart';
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
    // Initialize detection provider after build
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final detectionProvider = context.read<DetectionProvider>();
      final appState = context.read<AppState>();
      
      detectionProvider.initialize();
      detectionProvider.setAppState(appState);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<AppState, AuthProvider>(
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
              child: Column(
                children: [
                  // Header - fixed height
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
                  
                  // Expanded content area - takes remaining space
                  Expanded(
                    flex: 1,
                    child: _buildCurrentTab(appState.activeTab),
                  ),
                  
                  // BottomNav - fixed height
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
    );
  }

  Widget _buildCurrentTab(String activeTab) {
    // Return the appropriate tab WITHOUT an extra SingleChildScrollView
    // Let the tabs themselves handle their own scrolling
    switch (activeTab) {
      case 'monitor':
        return const MonitorTab();
      case 'alerts':
        return const AlertsTab();
      case 'settings':
        return const SettingsTab();
      default:
        return const MonitorTab();
    }
  }
}
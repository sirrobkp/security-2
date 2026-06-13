import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state.dart';
import '../widgets/alert_history_item.dart';

class AlertsTab extends StatefulWidget {
  const AlertsTab({super.key});

  @override
  State<AlertsTab> createState() => _AlertsTabState();
}

class _AlertsTabState extends State<AlertsTab> {
  @override
  void initState() {
    super.initState();
    // Mark alerts as read and dismiss current threat when user views the Alerts tab
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final appState = Provider.of<AppState>(context, listen: false);
      
      // Mark alerts as read (clears the badge)
      if (appState.unreadAlertCount > 0) {
        appState.markAlertsAsRead();
        print('📋 Alerts tab viewed - marking all alerts as read');
      }
      
      // DISMISS THE CURRENT THREAT - Removes red border and rectangle
      if (appState.currentThreat != null) {
        appState.dismissCurrentThreat();
        print('🔴 Threat dismissed - camera view');
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, appState, child) {
        return SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Alert History',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${appState.alertHistory.length} total alerts',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.5),
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 24),
              
              if (appState.alertHistory.isEmpty)
                Center(
                  child: Column(
                    children: [
                      const SizedBox(height: 60),
                      Container(
                        width: 80,
                        height: 80,
                        decoration: BoxDecoration(
                          color: const Color(0xFF22c55e).withOpacity(0.2),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_circle,
                          size: 40,
                          color: Color(0xFF4ade80),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'No Alerts',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.7),
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'All systems secure',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.4),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                )
              else
                ...appState.alertHistory.map((alert) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: AlertHistoryItem(alert: alert),
                  );
                }),
            ],
          ),
        );
      },
    );
  }
}
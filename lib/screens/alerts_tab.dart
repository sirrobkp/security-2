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

  /// Deleting is permanent (alert + snapshot image), so always confirm first.
  Future<bool> _confirmDelete({
    required String title,
    required String message,
    required String confirmLabel,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1e293b),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(
          message,
          style: TextStyle(color: Colors.white.withOpacity(0.7)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              confirmLabel,
              style: const TextStyle(color: Color(0xFFef4444)),
            ),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Widget _buildEmptyState() {
    return Center(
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
    );
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, appState, child) {
        final alerts = appState.alertHistory;

        // CustomScrollView + a builder SliverList: only the alerts that are
        // actually on screen get built. With a permanent history, building
        // every item up front (each with its snapshot image) would load the
        // whole history into memory at once.
        return CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Alert History',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        if (alerts.isNotEmpty)
                          TextButton.icon(
                            onPressed: () async {
                              final ok = await _confirmDelete(
                                title: 'Delete all alerts?',
                                message:
                                    'This permanently deletes all ${alerts.length} alerts and their snapshots from this device. This cannot be undone.',
                                confirmLabel: 'Delete all',
                              );
                              if (ok) {
                                await appState.clearAlertHistory();
                              }
                            },
                            icon: const Icon(
                              Icons.delete_sweep_outlined,
                              size: 18,
                              color: Color(0xFFef4444),
                            ),
                            label: const Text(
                              'Clear all',
                              style: TextStyle(color: Color(0xFFef4444)),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${alerts.length} total alerts',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.5),
                        fontSize: 14,
                      ),
                    ),
                    if (alerts.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Saved on this device until you delete them · swipe left to delete one',
                        style: TextStyle(
                          color: Colors.white.withOpacity(0.35),
                          fontSize: 11,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
            if (alerts.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: _buildEmptyState(),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                sliver: SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (context, index) {
                      if (index >= alerts.length) return null;
                      final alert = alerts[index];
                      return Dismissible(
                        key: ValueKey<String>(alert.id),
                        direction: DismissDirection.endToStart,
                        confirmDismiss: (_) => _confirmDelete(
                          title: 'Delete this alert?',
                          message:
                              'This permanently deletes the alert and its snapshot from this device.',
                          confirmLabel: 'Delete',
                        ),
                        onDismissed: (_) {
                          appState.deleteAlert(alert.id);
                        },
                        background: Container(
                          // Same bottom margin as the item's spacing, so the
                          // red swipe background matches the card's height.
                          margin: const EdgeInsets.only(bottom: 12),
                          alignment: Alignment.centerRight,
                          padding: const EdgeInsets.only(right: 24),
                          decoration: BoxDecoration(
                            color: const Color(0xFFef4444).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(
                            Icons.delete_outline,
                            color: Color(0xFFef4444),
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: AlertHistoryItem(alert: alert),
                        ),
                      );
                    },
                    childCount: alerts.length,
                    // Lets Flutter keep each item's identity (and any state
                    // inside it) when an alert above it is deleted, instead
                    // of rebuilding everything by position.
                    findChildIndexCallback: (Key key) {
                      if (key is! ValueKey<String>) return null;
                      final index = alerts.indexWhere((a) => a.id == key.value);
                      return index < 0 ? null : index;
                    },
                  ),
                ),
              ),
            // Lets the last alert scroll clear of the floating bar.
            SliverToBoxAdapter(
              child: SizedBox(height: MediaQuery.of(context).padding.bottom),
            ),
          ],
        );
      },
    );
  }
}

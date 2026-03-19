import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import '../../providers/auth_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../widgets/profile/profile_header.dart';
import '../../widgets/profile/profile_menu_item.dart';
import 'edit_profile_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    _refreshSubscription();
  }

  Future<void> _refreshSubscription() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final subProvider = Provider.of<SubscriptionProvider>(context, listen: false);
    
    if (authProvider.isAuthenticated) {
      await subProvider.loadSubscription(authProvider.currentUser!.uid);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<AuthProvider, SubscriptionProvider>(
      builder: (context, authProvider, subscriptionProvider, child) {
        final user = authProvider.currentUser;
        
        if (user == null) {
          return const SizedBox.shrink();
        }

        return Scaffold(
          body: Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF0a0e1a),
                  Color(0xFF111827),
                ],
              ),
            ),
            child: SafeArea(
              child: RefreshIndicator(
                onRefresh: _refreshSubscription,
                color: const Color(0xFF3b82f6),
                backgroundColor: const Color(0xFF1f2937),
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      // Custom App Bar with Back Button and Refresh
                      Row(
                        children: [
                          IconButton(
                            onPressed: () => Navigator.pop(context),
                            icon: Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: Colors.white.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Icon(
                                Icons.arrow_back,
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          const Text(
                            'Profile',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const Spacer(),
                          IconButton(
                            onPressed: _refreshSubscription,
                            icon: Icon(
                              Icons.refresh,
                              color: Colors.white.withOpacity(0.7),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // Profile Header
                      ProfileHeader(
                        name: user.displayName ?? 'User',
                        email: user.email,
                        photoURL: user.photoURL,
                        isSubscribed: subscriptionProvider.hasActiveSubscription,
                        subscriptionExpiry: subscriptionProvider.currentSubscription?.expiryDate,
                        maxCameras: subscriptionProvider.maxAllowedCameras, // This is correct
                        tierName: _getTierName(subscriptionProvider.maxAllowedCameras), // This is correct
                        onEditPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const EditProfileScreen(),
                            ),
                          ).then((_) => _refreshSubscription());
                        },
                      ),
                      const SizedBox(height: 24),

                      // Subscription Status Card
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            colors: subscriptionProvider.hasActiveSubscription
                                ? [const Color(0xFF22c55e), const Color(0xFF16a34a)]
                                : [const Color(0xFFf97316), const Color(0xFFea580c)],
                          ),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: (subscriptionProvider.hasActiveSubscription
                                  ? const Color(0xFF22c55e)
                                  : const Color(0xFFf97316))
                                  .withOpacity(0.3),
                              blurRadius: 20,
                              offset: const Offset(0, 10),
                            ),
                          ],
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.all(12),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Icon(
                                    subscriptionProvider.hasActiveSubscription
                                        ? Icons.verified
                                        : Icons.warning,
                                    color: Colors.white,
                                    size: 24,
                                  ),
                                ),
                                const SizedBox(width: 16),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        subscriptionProvider.hasActiveSubscription
                                            ? '${_getTierName(subscriptionProvider.maxAllowedCameras)} ACTIVE'
                                            : 'No Active Subscription',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      if (subscriptionProvider.hasActiveSubscription) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '${subscriptionProvider.maxAllowedCameras} Camera${subscriptionProvider.maxAllowedCameras > 1 ? 's' : ''}',
                                          style: TextStyle(
                                            color: Colors.white.withOpacity(0.9),
                                            fontSize: 12,
                                          ),
                                        ),
                                        if (subscriptionProvider.currentSubscription?.expiryDate != null)
                                          Text(
                                            'Expires: ${_formatDate(subscriptionProvider.currentSubscription!.expiryDate)}',
                                            style: TextStyle(
                                              color: Colors.white.withOpacity(0.9),
                                              fontSize: 12,
                                            ),
                                          ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),

                      // Menu Items
                      Container(
                        decoration: BoxDecoration(
                          color: const Color(0xFF111827).withOpacity(0.5),
                          borderRadius: BorderRadius.circular(24),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.05),
                          ),
                        ),
                        child: Column(
                          children: [
                            ProfileMenuItem(
                              icon: Icons.person_outline,
                              label: 'Edit Profile',
                              onTap: () {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => const EditProfileScreen(),
                                  ),
                                ).then((_) => _refreshSubscription());
                              },
                            ),
                            ProfileMenuItem(
                              icon: Icons.notifications_outlined,
                              label: 'Emergency Contacts',
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Coming soon!'),
                                    backgroundColor: Color(0xFFf97316),
                                  ),
                                );
                              },
                            ),
                            ProfileMenuItem(
                              icon: Icons.security_outlined,
                              label: 'Security Settings',
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Coming soon!'),
                                    backgroundColor: Color(0xFFf97316),
                                  ),
                                );
                              },
                            ),
                            ProfileMenuItem(
                              icon: Icons.history_outlined,
                              label: 'Alert History',
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Coming soon!'),
                                    backgroundColor: Color(0xFFf97316),
                                  ),
                                );
                              },
                            ),
                            ProfileMenuItem(
                              icon: Icons.help_outline,
                              label: 'Help & Support',
                              onTap: () {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text('Coming soon!'),
                                    backgroundColor: Color(0xFFf97316),
                                  ),
                                );
                              },
                            ),
                            ProfileMenuItem(
                              icon: Icons.logout,
                              label: 'Sign Out',
                              isDestructive: true,
                              onTap: () async {
                                final confirm = await _showLogoutDialog(context);
                                if (confirm) {
                                  await authProvider.signOut();
                                  if (context.mounted) {
                                    Navigator.pushReplacementNamed(context, '/');
                                  }
                                }
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  String _formatDate(DateTime date) {
    return '${date.day}/${date.month}/${date.year}';
  }

  String _getTierName(int maxCameras) {
    switch (maxCameras) {
      case 1:
        return 'BASIC';
      case 4:
        return 'PRO';
      case 8:
        return 'ENTERPRISE';
      default:
        return 'FREE';
    }
  }

  Future<bool> _showLogoutDialog(BuildContext context) async {
    return await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF1f2937),
        title: const Text(
          'Sign Out',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'Are you sure you want to sign out?',
          style: TextStyle(color: Colors.white.withOpacity(0.8)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text(
              'Cancel',
              style: TextStyle(color: Color(0xFF9ca3af)),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFef4444),
            ),
            child: const Text('Sign Out'),
          ),
        ],
      ),
    ) ??
    false;
  }
}
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../../models/subscription_model.dart';
import '../../providers/app_state.dart';
import '../../providers/auth_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../widgets/profile/profile_header.dart';
import '../../widgets/profile/profile_menu_item.dart';
import 'edit_profile_screen.dart';
import 'emergency_contacts_screen.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh());
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    final user = context.read<AuthProvider>().currentUser;
    if (user == null) return;
    final subscriptions = context.read<SubscriptionProvider>();
    await subscriptions.loadSubscription(user.uid);
    await subscriptions.loadLatestRequest(user.uid);
  }

  /// Switches the home screen to one of its tabs and closes the profile.
  void _openTab(String tab) {
    context.read<AppState>().setActiveTab(tab);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _open(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().currentUser;
    final subscriptions = context.watch<SubscriptionProvider>();
    final unread = context.watch<AppState>().unreadAlertCount;

    if (user == null) return const SizedBox.shrink();

    final plan = subscriptions.hasActiveSubscription ? subscriptions.currentSubscription : null;
    final name = (user.displayName?.trim().isNotEmpty ?? false) ? user.displayName!.trim() : 'User';

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF172554), Color(0xFF0a0e1a), Color(0xFF0a0e1a)],
          ),
        ),
        child: SafeArea(
          child: RefreshIndicator(
            onRefresh: _refresh,
            child: ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              children: [
                Row(
                  children: [
                    if (Navigator.canPop(context))
                      IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.arrow_back, color: Colors.white),
                      ),
                    const SizedBox(width: 8),
                    const Text('Profile', style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                  ],
                ),
                const SizedBox(height: 16),
                ProfileHeader(
                  name: name,
                  email: user.email,
                  photoURL: user.photoURL,
                  planName: plan?.displayName,
                  onEditPressed: () => _open(const EditProfileScreen()),
                ),
                const SizedBox(height: 22),
                _planCard(plan, subscriptions),
                const SizedBox(height: 22),
                ProfileMenuSection(
                  title: 'Security',
                  children: [
                    ProfileMenuItem(
                      icon: LucideIcons.video,
                      label: 'Live Monitor',
                      subtitle: 'Watch your camera and detection',
                      onTap: () => _openTab('monitor'),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.bell,
                      label: 'Alerts',
                      subtitle: 'History of detected threats',
                      color: const Color(0xFFfb923c),
                      badge: unread,
                      onTap: () => _openTab('alerts'),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.phone,
                      label: 'Emergency Contacts',
                      subtitle: 'Who receives your alerts',
                      color: const Color(0xFF4ade80),
                      onTap: () => _open(const EmergencyContactsScreen()),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.settings,
                      label: 'Settings',
                      subtitle: 'Camera source and alert options',
                      color: const Color(0xFFa78bfa),
                      onTap: () => _openTab('settings'),
                    ),
                  ],
                ),
                ProfileMenuSection(
                  title: 'Account',
                  children: [
                    ProfileMenuItem(
                      icon: LucideIcons.user,
                      label: 'Edit Profile',
                      subtitle: 'Name, phone number and photo',
                      onTap: () => _open(const EditProfileScreen()),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.crown,
                      label: 'Plans',
                      subtitle: 'View or change your plan',
                      color: const Color(0xFFfacc15),
                      onTap: () => _openTab('upgrade'),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.lock,
                      label: 'Change Password',
                      subtitle: 'Get a reset link by email',
                      onTap: () => _changePassword(user.email),
                    ),
                    ProfileMenuItem(
                      icon: LucideIcons.logOut,
                      label: 'Sign Out',
                      subtitle: 'Sign out of this device',
                      color: const Color(0xFFf87171),
                      onTap: _signOut,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _planCard(SubscriptionModel? plan, SubscriptionProvider subscriptions) {
    final pending = subscriptions.pendingRequest;
    final String title;
    final String detail;
    double? remaining;

    if (plan != null) {
      final days = (plan.expiryDate.difference(DateTime.now()).inHours / 24).ceil();
      final cameras = plan.maxCameras == 1 ? '1 camera' : '${plan.maxCameras} cameras';
      final date = '${plan.expiryDate.day}/${plan.expiryDate.month}/${plan.expiryDate.year}';
      title = '${plan.displayName} plan';
      detail = '$cameras · $days ${days == 1 ? 'day' : 'days'} left · until $date';
      remaining = (days / 30).clamp(0.0, 1.0).toDouble();
    } else {
      title = 'No active plan';
      detail = 'Choose a plan to use the app.';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: plan != null
              ? const [Color(0xFF2563eb), Color(0xFF7C3AED)]
              : const [Color(0xFFea580c), Color(0xFFc2410c)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('CURRENT SUBSCRIPTION',
              style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
          const SizedBox(height: 8),
          Text(title, style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          Text(detail, style: const TextStyle(color: Colors.white, fontSize: 13)),
          if (remaining != null) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: remaining,
                minHeight: 6,
                color: Colors.white,
                backgroundColor: Colors.white24,
              ),
            ),
          ],
          if (pending != null) ...[
            const SizedBox(height: 12),
            Text(
              'Payment for the ${SubscriptionModel.nameOf(pending.tier)} plan is awaiting confirmation.',
              style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _changePassword(String email) async {
    final send = await _confirm('Change password', 'Send a password reset link to $email?', 'Send link');
    if (!send || !mounted) return;
    final auth = context.read<AuthProvider>();
    final messenger = ScaffoldMessenger.of(context);
    final sent = await auth.resetPassword(email);
    messenger.showSnackBar(SnackBar(
      content: Text(sent ? 'Reset link sent. Check your email.' : auth.errorMessage ?? 'Could not send the email.'),
      backgroundColor: sent ? const Color(0xFF16a34a) : const Color(0xFFdc2626),
    ));
  }

  Future<void> _signOut() async {
    final yes = await _confirm('Sign out', 'Are you sure you want to sign out?', 'Sign Out');
    if (!yes || !mounted) return;
    final auth = context.read<AuthProvider>();
    final navigator = Navigator.of(context);
    context.read<AppState>().setActiveTab('monitor');
    await auth.signOut();
    navigator.popUntil((route) => route.isFirst);
  }

  Future<bool> _confirm(String title, String message, String action) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: const Color(0xFF1f2937),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(message, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: Text(action)),
        ],
      ),
    );
    return result ?? false;
  }
}

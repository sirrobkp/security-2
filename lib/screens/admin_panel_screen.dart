import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../providers/admin_provider.dart';
import '../models/subscription_model.dart';
import '../models/fire_review_request.dart';

/// A standalone mini app for admins to remotely activate/deactivate any
/// user's subscription, and to approve/reject pending bank-transfer
/// payment requests submitted from the Upgrade screen.
///
/// Wire this up behind an admin-only route/guard before shipping.
class AdminPanelScreen extends StatefulWidget {
  const AdminPanelScreen({super.key});

  @override
  State<AdminPanelScreen> createState() => _AdminPanelScreenState();
}

class _AdminPanelScreenState extends State<AdminPanelScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final AdminProvider _admin;
  final TextEditingController _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _admin = Provider.of<AdminProvider>(context, listen: false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _admin.loadUsers();
      _admin.loadPendingRequests();
      _admin.startFireReviewListener(); // live fire/smoke reviews
    });
  }

  @override
  void dispose() {
    _admin.stopFireReviewListener();
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final admin = Provider.of<AdminProvider>(context, listen: false);
    await Future.wait([admin.loadUsers(), admin.loadPendingRequests()]);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0a0e1a), Color(0xFF111827)],
          ),
        ),
        child: SafeArea(
          child: Column(
            children: [
              _buildHeader(),
              _buildTabBar(),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _UsersTab(query: _query, onChanged: _refresh),
                    const _RequestsTab(),
                    const _FireReviewsTab(),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFf97316).withOpacity(0.15),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(LucideIcons.shieldCheck, color: Color(0xFFf97316), size: 22),
          ),
          const SizedBox(width: 14),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Admin Console',
                    style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold)),
                SizedBox(height: 2),
                Text('Activate & deactivate subscriptions remotely',
                    style: TextStyle(color: Colors.white70, fontSize: 12.5)),
              ],
            ),
          ),
          Consumer<AdminProvider>(
            builder: (context, admin, _) {
              return GestureDetector(
                onTap: _refresh,
                child: Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: admin.isLoading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white70),
                        )
                      : const Icon(LucideIcons.refreshCw, size: 16, color: Colors.white70),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.05),
          borderRadius: BorderRadius.circular(14),
        ),
        child: TabBar(
          controller: _tabController,
          indicator: BoxDecoration(
            gradient: const LinearGradient(colors: [Color(0xFF3b82f6), Color(0xFF7C3AED)]),
            borderRadius: BorderRadius.circular(10),
          ),
          dividerColor: Colors.transparent,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white38,
          labelStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          tabs: [
            const Tab(text: 'Users'),
            Consumer<AdminProvider>(
              builder: (context, admin, _) => Tab(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Requests'),
                    if (admin.pendingCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFef4444),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('${admin.pendingCount}',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Consumer<AdminProvider>(
              builder: (context, admin, _) => Tab(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Text('Fire'),
                    if (admin.fireReviewCount > 0) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: const Color(0xFFef4444),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text('${admin.fireReviewCount}',
                            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Users tab
// ---------------------------------------------------------------------------

class _UsersTab extends StatefulWidget {
  final String query;
  final Future<void> Function() onChanged;
  const _UsersTab({required this.query, required this.onChanged});

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  final TextEditingController _search = TextEditingController();
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    return Consumer<AdminProvider>(
      builder: (context, admin, _) {
        final users = admin.users.where((u) {
          if (_filter.isEmpty) return true;
          return u.email.toLowerCase().contains(_filter.toLowerCase());
        }).toList();

        return RefreshIndicator(
          color: const Color(0xFF3b82f6),
          onRefresh: () => admin.loadUsers(),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.search, size: 16, color: Colors.white.withOpacity(0.4)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _search,
                          onChanged: (v) => setState(() => _filter = v),
                          style: const TextStyle(color: Colors.white, fontSize: 13),
                          decoration: InputDecoration(
                            hintText: 'Search by email…',
                            hintStyle: TextStyle(color: Colors.white.withOpacity(0.3), fontSize: 13),
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(vertical: 12),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: admin.isLoading && users.isEmpty
                    ? const Center(child: CircularProgressIndicator(color: Color(0xFF3b82f6)))
                    : users.isEmpty
                        ? Center(
                            child: Text('No users found',
                                style: TextStyle(color: Colors.white.withOpacity(0.4))),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                            itemCount: users.length,
                            itemBuilder: (context, i) => _UserCard(user: users[i]),
                          ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _UserCard extends StatelessWidget {
  final AdminUserSummary user;
  const _UserCard({required this.user});

  Color get _tierColor {
    switch (user.tier) {
      case SubscriptionTier.free:
        return const Color(0xFF64748b);
      case SubscriptionTier.basic:
        return const Color(0xFF3b82f6);
      case SubscriptionTier.pro:
        return const Color(0xFF7C3AED);
      case SubscriptionTier.enterprise:
        return const Color(0xFFf97316);
    }
  }

  bool get _isActive => user.isSubscribed && !user.isExpired && user.tier != SubscriptionTier.free;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: _isActive ? _tierColor.withOpacity(0.35) : Colors.white.withOpacity(0.08),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: _tierColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Icon(
                  _isActive ? LucideIcons.crown : LucideIcons.user,
                  size: 18,
                  color: _tierColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      user.email,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      user.expiryDate != null
                          ? (user.isExpired
                              ? 'Expired ${_fmtDate(user.expiryDate!)}'
                              : 'Renews ${_fmtDate(user.expiryDate!)}')
                          : 'No active period',
                      style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _tierColor.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  SubscriptionModel.fromTier(userId: '', tier: user.tier, paymentMethod: '').displayName,
                  style: TextStyle(color: _tierColor, fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  label: 'Activate',
                  icon: LucideIcons.zap,
                  color: const Color(0xFF22c55e),
                  filled: !_isActive,
                  onTap: () => _showActivateSheet(context),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ActionButton(
                  label: 'Deactivate',
                  icon: LucideIcons.powerOff,
                  color: const Color(0xFFef4444),
                  filled: _isActive,
                  onTap: !_isActive ? null : () => _confirmDeactivate(context),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _fmtDate(DateTime d) => '${d.day}/${d.month}/${d.year}';

  void _showActivateSheet(BuildContext context) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => _ActivateTierSheet(user: user),
    );
  }

  void _confirmDeactivate(BuildContext context) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF111827),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Deactivate subscription?', style: TextStyle(color: Colors.white, fontSize: 16)),
        content: Text(
          '${user.email} will lose Premium features immediately and drop to the Free plan.',
          style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel', style: TextStyle(color: Colors.white54)),
          ),
          TextButton(
            onPressed: () async {
              Navigator.pop(context);
              final admin = Provider.of<AdminProvider>(context, listen: false);
              final ok = await admin.deactivateSubscription(user.uid);
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(ok ? 'Subscription deactivated' : 'Failed to deactivate'),
                    backgroundColor: ok ? const Color(0xFF22c55e) : const Color(0xFFef4444),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: const Text('Deactivate', style: TextStyle(color: Color(0xFFef4444), fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

class _ActivateTierSheet extends StatelessWidget {
  final AdminUserSummary user;
  const _ActivateTierSheet({required this.user});

  @override
  Widget build(BuildContext context) {
    final tiers = [SubscriptionTier.basic, SubscriptionTier.pro, SubscriptionTier.enterprise];
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
      decoration: const BoxDecoration(
        color: Color(0xFF111827),
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              margin: const EdgeInsets.only(bottom: 18),
              decoration: BoxDecoration(color: Colors.white24, borderRadius: BorderRadius.circular(4)),
            ),
          ),
          Text('Activate plan for', style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12)),
          Text(user.email, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          ...tiers.map((t) {
            final price = SubscriptionModel.tierPrices[t] ?? 0;
            final cams = SubscriptionModel.tierCameraLimits[t] ?? 1;
            return GestureDetector(
              onTap: () async {
                Navigator.pop(context);
                final admin = Provider.of<AdminProvider>(context, listen: false);
                final ok = await admin.activateSubscription(userId: user.uid, tier: t);
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(ok ? 'Activated for ${user.email}' : 'Failed to activate'),
                      backgroundColor: ok ? const Color(0xFF22c55e) : const Color(0xFFef4444),
                      behavior: SnackBarBehavior.floating,
                    ),
                  );
                }
              },
              child: Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.white.withOpacity(0.08)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            SubscriptionModel.fromTier(userId: '', tier: t, paymentMethod: '').displayName,
                            style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                          Text('$cams camera${cams > 1 ? 's' : ''}',
                              style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11)),
                        ],
                      ),
                    ),
                    Text('TZS ${price.toStringAsFixed(0)}',
                        style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 8),
                    Icon(LucideIcons.chevronRight, size: 16, color: Colors.white.withOpacity(0.3)),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color color;
  final bool filled;
  final VoidCallback? onTap;

  const _ActionButton({
    required this.label,
    required this.icon,
    required this.color,
    required this.filled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null;
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: disabled
              ? Colors.white.withOpacity(0.03)
              : (filled ? color.withOpacity(0.15) : Colors.white.withOpacity(0.05)),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: disabled ? Colors.white.withOpacity(0.05) : color.withOpacity(0.3)),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 14, color: disabled ? Colors.white24 : color),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: disabled ? Colors.white24 : color,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Pending requests tab
// ---------------------------------------------------------------------------

class _RequestsTab extends StatelessWidget {
  const _RequestsTab();

  @override
  Widget build(BuildContext context) {
    return Consumer<AdminProvider>(
      builder: (context, admin, _) {
        return RefreshIndicator(
          color: const Color(0xFF3b82f6),
          onRefresh: () => admin.loadPendingRequests(),
          child: admin.isLoading && admin.pendingRequests.isEmpty
              ? const Center(child: CircularProgressIndicator(color: Color(0xFF3b82f6)))
              : admin.pendingRequests.isEmpty
                  ? ListView(
                      padding: const EdgeInsets.only(top: 120),
                      children: [
                        Icon(LucideIcons.inbox, size: 40, color: Colors.white.withOpacity(0.15)),
                        const SizedBox(height: 12),
                        Center(
                          child: Text('No pending requests',
                              style: TextStyle(color: Colors.white.withOpacity(0.4))),
                        ),
                      ],
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      itemCount: admin.pendingRequests.length,
                      itemBuilder: (context, i) => _RequestCard(request: admin.pendingRequests[i]),
                    ),
        );
      },
    );
  }
}

class _RequestCard extends StatelessWidget {
  final PaymentRequestModel request;
  const _RequestCard({required this.request});

  @override
  Widget build(BuildContext context) {
    final tierName = SubscriptionModel.fromTier(userId: '', tier: request.tier, paymentMethod: '').displayName;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFf97316).withOpacity(0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFf97316).withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: const Color(0xFFf97316).withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.clock, size: 16, color: Color(0xFFf97316)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(request.userEmail,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    Text('Wants $tierName · TZS ${request.amount.toStringAsFixed(0)}',
                        style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.04),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text('Ref: ${request.reference}',
                style: const TextStyle(color: Colors.white70, fontSize: 11.5, fontWeight: FontWeight.w600)),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  label: 'Reject',
                  icon: LucideIcons.x,
                  color: const Color(0xFFef4444),
                  filled: false,
                  onTap: () async {
                    final admin = Provider.of<AdminProvider>(context, listen: false);
                    await admin.rejectRequest(request);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ActionButton(
                  label: 'Approve & Activate',
                  icon: LucideIcons.check,
                  color: const Color(0xFF22c55e),
                  filled: true,
                  onTap: () async {
                    final admin = Provider.of<AdminProvider>(context, listen: false);
                    final ok = await admin.approveRequest(request);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok ? 'Approved and activated' : 'Failed to approve'),
                          backgroundColor: ok ? const Color(0xFF22c55e) : const Color(0xFFef4444),
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}


// ---------------------------------------------------------------------------
// Fire / smoke review tab
// ---------------------------------------------------------------------------

class _FireReviewsTab extends StatelessWidget {
  const _FireReviewsTab();

  @override
  Widget build(BuildContext context) {
    return Consumer<AdminProvider>(
      builder: (context, admin, _) {
        if (admin.fireReviews.isEmpty) {
          return ListView(
            padding: const EdgeInsets.only(top: 120),
            children: [
              Icon(LucideIcons.flame, size: 40, color: Colors.white.withOpacity(0.15)),
              const SizedBox(height: 12),
              Center(
                child: Text('No fire/smoke detections waiting for review',
                    style: TextStyle(color: Colors.white.withOpacity(0.4))),
              ),
            ],
          );
        }
        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          itemCount: admin.fireReviews.length,
          itemBuilder: (context, i) => _FireReviewCard(request: admin.fireReviews[i]),
        );
      },
    );
  }
}

class _FireReviewCard extends StatelessWidget {
  final FireReviewRequest request;
  const _FireReviewCard({required this.request});

  String _ago(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inSeconds < 60) return 'just now';
    if (d.inMinutes < 60) return '${d.inMinutes} min ago';
    return '${d.inHours} h ago';
  }

  @override
  Widget build(BuildContext context) {
    final admin = Provider.of<AdminProvider>(context, listen: false);
    const red = Color(0xFFef4444);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: red.withOpacity(0.06),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: red.withOpacity(0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  color: red.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(LucideIcons.flame, size: 16, color: red),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(admin.displayNameForUser(request.userId),
                        style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    Text(
                        '${request.label.toUpperCase()} suspected · ${request.confidence}% · ${_ago(request.requestedAt)}',
                        style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 11.5)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: request.imageBytes != null
                ? Image.memory(
                    request.imageBytes!,
                    fit: BoxFit.cover,
                    width: double.infinity,
                    gaplessPlayback: true,
                    cacheWidth: 900,
                  )
                : Container(
                    height: 120,
                    width: double.infinity,
                    color: Colors.white.withOpacity(0.05),
                    alignment: Alignment.center,
                    child: Text('No snapshot available',
                        style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 12)),
                  ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ActionButton(
                  label: 'False alarm',
                  icon: LucideIcons.x,
                  color: const Color(0xFF94a3b8),
                  filled: false,
                  onTap: () async {
                    await admin.rejectFireReview(request);
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ActionButton(
                  label: 'Confirm & sound alarm',
                  icon: LucideIcons.bell,
                  color: red,
                  filled: true,
                  onTap: () async {
                    final ok = await admin.approveFireReview(request);
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(ok ? 'Confirmed — alert sent to the device' : 'Failed to confirm'),
                          backgroundColor: ok ? const Color(0xFF22c55e) : red,
                          behavior: SnackBarBehavior.floating,
                        ),
                      );
                    }
                  },
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

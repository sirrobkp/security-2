import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import '../providers/loader_provider.dart';
import '../models/subscription_model.dart';
import 'package:flutter/services.dart';
import 'tv_focusable.dart';
import 'payment_instructions_screen.dart';
import '../config/payment_config.dart';
import 'firebase_loader.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

class SubscriptionGuard extends StatefulWidget {
  final Widget child;
  final bool requiresSubscription;

  const SubscriptionGuard({
    super.key,
    required this.child,
    this.requiresSubscription = true,
  });

  @override
  State<SubscriptionGuard> createState() => _SubscriptionGuardState();
}

class _SubscriptionGuardState extends State<SubscriptionGuard> {
  bool _isLoading = true;
  bool _hasError = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _loadSubscription();
  }

  Future<void> _loadSubscription() async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final subProvider = Provider.of<SubscriptionProvider>(context, listen: false);
    final loaderProvider = Provider.of<LoaderProvider>(context, listen: false);
    
    if (!authProvider.isAuthenticated) {
      setState(() {
        _isLoading = false;
        _hasError = false;
      });
      return;
    }

    try {
      // Continue loader from where AuthWrapper left off
      loaderProvider.updateMessageIndex(3); // "Loading subscription…"
      loaderProvider.updateProgress(0.85);
      
      await subProvider.loadSubscription(authProvider.currentUser!.uid);
      
      loaderProvider.updateProgress(1.0);
      loaderProvider.setComplete();
      
      setState(() {
        _isLoading = false;
        _hasError = false;
      });
    } catch (e) {
      print('❌ Error loading subscription: $e');
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = e.toString();
      });
    }
  }

  SubscriptionProvider? _watchedProvider;
  bool _watching = false;
  bool _checking = false;

  @override
  void dispose() {
    _watchedProvider?.stopWatching();
    super.dispose();
  }

  /// While the app is locked, listen for the admin activating the account so
  /// the screen unlocks by itself; stop listening once it unlocks.
  void _syncWatcher(AuthProvider auth, SubscriptionProvider sub, bool locked) {
    final uid = auth.currentUser?.uid;
    if (locked && uid != null && !_watching) {
      _watching = true;
      _watchedProvider = sub;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _watching) sub.startWatching(uid);
      });
    } else if (!locked && _watching) {
      _watching = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => sub.stopWatching());
    }
  }

  Future<void> _refresh() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    await _loadSubscription();
  }

  @override
  Widget build(BuildContext context) {
    // Show loader if still loading - uses the SAME loader UI
    if (_isLoading) {
      return const FirebaseLoader();
    }

    if (_hasError) {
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
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFFef4444).withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.error_outline,
                      color: Color(0xFFf87171),
                      size: 64,
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    'Error Loading Subscription',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    _errorMessage ?? 'Please check your internet connection and try again',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.7),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 32),
                  SizedBox(
                    width: double.infinity,
                    height: 56,
                    child: ElevatedButton(
                      onPressed: _refresh,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF3b82f6),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: const Text(
                        'Retry',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () {
                      Provider.of<AuthProvider>(context, listen: false).signOut();
                    },
                    child: const Text(
                      'Sign Out',
                      style: TextStyle(
                        color: Color(0xFF60a5fa),
                        fontSize: 14,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Consumer2<AuthProvider, SubscriptionProvider>(
      builder: (context, authProvider, subProvider, _) {
        if (!authProvider.isAuthenticated) {
          return _buildAuthRequired(context);
        }

        final locked = widget.requiresSubscription && !subProvider.hasActiveSubscription;
        _syncWatcher(authProvider, subProvider, locked);

        if (locked) {
          // The user reported a payment and is waiting for the admin to confirm it.
          if (subProvider.pendingRequest != null) {
            return _buildAwaitingConfirmation(context, authProvider, subProvider);
          }
          return _buildPlanSelection(context, authProvider, subProvider);
        }

        return widget.child;
      },
    );
  }

  Widget _buildAuthRequired(BuildContext context) {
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
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3b82f6).withOpacity(0.2),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.lock_outline,
                    color: Color(0xFF60a5fa),
                    size: 64,
                  ),
                ),
                const SizedBox(height: 24),
                const Text(
                  'Authentication Required',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Please sign in to access security features',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.7),
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 32),
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.pushReplacementNamed(context, '/login');
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF3b82f6),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const Text(
                      'Sign In',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextButton(
                  onPressed: () {
                    Navigator.pushReplacementNamed(context, '/signup');
                  },
                  child: const Text(
                    'Create an account',
                    style: TextStyle(
                      color: Color(0xFF60a5fa),
                      fontSize: 14,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // PLAN SELECTION - a paid plan is required
  Widget _buildPlanSelection(
    BuildContext context,
    AuthProvider authProvider,
    SubscriptionProvider subProvider,
  ) {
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
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF3b82f6).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(
                        LucideIcons.star,
                        color: Color(0xFFf97316),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 16),
                    const Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Choose Your Plan',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'A paid plan is required to use the app',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                      ),
                      TextButton(
                        onPressed: () => Provider.of<AuthProvider>(context, listen: false).signOut(),
                        child: const Text('Sign Out', style: TextStyle(color: Color(0xFF60a5fa), fontSize: 13)),
                      ),
                      ],
                      ),
                      ),

                      // Plans List
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    children: [
                      // A rejected payment is explained before the plans
                      if (subProvider.rejectedRequest != null) ...[
                        _buildRejectedNotice(subProvider.rejectedRequest!),
                        const SizedBox(height: 16),
                      ],

                      // PAID PLANS — built from SubscriptionModel so the prices
                      // and camera limits live in exactly one place.
                      ...SubscriptionModel.sellablePlans.expand((tier) {
                        final isDesktop = tier == SubscriptionTier.enterprise;
                        final cameras = SubscriptionModel.camerasOf(tier);
                        final name = SubscriptionModel.nameOf(tier);
                        return [
                          _buildNewPlanCard(
                            title: name,
                            price: SubscriptionModel.priceLabelOf(tier),
                            subtitle: 'per month',
                            cameraCount: cameras,
                            features: [
                              cameras == 1 ? '1 Camera' : '$cameras Camera support',
                              'WhatsApp alerts',
                              'AI threat detection',
                              '30-day alert history',
                              if (cameras > 1) 'Multi-camera motion detection',
                              'Priority support',
                            ],
                            color: isDesktop
                                ? const Color(0xFF0EA5E9)
                                : const Color(0xFF7C3AED),
                            icon: isDesktop ? LucideIcons.crown : LucideIcons.zap,
                            // Highlighted so both paid plans stand out, but no
                            // "POPULAR" badge: neither is claimed as the popular one.
                            isPopular: true,
                            showBadge: false,
                            isFree: false,
                            actionLabel: 'Get the $name plan',
                            onSelect: () => _openPayment(context, tier),
                          ),
                          const SizedBox(height: 16),
                        ];
                      }),

                      // Feature comparison note
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.04),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: Colors.white.withOpacity(0.08),
                          ),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Icon(
                                  LucideIcons.info,
                                  size: 16,
                                  color: Colors.white.withOpacity(0.4),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'WhatsApp alerts are included in both paid plans. Multi-camera support (up to 4 cameras) is on the Desktop plan.',
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.4),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNewPlanCard({
    required String title,
    required String price,
    String subtitle = '',
    required int cameraCount,
    required List<String> features,
    required Color color,
    required IconData icon,
    required VoidCallback onSelect,
    bool isPopular = false,
    bool isFree = false,
    String actionLabel = 'Select Plan',
    bool showBadge = true,
  }) {
    return TvFocusable(
      onActivate: onSelect,
      borderRadius: 22,
      builder: (context, focused) => AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          gradient: isPopular
              ? LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    color.withOpacity(0.15),
                    Colors.white.withOpacity(0.02),
                  ],
                )
              : null,
          color: isPopular ? null : Colors.white.withOpacity(0.04),
          border: Border.all(
            color: isPopular ? color : Colors.white.withOpacity(0.08),
            width: isPopular ? 1.5 : 1,
          ),
          boxShadow: isPopular
              ? [
                  BoxShadow(
                    color: color.withOpacity(0.2),
                    blurRadius: 24,
                    spreadRadius: 0,
                  ),
                ]
              : [],
        ),
        child: Column(
          children: [
            Row(
              children: [
                // Icon box
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: color.withOpacity(0.3),
                    ),
                  ),
                  child: Icon(
                    icon,
                    size: 20,
                    color: color,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          if (isPopular && showBadge) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: color,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'POPULAR',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                          if (isFree) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFF22c55e).withOpacity(0.2),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'FREE',
                                style: TextStyle(
                                  color: Color(0xFF4ade80),
                                  fontSize: 9,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.5,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            'TZS $price',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (subtitle.isNotEmpty) ...[
                            const SizedBox(width: 4),
                            Text(
                              subtitle,
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.4),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                // Camera count badge
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        LucideIcons.video,
                        size: 12,
                        color: color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$cameraCount',
                        style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Features
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: features.map((feature) {
                final isWhatsApp = feature.contains('WhatsApp');
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isWhatsApp && isFree
                        ? Colors.white.withOpacity(0.04)
                        : Colors.white.withOpacity(0.04),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        isWhatsApp && isFree
                            ? LucideIcons.x
                            : LucideIcons.check,
                        size: 10,
                        color: isWhatsApp && isFree
                            ? Colors.white.withOpacity(0.3)
                            : color,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        feature,
                        style: TextStyle(
                          color: isWhatsApp && isFree
                              ? Colors.white.withOpacity(0.3)
                              : Colors.white.withOpacity(0.7),
                          fontSize: 11,
                          decoration: isWhatsApp && isFree
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 12),
            // Select button
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                gradient: isPopular
                    ? LinearGradient(
                        colors: [color, color.withOpacity(0.7)],
                      )
                    : isFree
                        ? LinearGradient(
                            colors: [
                              const Color(0xFF22c55e),
                              const Color(0xFF16a34a),
                            ],
                          )
                        : LinearGradient(
                            colors: [
                              Colors.white.withOpacity(0.1),
                              Colors.white.withOpacity(0.05),
                            ],
                          ),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Center(
                child: Text(
                  actionLabel,
                  style: TextStyle(
                    color: isFree || isPopular
                        ? Colors.white
                        : Colors.white.withOpacity(0.6),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Payment flow ─────────────────────────────────────────────────────────

  /// Opens the bank-details + "I've paid" screen for a plan. Nothing is
  /// activated here: an admin confirms the payment and activates the account.
  Future<void> _openPayment(
    BuildContext context,
    SubscriptionTier tier, {
    bool alreadySubmitted = false,
  }) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PaymentInstructionsScreen(
          tier: tier,
          alreadySubmitted: alreadySubmitted,
        ),
      ),
    );
    // On return the Consumer rebuilds from the provider: a reported payment
    // switches this screen to "waiting for confirmation".
  }

  Future<void> _checkStatus(AuthProvider authProvider, SubscriptionProvider subProvider) async {
    final uid = authProvider.currentUser?.uid;
    if (uid == null || _checking) return;
    setState(() => _checking = true);
    await subProvider.loadSubscription(uid);
    await subProvider.loadLatestRequest(uid);
    if (!mounted) return;
    setState(() => _checking = false);
    if (!subProvider.hasActiveSubscription) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Not confirmed yet. The app unlocks as soon as your payment is confirmed.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Widget _buildRejectedNotice(PaymentRequestModel request) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFef4444).withOpacity(0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFef4444).withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Your last payment could not be confirmed',
            style: TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          Text(
            'Reference ${request.reference}. Please check the payment details and try again'
            '${PaymentConfig.supportContact.isEmpty ? '.' : ', or contact ${PaymentConfig.supportContact}.'}',
            style: TextStyle(color: Colors.white.withOpacity(0.75), fontSize: 12, height: 1.4),
          ),
        ],
      ),
    );
  }

  /// Shown after the user reports a payment, until the admin activates the account.
  Widget _buildAwaitingConfirmation(
    BuildContext context,
    AuthProvider authProvider,
    SubscriptionProvider subProvider,
  ) {
    final request = subProvider.pendingRequest!;
    final name = SubscriptionModel.nameOf(request.tier);
    final price = SubscriptionModel.priceLabelOf(request.tier);

    Widget row(String label, String value, {bool copy = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              SizedBox(
                width: 90,
                child: Text(label, style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 12)),
              ),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(color: Colors.white, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
              if (copy)
                TvFocusable(
                  onActivate: () async {
                    await Clipboard.setData(ClipboardData(text: value));
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Reference copied'),
                        duration: Duration(seconds: 1),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  },
                  borderRadius: 10,
                  builder: (context, focused) => Container(
                    padding: const EdgeInsets.all(6),
                    child: const Icon(Icons.copy_rounded, color: Colors.white70, size: 16),
                  ),
                ),
            ],
          ),
        );

    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0a0e1a), Color(0xFF111827), Color(0xFF1e3a8a)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: const Color(0xFFf59e0b).withOpacity(0.15),
                          border: Border.all(color: const Color(0xFFf59e0b).withOpacity(0.5)),
                        ),
                        child: const Icon(Icons.hourglass_top_rounded, color: Color(0xFFfbbf24), size: 38),
                      ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      'Waiting for payment confirmation',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'We have your payment notice for the $name plan. Your account is activated '
                      'as soon as the payment is confirmed. This screen updates by itself.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white.withOpacity(0.65), fontSize: 13, height: 1.45),
                    ),
                    const SizedBox(height: 20),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.05),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.white.withOpacity(0.1)),
                      ),
                      child: Column(
                        children: [
                          row('Plan', '$name'),
                          row('Amount', 'TZS $price'),
                          row('Reference', request.reference, copy: true),
                        ],
                      ),
                    ),
                    if (PaymentConfig.supportContact.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Questions? ${PaymentConfig.supportContact}',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12),
                      ),
                    ],
                    const SizedBox(height: 20),
                    PayButton(
                      label: _checking ? 'Checking…' : 'Check status',
                      icon: Icons.refresh,
                      style: PayButtonStyle.primary,
                      autofocus: true,
                      onPressed: _checking ? null : () => _checkStatus(authProvider, subProvider),
                    ),
                    const SizedBox(height: 10),
                    PayButton(
                      label: 'View payment details',
                      icon: Icons.receipt_long_outlined,
                      onPressed: () => _openPayment(context, request.tier, alreadySubmitted: true),
                    ),
                    const SizedBox(height: 10),
                    PayButton(
                      label: 'Choose a different plan',
                      style: PayButtonStyle.ghost,
                      onPressed: () => subProvider.cancelPendingRequest(),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: () => authProvider.signOut(),
                      child: const Text('Sign Out', style: TextStyle(color: Color(0xFF60a5fa), fontSize: 14)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

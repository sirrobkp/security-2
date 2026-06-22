import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import '../models/subscription_model.dart';

class UpgradeScreen extends StatefulWidget {
  const UpgradeScreen({super.key});

  @override
  State<UpgradeScreen> createState() => _UpgradeScreenState();
}

class _UpgradeScreenState extends State<UpgradeScreen> {
  @override
  Widget build(BuildContext context) {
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
                        LucideIcons.crown,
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
                            'Upgrade Plan',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 24,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            'Get more features with Premium',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Current plan badge
                    Consumer<SubscriptionProvider>(
                      builder: (context, subProvider, _) {
                        final currentTier = subProvider.currentSubscription?.tier;
                        final tierName = subProvider.currentSubscription?.displayName ?? 'Free';
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: currentTier == SubscriptionTier.free
                                ? const Color(0xFF22c55e).withOpacity(0.2)
                                : const Color(0xFF3b82f6).withOpacity(0.2),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            currentTier == SubscriptionTier.free ? 'FREE' : tierName.toUpperCase(),
                            style: TextStyle(
                              color: currentTier == SubscriptionTier.free
                                  ? const Color(0xFF4ade80)
                                  : const Color(0xFF60a5fa),
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),

              // Plans List
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(20),
                  child: Consumer<SubscriptionProvider>(
                    builder: (context, subProvider, _) {
                      final currentTier = subProvider.currentSubscription?.tier;
                      final currentDisplayName = subProvider.currentSubscription?.displayName ?? 'Free';
                      final isWhatsAppEnabled = subProvider.currentSubscription?.isWhatsAppEnabled ?? false;
                      final isMultiCameraSupported = subProvider.currentSubscription?.isMultiCameraSupported ?? false;

                      return Column(
                        children: [
                          // Current Plan Info
                          Container(
                            padding: const EdgeInsets.all(16),
                            margin: const EdgeInsets.only(bottom: 16),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.04),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.08),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  currentTier == SubscriptionTier.free
                                      ? LucideIcons.shield
                                      : LucideIcons.crown,
                                  size: 24,
                                  color: currentTier == SubscriptionTier.free
                                      ? const Color(0xFF4ade80)
                                      : const Color(0xFFf97316),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Current Plan',
                                        style: TextStyle(
                                          color: Colors.white.withOpacity(0.4),
                                          fontSize: 12,
                                        ),
                                      ),
                                      Text(
                                        currentDisplayName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 18,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: currentTier == SubscriptionTier.free
                                        ? const Color(0xFF22c55e).withOpacity(0.2)
                                        : const Color(0xFF3b82f6).withOpacity(0.2),
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: Text(
                                    'Active',
                                    style: TextStyle(
                                      color: currentTier == SubscriptionTier.free
                                          ? const Color(0xFF4ade80)
                                          : const Color(0xFF60a5fa),
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),

                          // Feature status cards
                          Container(
                            padding: const EdgeInsets.all(16),
                            margin: const EdgeInsets.only(bottom: 16),
                            decoration: BoxDecoration(
                              color: Colors.white.withOpacity(0.04),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: Colors.white.withOpacity(0.08),
                              ),
                            ),
                            child: Column(
                              children: [
                                _buildFeatureRow(
                                  icon: LucideIcons.messageCircle,
                                  label: 'WhatsApp Alerts',
                                  enabled: isWhatsAppEnabled,
                                ),
                                const SizedBox(height: 8),
                                _buildFeatureRow(
                                  icon: LucideIcons.video,
                                  label: 'Multi-Camera Support',
                                  enabled: isMultiCameraSupported,
                                ),
                              ],
                            ),
                          ),

                          // FREE PLAN
                          if (currentTier != SubscriptionTier.free)
                            _buildUpgradePlanCard(
                              title: 'Free',
                              price: '0',
                              subtitle: 'Forever free',
                              cameraCount: 1,
                              features: const [
                                '1 Camera support',
                                'Motion-activated detection',
                                'Street mode sensors',
                                'Basic security features',
                              ],
                              color: const Color(0xFF22c55e),
                              icon: LucideIcons.shield,
                              isPopular: false,
                              isFree: true,
                              isCurrent: false,
                              onSelect: () => _handleDowngradeFree(context),
                            ),

                          // PAID PLAN
                          _buildUpgradePlanCard(
                            title: 'Premium',
                            price: '3,000',
                            subtitle: 'per month',
                            cameraCount: 4,
                            features: const [
                              '4 Camera support',
                              'WhatsApp alerts',
                              'AI threat detection',
                              '30-day alert history',
                              'Multi-camera motion detection',
                              'Priority support',
                            ],
                            color: currentTier == SubscriptionTier.pro
                                ? const Color(0xFF22c55e)
                                : const Color(0xFF7C3AED),
                            icon: LucideIcons.zap,
                            isPopular: true,
                            isFree: false,
                            isCurrent: currentTier == SubscriptionTier.pro,
                            onSelect: currentTier == SubscriptionTier.pro
                                ? null
                                : () => _handleUpgrade(context),
                          ),

                          const SizedBox(height: 16),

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
                                        'WhatsApp alerts and multi-camera support are only available on the Premium plan.',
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
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFeatureRow({
    required IconData icon,
    required String label,
    required bool enabled,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: enabled
                ? const Color(0xFF22c55e).withOpacity(0.15)
                : Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 16,
            color: enabled ? const Color(0xFF4ade80) : Colors.white.withOpacity(0.3),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            style: TextStyle(
              color: enabled ? Colors.white : Colors.white.withOpacity(0.4),
              fontSize: 14,
              fontWeight: enabled ? FontWeight.w500 : FontWeight.normal,
            ),
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: enabled
                ? const Color(0xFF22c55e).withOpacity(0.15)
                : Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            enabled ? 'Active' : 'Locked',
            style: TextStyle(
              color: enabled ? const Color(0xFF4ade80) : Colors.white.withOpacity(0.3),
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildUpgradePlanCard({
    required String title,
    required String price,
    required String subtitle,
    required int cameraCount,
    required List<String> features,
    required Color color,
    required IconData icon,
    required VoidCallback? onSelect,
    bool isPopular = false,
    bool isFree = false,
    bool isCurrent = false,
  }) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: isCurrent
            ? LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF22c55e).withOpacity(0.15),
            Colors.white.withOpacity(0.02),
          ],
        )
            : isPopular
            ? LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            color.withOpacity(0.15),
            Colors.white.withOpacity(0.02),
          ],
        )
            : null,
        color: isCurrent
            ? null
            : isPopular
            ? null
            : Colors.white.withOpacity(0.04),
        border: Border.all(
          color: isCurrent
              ? const Color(0xFF22c55e)
              : isPopular
              ? color
              : Colors.white.withOpacity(0.08),
          width: isCurrent || isPopular ? 1.5 : 1,
        ),
        boxShadow: isPopular || isCurrent
            ? [
          BoxShadow(
            color: isCurrent
                ? const Color(0xFF22c55e).withOpacity(0.2)
                : color.withOpacity(0.2),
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
                        if (isPopular) ...[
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
                        if (isCurrent) ...[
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
                              'CURRENT',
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
              final isMultiCamera = feature.contains('Multi-camera');
              final isDisabled = isFree && (isWhatsApp || isMultiCamera);
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: isDisabled
                      ? Colors.white.withOpacity(0.04)
                      : Colors.white.withOpacity(0.04),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isDisabled ? LucideIcons.x : LucideIcons.check,
                      size: 10,
                      color: isDisabled
                          ? Colors.white.withOpacity(0.3)
                          : color,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      feature,
                      style: TextStyle(
                        color: isDisabled
                            ? Colors.white.withOpacity(0.3)
                            : Colors.white.withOpacity(0.7),
                        fontSize: 11,
                        decoration: isDisabled ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 12),
          // Action button
          if (!isCurrent && onSelect != null)
            GestureDetector(
              onTap: onSelect,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  gradient: isFree
                      ? const LinearGradient(
                    colors: [Color(0xFF22c55e), Color(0xFF16a34a)],
                  )
                      : LinearGradient(
                    colors: [color, color.withOpacity(0.7)],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Center(
                  child: Text(
                    isFree ? 'Downgrade to Free' : 'Upgrade to Premium',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          if (isCurrent)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFF22c55e).withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF22c55e).withOpacity(0.2),
                ),
              ),
              child: const Center(
                child: Text(
                  '✓ Currently Active',
                  style: TextStyle(
                    color: Color(0xFF4ade80),
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _handleUpgrade(BuildContext context) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final subProvider = Provider.of<SubscriptionProvider>(context, listen: false);

    if (!context.mounted) return;

    // showDialog(
    //   context: context,
    //   barrierDismissible: false,
    //   builder: (context) => const Center(
    //     child: CircularProgressIndicator(
    //       color: Color(0xFF3b82f6),
    //     ),
    //   ),
    // );

    final success = await subProvider.processPayment(
      authProvider: authProvider,
      tier: SubscriptionTier.pro,
      paymentMethod: 'simulation',
    );

    if (context.mounted) Navigator.pop(context);

    if (success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Successfully upgraded to Premium!'),
          backgroundColor: Color(0xFF22c55e),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );

      await Future.delayed(const Duration(seconds: 1));

      if (context.mounted) {
        await subProvider.loadSubscription(authProvider.currentUser!.uid);
        setState(() {});
      }
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(subProvider.errorMessage ?? 'Upgrade failed'),
          backgroundColor: const Color(0xFFef4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  Future<void> _handleDowngradeFree(BuildContext context) async {
    final authProvider = Provider.of<AuthProvider>(context, listen: false);
    final subProvider = Provider.of<SubscriptionProvider>(context, listen: false);

    if (!context.mounted) return;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const Center(
        child: CircularProgressIndicator(
          color: Color(0xFF3b82f6),
        ),
      ),
    );

    final success = await subProvider.processPayment(
      authProvider: authProvider,
      tier: SubscriptionTier.free,
      paymentMethod: 'free',
    );

    if (context.mounted) Navigator.pop(context);

    if (success && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Downgraded to Free plan'),
          backgroundColor: Color(0xFFf97316),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 2),
        ),
      );

      await Future.delayed(const Duration(seconds: 1));

      if (context.mounted) {
        await subProvider.loadSubscription(authProvider.currentUser!.uid);
        setState(() {});
      }
    } else if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(subProvider.errorMessage ?? 'Downgrade failed'),
          backgroundColor: const Color(0xFFef4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
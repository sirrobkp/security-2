import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import '../models/subscription_model.dart';
import '../config/bank_config.dart';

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

    // Show the bank transfer details first — the Premium plan (TZS 3,000)
    // is paid manually via bank transfer, then activated remotely by an
    // admin once the payment is confirmed (see the Admin mini app).
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) => BankPaymentDialog(
        tier: SubscriptionTier.pro,
      ),
    );

    if (confirmed != true || !context.mounted) return;

    final reference =
        'REF-${authProvider.currentUser!.uid.substring(0, 6).toUpperCase()}-${DateTime.now().millisecondsSinceEpoch.toString().substring(7)}';

    final success = await subProvider.submitPaymentRequest(
      authProvider: authProvider,
      tier: SubscriptionTier.pro,
      reference: reference,
    );

    if (!context.mounted) return;

    if (success) {
      showDialog(
        context: context,
        builder: (context) => _PaymentSubmittedDialog(reference: reference),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(subProvider.errorMessage ?? 'Could not submit payment request'),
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

/// Dialog shown right when a user taps to buy a paid plan — shows the bank
/// account to transfer to, with tap-to-copy fields, and a final "I've Paid"
/// confirmation that submits a pending request for admin approval.
class BankPaymentDialog extends StatelessWidget {
  final SubscriptionTier tier;

  const BankPaymentDialog({super.key, required this.tier});

  void _copy(BuildContext context, String label, String value) {
    Clipboard.setData(ClipboardData(text: value));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$label copied'),
        backgroundColor: const Color(0xFF3b82f6),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 1),
      ),
    );
  }

  Widget _row(BuildContext context, {required String label, required String value}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.04),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: TextStyle(color: Colors.white.withOpacity(0.4), fontSize: 11),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          GestureDetector(
            onTap: () => _copy(context, label, value),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF3b82f6).withOpacity(0.15),
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Icon(LucideIcons.copy, size: 16, color: Color(0xFF60a5fa)),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final amount = SubscriptionModel.tierPrices[tier] ?? 0;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF111827), Color(0xFF0a0e1a)],
          ),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF7C3AED).withOpacity(0.2),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(LucideIcons.landmark, color: Color(0xFF7C3AED), size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Text(
                    'Bank Transfer Details',
                    style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                GestureDetector(
                  onTap: () => Navigator.pop(context, false),
                  child: Icon(LucideIcons.x, color: Colors.white.withOpacity(0.4), size: 20),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF7C3AED).withOpacity(0.12),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF7C3AED).withOpacity(0.3)),
              ),
              child: Column(
                children: [
                  Text(
                    'Amount to send',
                    style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'TZS ${amount.toStringAsFixed(0)}',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            _row(context, label: 'Bank Name', value: BankConfig.bankName),
            _row(context, label: 'Account Name', value: BankConfig.accountName),
            _row(context, label: 'Account Number', value: BankConfig.accountNumber),
            _row(context, label: 'Branch', value: BankConfig.branch),
            _row(context, label: 'Swift Code', value: BankConfig.swiftCode),
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.03),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(LucideIcons.info, size: 14, color: Colors.white.withOpacity(0.4)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      BankConfig.instructions,
                      style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 11.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context, false),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.06),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: Text('Cancel', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    onTap: () => Navigator.pop(context, true),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFF7C3AED), Color(0xFF6D28D9)]),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Center(
                        child: Text("I've Paid",
                            style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PaymentSubmittedDialog extends StatelessWidget {
  final String reference;
  const _PaymentSubmittedDialog({required this.reference});

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: const Color(0xFF111827),
          border: Border.all(color: Colors.white.withOpacity(0.08)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF22c55e).withOpacity(0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(LucideIcons.clock, color: Color(0xFF4ade80), size: 28),
            ),
            const SizedBox(height: 16),
            const Text(
              'Payment Submitted',
              style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text(
              'We\'ll activate your Premium plan as soon as your bank transfer is confirmed.',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withOpacity(0.6), fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.05),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                'Ref: $reference',
                style: const TextStyle(color: Colors.white70, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 13),
                  decoration: BoxDecoration(
                    color: const Color(0xFF3b82f6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Center(
                    child: Text('Got it', style: TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
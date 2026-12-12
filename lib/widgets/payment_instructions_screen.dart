import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../config/payment_config.dart';
import '../models/subscription_model.dart';
import '../providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import 'tv_focusable.dart';

/// Shows the user how to pay for a plan (bank details + their reference), then
/// lets them tell us "I've paid". Nothing is activated here: an admin confirms
/// the payment and activates the account manually.
///
/// Pops with `true` once the payment notice has been recorded.
class PaymentInstructionsScreen extends StatefulWidget {
  const PaymentInstructionsScreen({
    super.key,
    required this.tier,
    this.alreadySubmitted = false,
  });

  final SubscriptionTier tier;

  /// True when the user has already reported this payment and is just
  /// re-reading the details (hides the "I've paid" button).
  final bool alreadySubmitted;

  @override
  State<PaymentInstructionsScreen> createState() => _PaymentInstructionsScreenState();
}

class _PaymentInstructionsScreenState extends State<PaymentInstructionsScreen> {
  bool _sending = false;

  Future<void> _copy(String label, String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$label copied'),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _submit() async {
    if (_sending) return;
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final sub = Provider.of<SubscriptionProvider>(context, listen: false);
    setState(() => _sending = true);
    final ok = await sub.submitPaymentRequest(authProvider: auth, tier: widget.tier);
    if (!mounted) return;
    setState(() => _sending = false);
    if (ok) {
      Navigator.of(context).pop(true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(sub.errorMessage ?? 'Something went wrong. Please try again.'),
          backgroundColor: const Color(0xFFef4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = Provider.of<AuthProvider>(context, listen: false);
    final name = SubscriptionModel.nameOf(widget.tier);
    final price = SubscriptionModel.priceLabelOf(widget.tier);
    final cameras = SubscriptionModel.camerasOf(widget.tier);
    final reference = PaymentConfig.referenceFor(auth.currentUser?.uid ?? '');
    final configured = PaymentConfig.isConfigured;
    final accent = widget.tier == SubscriptionTier.enterprise
        ? const Color(0xFF0EA5E9)
        : const Color(0xFF7C3AED);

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
          child: Column(
            children: [
              // Header
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                child: Row(
                  children: [
                    TvFocusable(
                      onActivate: () => Navigator.of(context).maybePop(),
                      borderRadius: 14,
                      builder: (context, focused) => Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Colors.white.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(Icons.arrow_back, color: Colors.white, size: 20),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Pay for the $name plan',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // Amount
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: accent.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: accent.withOpacity(0.45)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Amount to send',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.6),
                                    fontSize: 12,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'TZS $price',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 30,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$name plan · ${cameras == 1 ? '1 camera' : 'up to $cameras cameras'} · 30 days',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.65),
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          if (!configured) ...[
                            _notice(
                              icon: Icons.warning_amber_rounded,
                              color: const Color(0xFFef4444),
                              text: 'Payment details have not been set up yet. '
                                  'Please contact support before paying.',
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Bank details
                          _card(
                            title: 'Bank details',
                            children: [
                              _detailRow('Bank', PaymentConfig.bankName),
                              _detailRow('Account name', PaymentConfig.accountName),
                              _detailRow('Account number', PaymentConfig.accountNumber,
                                  copyable: configured),
                              _detailRow('Amount', 'TZS $price',
                                  copyValue: price.replaceAll(',', ''), copyable: true),
                              for (final line in PaymentConfig.extraLines)
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text(
                                    line,
                                    style: TextStyle(
                                      color: Colors.white.withOpacity(0.6),
                                      fontSize: 12,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),

                          // Reference
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: const Color(0xFFf59e0b).withOpacity(0.12),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: const Color(0xFFf59e0b).withOpacity(0.5),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Payment reference — required',
                                  style: TextStyle(
                                    color: Color(0xFFfbbf24),
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        reference,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 24,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 1.5,
                                        ),
                                      ),
                                    ),
                                    _copyButton(() => _copy('Reference', reference)),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Write this in the payment description / reference field so we '
                                  'can match your payment to your account.',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.65),
                                    fontSize: 12,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Steps
                          _card(
                            title: 'How it works',
                            children: [
                              _step('1', 'Send exactly TZS $price to the account above.'),
                              _step('2', 'Include your reference ($reference) with the payment.'),
                              _step('3', "Come back here and tap \"I've made the payment\"."),
                              _step('4', 'Your plan is activated once we confirm the payment.'),
                            ],
                          ),
                          const SizedBox(height: 20),

                          if (widget.alreadySubmitted)
                            const PayButton(
                              label: 'Payment notice sent',
                              icon: Icons.check_circle_outline,
                              onPressed: null,
                            )
                          else
                            PayButton(
                              label: _sending ? 'Sending…' : "I've made the payment",
                              icon: Icons.check,
                              style: PayButtonStyle.primary,
                              onPressed: (configured && !_sending) ? _submit : null,
                            ),
                          const SizedBox(height: 10),
                          Text(
                            'Activation is done by hand after the payment is confirmed, '
                            'so it is not instant.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Colors.white.withOpacity(0.4),
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── small builders ───────────────────────────────────────────────────────

  Widget _notice({required IconData icon, required Color color, required String text}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withOpacity(0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card({required String title, required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.05),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _detailRow(String label, String value, {bool copyable = false, String? copyValue}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 12),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (copyable) _copyButton(() => _copy(label, copyValue ?? value)),
        ],
      ),
    );
  }

  Widget _copyButton(VoidCallback onTap) {
    return TvFocusable(
      onActivate: onTap,
      borderRadius: 10,
      builder: (context, focused) => Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.08),
          borderRadius: BorderRadius.circular(8),
        ),
        child: const Icon(Icons.copy_rounded, color: Colors.white70, size: 18),
      ),
    );
  }

  Widget _step(String n, String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Text(
              n,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white.withOpacity(0.8),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum PayButtonStyle { primary, secondary, ghost, danger }

/// A full-width button that works with touch AND a TV remote. Shared by the
/// payment screen, the waiting screen and the plan picker.
class PayButton extends StatelessWidget {
  const PayButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.style = PayButtonStyle.secondary,
    this.expand = true,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final PayButtonStyle style;
  final bool expand;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    Color fg;
    BoxDecoration deco;
    switch (style) {
      case PayButtonStyle.primary:
        fg = Colors.white;
        deco = BoxDecoration(
          gradient: const LinearGradient(colors: [Color(0xFF0EA5E9), Color(0xFF2563EB)]),
          borderRadius: BorderRadius.circular(14),
        );
        break;
      case PayButtonStyle.danger:
        fg = const Color(0xFFFF8A8A);
        deco = BoxDecoration(
          color: const Color(0xFFef4444).withOpacity(0.14),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0xFFef4444).withOpacity(0.5)),
        );
        break;
      case PayButtonStyle.ghost:
        fg = Colors.white.withOpacity(0.85);
        deco = BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.16)),
        );
        break;
      case PayButtonStyle.secondary:
        fg = Colors.white;
        deco = BoxDecoration(
          color: Colors.white.withOpacity(0.09),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white.withOpacity(0.16)),
        );
        break;
    }

    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: TvFocusable(
        autofocus: autofocus,
        enabled: enabled,
        onActivate: onPressed,
        borderRadius: 16,
        builder: (context, focused) => Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          decoration: deco,
          child: Row(
            mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18, color: fg),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

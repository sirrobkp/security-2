import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:securevision_flutter/models/subscription_model.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../providers/auth_provider.dart';
import '../../providers/subscription_provider.dart';
import '../../widgets/subscription/pricing_card.dart';

class SubscriptionScreen extends StatelessWidget {
  const SubscriptionScreen({super.key});

  Future<void> _handleSubscription(
    BuildContext context,
    AuthProvider authProvider,
    SubscriptionProvider subscriptionProvider,
    SubscriptionTier tier,
  ) async {
    final success = await subscriptionProvider.processPayment(
      authProvider: authProvider,
      tier: tier,
      paymentMethod: "Mobile Money" // Pass the tier
    );

    if (success && context.mounted) {
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tier.toString().split('.').last} subscription activated!'),
          backgroundColor: const Color(0xFF22c55e),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Consumer2<AuthProvider, SubscriptionProvider>(
      builder: (context, authProvider, subscriptionProvider, child) {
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
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Back Button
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
                    const SizedBox(height: 20),

                    // Title
                    const Text(
                      'Choose Your Plan',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Get full access to all security features',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.6),
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 32),

                    // Pricing Card
                    PricingCard(
                      title: 'Premium Monthly',
                      price: '10,000',
                      currency: 'TZS',
                      features: const [
                        'Real-time motion detection',
                        'AI-powered threat detection',
                        'Street mode with panic detection',
                        'WhatsApp alerts with snapshots',
                        '30-day alert history',
                        'Emergency contacts (up to 5)',
                        'Priority support',
                      ],
                      isPopular: true,
                      onSubscribe: () => _handleSubscription(
                        context,
                        authProvider,
                        subscriptionProvider,
                        SubscriptionTier.basic, // Pass the tier
                      ),

                    ),
                    const SizedBox(height: 16),

                    // Development Mode Notice
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFf97316).withOpacity(0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: const Color(0xFFf97316).withOpacity(0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.info_outline,
                            color: Color(0xFFf97316),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Development Mode',
                                  style: TextStyle(
                                    color: Color(0xFFf97316),
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Payments are simulated. To enable real payments:\n1. Get Flutterwave API keys\n2. Update subscription_provider.dart',
                                  style: TextStyle(
                                    color: Colors.white.withOpacity(0.7),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),

                    // Features Overview
                    Container(
                      padding: const EdgeInsets.all(24),
                      decoration: BoxDecoration(
                        color: const Color(0xFF111827).withOpacity(0.5),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                          color: Colors.white.withOpacity(0.05),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'What\'s Included:',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 16),
                          ..._buildFeatureList(),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  List<Widget> _buildFeatureList() {
    final features = [
      {'icon': Icons.home, 'title': 'Home Mode', 'desc': 'Motion-activated YOLO detection'},
      {'icon': Icons.directions_walk, 'title': 'Street Mode', 'desc': 'Panic & sound detection'},
      {'icon': Icons.camera_alt, 'title': 'Camera Support', 'desc': 'Phone camera or RTSP stream'},
      {'icon': Icons.video_library, 'title': 'Video Upload', 'desc': 'Test with recorded videos'},
      {'icon': Icons.warning, 'title': 'Instant Alerts', 'desc': 'WhatsApp with snapshots'},
      {'icon': Icons.cloud_upload, 'title': 'Cloud Backup', 'desc': 'Emergency contacts saved'},
    ];

    return features.map((feature) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFF3b82f6).withOpacity(0.2),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                feature['icon'] as IconData,
                color: const Color(0xFF60a5fa),
                size: 20,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    feature['title'] as String,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  Text(
                    feature['desc'] as String,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.5),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    }).toList();
  }
}
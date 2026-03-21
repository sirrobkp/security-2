import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/auth_provider.dart';
import '../providers/subscription_provider.dart';
import '../models/subscription_model.dart';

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
    
    if (!authProvider.isAuthenticated) {
      setState(() {
        _isLoading = false;
        _hasError = false;
      });
      return;
    }

    try {
      await subProvider.loadSubscription(authProvider.currentUser!.uid);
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

  Future<void> _refresh() async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });
    await _loadSubscription();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              CircularProgressIndicator(
                color: Color(0xFF3b82f6),
              ),
              SizedBox(height: 16),
              Text(
                'Loading your subscription...',
                style: TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      );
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
        // If user not authenticated, show auth required
        if (!authProvider.isAuthenticated) {
          return _buildAuthRequired(context);
        }

        // If subscription required but not active, show plan selection
        if (widget.requiresSubscription && !subProvider.hasActiveSubscription) {
          return _buildPlanSelection(context, authProvider, subProvider);
        }

        // All good, show the protected content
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
                        Icons.star,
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
                            'Select a subscription to continue',
                            style: TextStyle(
                              color: Colors.white70,
                              fontSize: 14,
                            ),
                          ),
                        ],
                      ),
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
                      _buildPlanCard(
                        title: 'Basic',
                        price: '10,000',
                        cameraCount: 1,
                        features: const [
                          '1 IP camera support',
                          'Motion-activated detection',
                          'Street mode sensors',
                          'WhatsApp alerts',
                        ],
                        color: const Color(0xFF3b82f6),
                        onSelect: () => _handleSubscription(
                          context,
                          authProvider,
                          subProvider,
                          SubscriptionTier.basic,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildPlanCard(
                        title: 'Pro',
                        price: '50,000',
                        cameraCount: 4,
                        features: const [
                          '4 IP cameras',
                          'Multi-camera motion detection',
                          'All basic features',
                          'Priority support',
                        ],
                        color: const Color(0xFFa855f7),
                        isPopular: true,
                        onSelect: () => _handleSubscription(
                          context,
                          authProvider,
                          subProvider,
                          SubscriptionTier.pro,
                        ),
                      ),
                      const SizedBox(height: 16),
                      _buildPlanCard(
                        title: 'Enterprise',
                        price: '100,000',
                        cameraCount: 8,
                        features: const [
                          '8 IP cameras',
                          'Advanced analytics',
                          'All pro features',
                          '24/7 support',
                        ],
                        color: const Color(0xFFf97316),
                        onSelect: () => _handleSubscription(
                          context,
                          authProvider,
                          subProvider,
                          SubscriptionTier.enterprise,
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

  Widget _buildPlanCard({
    required String title,
    required String price,
    required int cameraCount,
    required List<String> features,
    required Color color,
    required VoidCallback onSelect,
    bool isPopular = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: isPopular
              ? [color, color.withOpacity(0.8)]
              : [const Color(0xFF1f2937), const Color(0xFF111827)],
        ),
        borderRadius: BorderRadius.circular(24),
        border: isPopular
            ? Border.all(color: color, width: 2)
            : Border.all(color: Colors.white.withOpacity(0.1)),
      ),
      child: Stack(
        children: [
          if (isPopular)
            Positioned(
              top: 12,
              right: 12,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  'RECOMMENDED',
                  style: TextStyle(
                    color: color,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 24,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      price,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Padding(
                      padding: EdgeInsets.only(bottom: 6),
                      child: Text(
                        'TZS/month',
                        style: TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '$cameraCount camera${cameraCount > 1 ? 's' : ''}',
                    style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 20),
                ...features.map((feature) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      Icon(
                        Icons.check_circle,
                        color: color,
                        size: 20,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          feature,
                          style: TextStyle(
                            color: isPopular
                                ? Colors.white
                                : Colors.white.withOpacity(0.9),
                          ),
                        ),
                      ),
                    ],
                  ),
                )),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: onSelect,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: isPopular ? Colors.white : color,
                      foregroundColor: isPopular ? color : Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: Text(
                      isPopular ? 'Choose Pro' : 'Select Plan',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _handleSubscription(
    BuildContext context,
    AuthProvider authProvider,
    SubscriptionProvider subProvider,
    SubscriptionTier tier,
  ) async {
    // Show loading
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

    // Process payment
    final success = await subProvider.processPayment(
      authProvider: authProvider,
      tier: tier,
      paymentMethod: 'simulation',
    );

    // Close loading
    if (context.mounted) Navigator.pop(context);

    if (success && context.mounted) {
      // Show success
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${tier.toString().split('.').last} subscription activated!'),
          backgroundColor: const Color(0xFF22c55e),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
      
      // Wait a moment then reload subscription
      await Future.delayed(const Duration(seconds: 1));
      
      if (context.mounted) {
        // Reload subscription
        await subProvider.loadSubscription(authProvider.currentUser!.uid);
        
        // Force rebuild
        setState(() {});
      }
      
    } else if (context.mounted) {
      // Show error
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(subProvider.errorMessage ?? 'Payment failed'),
          backgroundColor: const Color(0xFFef4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }
}
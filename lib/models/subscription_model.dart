enum SubscriptionTier {
  free,      // 1 camera - Free forever
  basic,     // 1 camera - 10,000 TZS
  pro,       // 4 cameras - 50,000 TZS
  enterprise, // 8 cameras - 100,000 TZS
}

class SubscriptionModel {
  final String id;
  final String userId;
  final SubscriptionTier tier;
  final int maxCameras;
  final double amount;
  final DateTime purchaseDate;
  final DateTime expiryDate;
  final String status;
  final String paymentMethod;

  static const Map<SubscriptionTier, double> tierPrices = {
    SubscriptionTier.free: 0,
    SubscriptionTier.basic: 10000,
    SubscriptionTier.pro: 50000,
    SubscriptionTier.enterprise: 100000,
  };

  static const Map<SubscriptionTier, int> tierCameraLimits = {
    SubscriptionTier.free: 1,
    SubscriptionTier.basic: 1,
    SubscriptionTier.pro: 4,
    SubscriptionTier.enterprise: 8,
  };

  static const Map<SubscriptionTier, bool> tierWhatsAppEnabled = {
    SubscriptionTier.free: false,
    SubscriptionTier.basic: true,
    SubscriptionTier.pro: true,
    SubscriptionTier.enterprise: true,
  };

  static const Map<SubscriptionTier, bool> tierMultiCameraSupport = {
    SubscriptionTier.free: false,
    SubscriptionTier.basic: false,
    SubscriptionTier.pro: true,
    SubscriptionTier.enterprise: true,
  };

  static const Map<SubscriptionTier, Duration> tierDuration = {
    SubscriptionTier.free: const Duration(days: 365 * 10), // 10 years (essentially forever)
    SubscriptionTier.basic: const Duration(days: 30),
    SubscriptionTier.pro: const Duration(days: 30),
    SubscriptionTier.enterprise: const Duration(days: 30),
  };

  SubscriptionModel({
    required this.id,
    required this.userId,
    required this.tier,
    required this.maxCameras,
    required this.amount,
    required this.purchaseDate,
    required this.expiryDate,
    required this.status,
    required this.paymentMethod,
  });

  // Create from tier
  factory SubscriptionModel.fromTier({
    required String userId,
    required SubscriptionTier tier,
    required String paymentMethod,
  }) {
    final duration = tierDuration[tier] ?? const Duration(days: 30);
    return SubscriptionModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      tier: tier,
      maxCameras: tierCameraLimits[tier] ?? 1,
      amount: tierPrices[tier] ?? 0,
      purchaseDate: DateTime.now(),
      expiryDate: DateTime.now().add(duration),
      status: 'active',
      paymentMethod: paymentMethod,
    );
  }

  // Create free subscription for new users
  factory SubscriptionModel.createFree(String userId) {
    return SubscriptionModel.fromTier(
      userId: userId,
      tier: SubscriptionTier.free,
      paymentMethod: 'free',
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'tier': tier.index,
    'maxCameras': maxCameras,
    'amount': amount,
    'purchaseDate': purchaseDate.toIso8601String(),
    'expiryDate': expiryDate.toIso8601String(),
    'status': status,
    'paymentMethod': paymentMethod,
  };

  factory SubscriptionModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionModel(
      id: json['id'],
      userId: json['userId'],
      tier: SubscriptionTier.values[json['tier']],
      maxCameras: json['maxCameras'],
      amount: json['amount'],
      purchaseDate: DateTime.parse(json['purchaseDate']),
      expiryDate: DateTime.parse(json['expiryDate']),
      status: json['status'],
      paymentMethod: json['paymentMethod'],
    );
  }

  bool get isValid => expiryDate.isAfter(DateTime.now());

  bool get isFree => tier == SubscriptionTier.free;

  bool get isWhatsAppEnabled => tierWhatsAppEnabled[tier] ?? false;

  bool get isMultiCameraSupported => tierMultiCameraSupport[tier] ?? false;

  String get displayName {
    switch (tier) {
      case SubscriptionTier.free:
        return 'Free';
      case SubscriptionTier.basic:
        return 'Basic';
      case SubscriptionTier.pro:
        return 'Pro';
      case SubscriptionTier.enterprise:
        return 'Enterprise';
    }
  }

  String get displayPrice {
    if (amount == 0) return 'Free';
    return 'TZS ${amount.toStringAsFixed(0)}';
  }

  bool get canAddMoreCameras {
    return maxCameras > 1;
  }
}
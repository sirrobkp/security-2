enum SubscriptionTier {
  free,      // 0 cameras - must subscribe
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
    SubscriptionTier.basic: 10000,
    SubscriptionTier.pro: 50000,
    SubscriptionTier.enterprise: 100000,
  };

  static const Map<SubscriptionTier, int> tierCameraLimits = {
    SubscriptionTier.basic: 1,
    SubscriptionTier.pro: 4,
    SubscriptionTier.enterprise: 8,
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
    return SubscriptionModel(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      userId: userId,
      tier: tier,
      maxCameras: tierCameraLimits[tier] ?? 0,
      amount: tierPrices[tier] ?? 0,
      purchaseDate: DateTime.now(),
      expiryDate: DateTime.now().add(const Duration(days: 30)),
      status: 'active',
      paymentMethod: paymentMethod,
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
}
class SubscriptionModel {
  final String id;
  final String userId;
  final String transactionId;
  final DateTime purchaseDate;
  final DateTime expiryDate;
  final double amount;
  final String status;
  final String paymentMethod;

  SubscriptionModel({
    required this.id,
    required this.userId,
    required this.transactionId,
    required this.purchaseDate,
    required this.expiryDate,
    required this.amount,
    required this.status,
    required this.paymentMethod,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'userId': userId,
    'transactionId': transactionId,
    'purchaseDate': purchaseDate.toIso8601String(),
    'expiryDate': expiryDate.toIso8601String(),
    'amount': amount,
    'status': status,
    'paymentMethod': paymentMethod,
  };

  factory SubscriptionModel.fromJson(Map<String, dynamic> json) {
    return SubscriptionModel(
      id: json['id'],
      userId: json['userId'],
      transactionId: json['transactionId'],
      purchaseDate: DateTime.parse(json['purchaseDate']),
      expiryDate: DateTime.parse(json['expiryDate']),
      amount: json['amount'],
      status: json['status'],
      paymentMethod: json['paymentMethod'],
    );
  }

  bool get isValid => expiryDate.isAfter(DateTime.now());
}
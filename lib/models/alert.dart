class Alert {
  final String id;
  final String type;
  final int confidence;
  final DateTime timestamp;
  final String? imagePath;  // NEW: Local path to snapshot image

  Alert({
    required this.id,
    required this.type,
    required this.confidence,
    required this.timestamp,
    this.imagePath,
  });

  factory Alert.fromJson(Map<String, dynamic> json) {
    return Alert(
      id: json['id'],
      type: json['type'],
      confidence: json['confidence'],
      timestamp: DateTime.parse(json['timestamp']),
      imagePath: json['imagePath'],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'type': type,
      'confidence': confidence,
      'timestamp': timestamp.toIso8601String(),
      'imagePath': imagePath,
    };
  }

  bool get isCameraDetection {
    return type == 'intrusion' || type == 'fire' || type == 'weapon';
  }
}

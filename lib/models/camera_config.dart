enum CameraType { phone, rtsp }

class CameraConfig {
  final String id;
  final String name;
  final CameraType type;
  final String? rtspUrl;
  final bool isActive;
  final int motionSensitivity; // 1-100
  final String? thumbnailUrl;
  
  CameraConfig({
    required this.id,
    required this.name,
    required this.type,
    this.rtspUrl,
    this.isActive = true,
    this.motionSensitivity = 30,
    this.thumbnailUrl,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'type': type.index,
    'rtspUrl': rtspUrl,
    'isActive': isActive,
    'motionSensitivity': motionSensitivity,
    'thumbnailUrl': thumbnailUrl,
  };

  factory CameraConfig.fromJson(Map<String, dynamic> json) {
    return CameraConfig(
      id: json['id'],
      name: json['name'],
      type: CameraType.values[json['type']],
      rtspUrl: json['rtspUrl'],
      isActive: json['isActive'] ?? true,
      motionSensitivity: json['motionSensitivity'] ?? 30,
      thumbnailUrl: json['thumbnailUrl'],
    );
  }
}
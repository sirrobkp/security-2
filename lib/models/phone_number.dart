class PhoneNumber {
  final String id;
  final String name;
  final String number;
  final bool isPrimary;

  PhoneNumber({
    required this.id,
    required this.name,
    required this.number,
    this.isPrimary = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'number': number,
    'isPrimary': isPrimary,
  };

  factory PhoneNumber.fromJson(Map<String, dynamic> json) {
    return PhoneNumber(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      number: json['number'] ?? '',
      isPrimary: json['isPrimary'] ?? false,
    );
  }
}
import 'package:flutter/material.dart';

/// Centered avatar, name, email and a label naming the active plan.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    super.key,
    required this.name,
    required this.email,
    required this.photoURL,
    required this.planName,
    required this.onEditPressed,
  });

  final String name;
  final String email;
  final String? photoURL;

  /// Null when there is no active plan.
  final String? planName;
  final VoidCallback onEditPressed;

  @override
  Widget build(BuildContext context) {
    final initial = name.isNotEmpty ? name[0].toUpperCase() : 'U';
    final active = planName != null;
    final accent = active ? const Color(0xFF4ade80) : const Color(0xFFfb923c);
    final fallback = Center(
      child: Text(
        initial,
        style: const TextStyle(color: Colors.white, fontSize: 36, fontWeight: FontWeight.bold),
      ),
    );

    return Column(
      children: [
        Stack(
          children: [
            Container(
              width: 104,
              height: 104,
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [Color(0xFF60a5fa), Color(0xFF7C3AED)]),
              ),
              child: ClipOval(
                child: Container(
                  color: const Color(0xFF1e3a8a),
                  child: (photoURL != null && photoURL!.isNotEmpty)
                      ? Image.network(photoURL!, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback)
                      : fallback,
                ),
              ),
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Material(
                color: const Color(0xFF3b82f6),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: onEditPressed,
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: Icon(Icons.edit, size: 16, color: Colors.white),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          name,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(email, textAlign: TextAlign.center, style: const TextStyle(color: Colors.white60, fontSize: 14)),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: accent.withOpacity(0.14),
            borderRadius: BorderRadius.circular(30),
            border: Border.all(color: accent.withOpacity(0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(active ? Icons.verified : Icons.lock_outline, size: 16, color: accent),
              const SizedBox(width: 6),
              Text(
                active ? '$planName plan' : 'No active plan',
                style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

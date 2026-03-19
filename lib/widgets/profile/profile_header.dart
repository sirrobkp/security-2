import 'package:flutter/material.dart';

class ProfileHeader extends StatelessWidget {
  final String name;
  final String email;
  final String? photoURL;
  final bool isSubscribed;
  final DateTime? subscriptionExpiry;
  final int maxCameras;
  final String tierName;
  final VoidCallback onEditPressed;

  const ProfileHeader({
    super.key,
    required this.name,
    required this.email,
    this.photoURL,
    required this.isSubscribed,
    this.subscriptionExpiry,
    required this.maxCameras,
    required this.tierName,
    required this.onEditPressed,
  });

  @override
  Widget build(BuildContext context) {
    // Safe initialization with null checks
    final String displayName = name.isNotEmpty ? name : 'User';
    final String displayEmail = email.isNotEmpty ? email : 'No email';
    final String initial = displayName.isNotEmpty ? displayName[0].toUpperCase() : 'U';

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: const Color(0xFF111827).withOpacity(0.5),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: Colors.white.withOpacity(0.05),
        ),
      ),
      child: Row(
        children: [
          // Profile Image
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
              ),
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF3b82f6).withOpacity(0.3),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Center(
              child: (photoURL != null && photoURL!.isNotEmpty)
                  ? ClipOval(
                      child: Image.network(
                        photoURL!,
                        width: 74,
                        height: 74,
                        fit: BoxFit.cover,
                        errorBuilder: (context, error, stackTrace) {
                          print('❌ Failed to load profile image: $error');
                          return Text(
                            initial,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 32,
                              fontWeight: FontWeight.bold,
                            ),
                          );
                        },
                      ),
                    )
                  : Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 16),
          
          // User Info
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  displayEmail,
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.6),
                    fontSize: 14,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 8),
                if (isSubscribed) ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: _getTierColors(tierName),
                      ),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _getTierIcon(tierName),
                          color: Colors.white,
                          size: 12,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          maxCameras > 0 ? '$tierName • $maxCameras Camera${maxCameras > 1 ? 's' : ''}' : tierName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (subscriptionExpiry != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Active until ${_formatDate(subscriptionExpiry!)}',
                      style: TextStyle(
                        color: Colors.white.withOpacity(0.4),
                        fontSize: 10,
                      ),
                    ),
                  ],
                ] else ...[
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFef4444).withOpacity(0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.warning,
                          color: Color(0xFFf87171),
                          size: 12,
                        ),
                        SizedBox(width: 4),
                        Text(
                          'Not Subscribed',
                          style: TextStyle(
                            color: Color(0xFFf87171),
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
          
          // Edit Button
          Container(
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: IconButton(
              onPressed: onEditPressed,
              icon: const Icon(
                Icons.edit,
                color: Color(0xFF60a5fa),
                size: 20,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    try {
      return '${date.day}/${date.month}/${date.year}';
    } catch (e) {
      return 'Invalid date';
    }
  }

  List<Color> _getTierColors(String tier) {
    switch (tier) {
      case 'BASIC':
        return const [Color(0xFF3b82f6), Color(0xFF2563eb)];
      case 'PRO':
        return const [Color(0xFFa855f7), Color(0xFF9333ea)];
      case 'ENTERPRISE':
        return const [Color(0xFFf97316), Color(0xFFea580c)];
      default:
        return const [Color(0xFF22c55e), Color(0xFF16a34a)];
    }
  }

  IconData _getTierIcon(String tier) {
    switch (tier) {
      case 'BASIC':
        return Icons.star_outline;
      case 'PRO':
        return Icons.star_half;
      case 'ENTERPRISE':
        return Icons.star;
      default:
        return Icons.check_circle;
    }
  }
}
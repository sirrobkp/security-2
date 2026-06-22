import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import '../models/user_model.dart';

class Header extends StatelessWidget {
  final bool isConnected;
  final UserModel? user;
  final VoidCallback onMenuClick;

  const Header({
    super.key,
    required this.isConnected,
    this.user,
    required this.onMenuClick,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: const Color(0xFF0a0e1a).withOpacity(0.8),
        border: Border(
          bottom: BorderSide(
            color: Colors.white.withOpacity(0.05),
          ),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Left side - Logo and Title
          Row(
            children: [
              // SVG Logo Container
              Container(
                padding: const EdgeInsets.all(7),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF3b82f6), Color(0xFF0a0e1a).withOpacity(0.8)],
                  ),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: SvgPicture.asset(
                  'assets/icons/logo.svg',
                  width: 24,
                  height: 24,
                  color: Colors.white,
                  placeholderBuilder: (BuildContext context) => Container(
                    width: 24,
                    height: 24,
                    child: const Icon(
                      Icons.shield,
                      color: Colors.white,
                      size: 16,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'SecureVision',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      // LED Indicator (Glowing)
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 500),
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isConnected ? const Color(0xFF4ade80) : const Color(0xFFf87171),
                          boxShadow: [
                            BoxShadow(
                              color: isConnected 
                                  ? const Color(0xFF4ade80).withOpacity(0.6)
                                  : const Color(0xFFf87171).withOpacity(0.6),
                              blurRadius: 6,
                              spreadRadius: 1,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isConnected ? 'Connected' : 'Disconnected',
                        style: TextStyle(
                          color: isConnected
                              ? const Color(0xFF4ade80)
                              : const Color(0xFFf87171),
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          
          // Right side - User Avatar
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // User Avatar
              GestureDetector(
                onTap: onMenuClick,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF3b82f6), Color(0xFF2563eb)],
                    ),
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.3),
                      width: 2,
                    ),
                  ),
                  child: Center(
                    child: _buildAvatarContent(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAvatarContent() {
    // If no user, show default avatar
    if (user == null) {
      return const Text(
        'U',
        style: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      );
    }

    // If has photo URL, try to show it
    if (user!.photoURL != null && user!.photoURL!.isNotEmpty) {
      return ClipOval(
        child: Image.network(
          user!.photoURL!,
          width: 36,
          height: 36,
          fit: BoxFit.cover,
          errorBuilder: (context, error, stackTrace) {
            return _buildInitialAvatar();
          },
        ),
      );
    }

    // No photo, show initial
    return _buildInitialAvatar();
  }

  Widget _buildInitialAvatar() {
    String initial = 'U';
    
    if (user != null && 
        user!.displayName != null && 
        user!.displayName!.isNotEmpty) {
      initial = user!.displayName![0].toUpperCase();
    }
    
    return Text(
      initial,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
    );
  }
}
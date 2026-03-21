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
                  // boxShadow: [
                  //   BoxShadow(
                  //     color: const Color(0xFF3b82f6).withOpacity(0.25),
                  //     blurRadius: 10,
                  //     offset: const Offset(0, 4),
                  //   ),
                  // ],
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
                    'Nixx',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Row(
                    children: [
                      Icon(
                        isConnected ? Icons.wifi : Icons.wifi_off,
                        color: isConnected
                            ? const Color(0xFF4ade80)
                            : const Color(0xFFf87171),
                        size: 12,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        isConnected ? 'online' : 'offline',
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
          
          // Right side - User Avatar and Menu Button
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // User Avatar (always show something, never crash)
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
                    child: _buildAvatarContent(), // Fixed method
                  ),
                ),
              ),
              // const SizedBox(width: 8),
              
              // Menu Button (hamburger)
              // Material(
              //   color: Colors.transparent,
              //   child: InkWell(
              //     onTap: onMenuClick,
              //     borderRadius: BorderRadius.circular(12),
              //     child: Container(
              //       padding: const EdgeInsets.all(8),
              //       decoration: BoxDecoration(
              //         color: Colors.white.withOpacity(0.1),
              //         borderRadius: BorderRadius.circular(12),
              //       ),
              //       child: const Icon(
              //         Icons.menu,
              //         color: Colors.white,
              //         size: 20,
              //       ),
              //     ),
              //   ),
              // ),
            ],
          ),
        ],
      ),
    );
  }

  // Fixed method with null safety - NO INDEX OUT OF RANGE ERRORS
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
            // If image fails, show initial with SAFE access
            return _buildInitialAvatar();
          },
        ),
      );
    }

    // No photo, show initial with SAFE access
    return _buildInitialAvatar();
  }

  // Helper method to safely get initial letter
  Widget _buildInitialAvatar() {
    String initial = 'U'; // Default
    
    if (user != null && 
        user!.displayName != null && 
        user!.displayName!.isNotEmpty) {
      // SAFELY get first character - check if string is not empty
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
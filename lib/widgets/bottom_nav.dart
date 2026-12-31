import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../providers/app_state.dart';

class BottomNav extends StatefulWidget {
  final String activeTab;
  final Function(String) onTabChange;

  const BottomNav({
    super.key,
    required this.activeTab,
    required this.onTabChange,
  });

  @override
  State<BottomNav> createState() => _BottomNavState();
}

class _BottomNavState extends State<BottomNav> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _slideAnimation;
  int _currentIndex = 0;
  
  // Define icons for each item
  final List<Map<String, dynamic>> _items = [
    {
      'id': 'monitor', 
      'icon_regular': LucideIcons.house,
      'icon_filled': FluentIcons.home_12_filled,
      'label': 'Monitor',
    },
    {
      'id': 'alerts', 
      'icon_regular': LucideIcons.bell, 
      'icon_filled': LucideIcons.bell, 
      'label': 'Alerts',
    },
    {
      'id': 'settings', 
      'icon_regular': LucideIcons.settings, 
      'icon_filled': LucideIcons.settings, 
      'label': 'Settings',
    },
    {
      'id': 'upgrade', 
      'icon_regular': LucideIcons.crown,
      'icon_filled': LucideIcons.crown,
      'label': 'Upgrade',
    },
  ];

  @override
  void initState() {
    super.initState();
    _currentIndex = _items.indexWhere((item) => item['id'] == widget.activeTab);
    if (_currentIndex == -1) _currentIndex = 0;
    
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    
    _slideAnimation = Tween<double>(
      begin: _currentIndex.toDouble(),
      end: _currentIndex.toDouble(),
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOutCubic,
    ));
  }

  @override
  void didUpdateWidget(BottomNav oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.activeTab != widget.activeTab) {
      final newIndex = _items.indexWhere((item) => item['id'] == widget.activeTab);
      if (newIndex != -1 && newIndex != _currentIndex) {
        _animateToIndex(newIndex);
      }
    }
  }

  void _animateToIndex(int newIndex) {
    _slideAnimation = Tween<double>(
      begin: _currentIndex.toDouble(),
      end: newIndex.toDouble(),
    ).animate(CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOutCubic,
    ));
    
    _animationController.forward(from: 0.0).then((_) {
      setState(() {
        _currentIndex = newIndex;
      });
    });
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<AppState>(
      builder: (context, appState, child) {
        final int alertCount = appState.unreadAlertCount;
        
        // The phone reports how much room its own controls need. Android's
        // buttons must be fully cleared. The iPhone home indicator is a thin
        // line, so the bar can sit lower, inside the reported area.
        final double inset = MediaQuery.of(context).viewPadding.bottom;
        final bool isIOS = Theme.of(context).platform == TargetPlatform.iOS;
        final double bottomGap = isIOS ? (inset > 0 ? inset - 14 : 12) : inset + 8;

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(35),
            child: BackdropFilter(
              // Frosted glass: content stays faintly visible as it scrolls behind.
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Container(
                height: 70,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: const Color(0xFF111827).withOpacity(0.65),
                  borderRadius: BorderRadius.circular(35),
                  border: Border.all(color: Colors.white.withOpacity(0.12)),
                ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: List.generate(_items.length, (index) {
                  final item = _items[index];
                  final bool isActive = index == _currentIndex;
                  final bool showBadge = item['id'] == 'alerts' && alertCount > 0;
                  
                  return Expanded(
                    child: GestureDetector(
                      onTap: () {
                        if (index != _currentIndex) {
                          widget.onTabChange(item['id'] as String);
                        }
                      },
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.center,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              // Icon - Filled when active, regular when inactive
                              Icon(
                                isActive 
                                    ? item['icon_filled'] as IconData
                                    : item['icon_regular'] as IconData,
                                color: isActive
                                    ? const Color(0xFF60a5fa)
                                    : Colors.white.withOpacity(0.5),
                                size: 24,
                              ),
                              const SizedBox(height: 2),
                              // Label
                              Text(
                                item['label'] as String,
                                style: TextStyle(
                                  color: isActive
                                      ? const Color(0xFF60a5fa)
                                      : Colors.white.withOpacity(0.7),
                                  fontSize: 11,
                                  fontWeight: isActive ? FontWeight.w600 : FontWeight.normal,
                                ),
                              ),
                            ],
                          ),
                          // Badge for Alerts - OVERLAPS the top-right corner of the icon
                          if (showBadge)
                            Positioned(
                              top: 2,
                              right: 22,
                              child: Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFef4444),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: const Color(0xFF0a0e1a),
                                    width: 1.5,
                                  ),
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 18,
                                  minHeight: 18,
                                ),
                                child: Center(
                                  child: Text(
                                    alertCount > 99 ? '99+' : alertCount.toString(),
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 9,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ),
              ),
            ),
          ),
        );
      },
    );
  }
}

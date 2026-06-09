import 'package:flutter/material.dart';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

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
  
  // Define both regular and filled icons for each item
  final List<Map<String, dynamic>> _items = [
    {
      'id': 'monitor', 
      'icon_regular': FluentIcons.home_12_regular, 
      'icon_filled': FluentIcons.home_12_filled, 
      'label': 'Monitor'
    },
    {
      'id': 'alerts', 
      'icon_regular': FluentIcons.warning_12_regular, 
      'icon_filled': FluentIcons.warning_12_filled, 
      'label': 'Alerts'
    },
    {
      'id': 'settings', 
      'icon_regular': LucideIcons.settings, 
      'icon_filled': LucideIcons.settings, 
      'label': 'Settings'
    },
    {
      'id': 'chat', 
      'icon_regular': FluentIcons.person_12_regular, 
      'icon_filled': FluentIcons.person_12_filled, 
      'label': 'Profile'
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
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(32),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.2),
            blurRadius: 15,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(32),
        child: Container(
          height: 70,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: const Color(0xFF0a0e1a).withOpacity(0.7),
            border: Border(
              top: BorderSide(
                color: Colors.white.withOpacity(0.08),
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(_items.length, (index) {
              final item = _items[index];
              final bool isActive = index == _currentIndex;
              
              return Expanded(
                child: GestureDetector(
                  onTap: () {
                    if (index != _currentIndex) {
                      widget.onTabChange(item['id'] as String);
                    }
                  },
                  child: Container(
                    height: 70,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(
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
                          fill: isActive
                                    ? 1.0
                                    : 0,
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
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
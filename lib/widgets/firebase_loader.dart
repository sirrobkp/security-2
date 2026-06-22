import 'dart:math';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../providers/loader_provider.dart';

class FirebaseLoader extends StatelessWidget {
  const FirebaseLoader({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<LoaderProvider>(
      builder: (context, loaderProvider, child) {
        return _LoaderContent(loaderProvider: loaderProvider);
      },
    );
  }
}

class _LoaderContent extends StatefulWidget {
  final LoaderProvider loaderProvider;
  const _LoaderContent({required this.loaderProvider});

  @override
  State<_LoaderContent> createState() => _LoaderContentState();
}

class _LoaderContentState extends State<_LoaderContent>
    with TickerProviderStateMixin {
  late AnimationController _outerRingCtrl;
  late AnimationController _innerRingCtrl;
  late AnimationController _glowCtrl;
  late AnimationController _logoPulseCtrl;
  late AnimationController _successFlashCtrl;

  @override
  void initState() {
    super.initState();
    _initControllers();
  }

  void _initControllers() {
    _outerRingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 9),
    )..repeat();

    _innerRingCtrl = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 6),
    )..repeat();

    _glowCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 3200),
    )..repeat(reverse: true);

    _logoPulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2800),
    )..repeat(reverse: true);

    _successFlashCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
  }

  @override
  void dispose() {
    _outerRingCtrl.dispose();
    _innerRingCtrl.dispose();
    _glowCtrl.dispose();
    _logoPulseCtrl.dispose();
    _successFlashCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bool isComplete = widget.loaderProvider.isComplete;
    final double progress = widget.loaderProvider.progress;
    final String message = widget.loaderProvider.currentMessage;

    return Scaffold(
      backgroundColor: const Color(0xFF080B14),
      body: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            _buildAmbientGlow(),
            // _buildOuterRing(),
            // _buildInnerRing(),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildLogoWidget(isComplete),
                const SizedBox(height: 10),
                _buildAppNameBlock(isComplete, message),
                const SizedBox(height: 22),
                _buildProgressBar(progress),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAmbientGlow() {
    return AnimatedBuilder(
      animation: _glowCtrl,
      builder: (context, child) {
        return Transform.scale(
          scale: 1.0 + _glowCtrl.value * 0.12,
          child: Opacity(
            opacity: 0.7 + _glowCtrl.value * 0.3,
            child: Container(
              width: 320,
              height: 320,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    const Color(0xFF3871C1).withOpacity(0.18),
                    Colors.transparent,
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildOuterRing() {
    return AnimatedBuilder(
      animation: _outerRingCtrl,
      builder: (context, child) {
        return Transform.rotate(
          angle: _outerRingCtrl.value * 2 * pi,
          child: CustomPaint(
            size: const Size(180, 180),
            painter: _ArcPainter(
              sweepFraction: 0.34,
              color: const Color(0xFF3871C1),
              strokeWidth: 1.5,
              fadeEnds: true,
            ),
          ),
        );
      },
    );
  }

  Widget _buildInnerRing() {
    return AnimatedBuilder(
      animation: _innerRingCtrl,
      builder: (context, child) {
        return Transform.rotate(
          angle: -_innerRingCtrl.value * 2 * pi,
          child: CustomPaint(
            size: const Size(148, 148),
            painter: _ArcPainter(
              sweepFraction: 0.14,
              color: const Color(0xFF3871C1),
              strokeWidth: 1.0,
              opacity: 0.25,
              fadeEnds: false,
            ),
          ),
        );
      },
    );
  }

  Widget _buildLogoWidget(bool isComplete) {
    return SizedBox(
      width: 70,
      height: 70,
      child: Stack(
        alignment: Alignment.center,
        children: [
          // if (isComplete)
            // AnimatedBuilder(
            //   animation: _successFlashCtrl,
            //   builder: (context, child) {
            //     return Opacity(
            //       opacity: (1 - _successFlashCtrl.value).clamp(0, 1),
            //       child: Transform.scale(
            //         scale: 0.8 + _successFlashCtrl.value * 0.8,
            //         child: Container(
            //           width: 96,
            //           height: 96,
            //           decoration: BoxDecoration(
            //             shape: BoxShape.circle,
            //             border: Border.all(
            //               color: const Color(0xFF3871C1).withOpacity(0.8),
            //               width: 2,
            //             ),
            //           ),
            //         ),
            //       ),
            //     );
            //   },
            // ),
          AnimatedBuilder(
            animation: _logoPulseCtrl,
            builder: (context, child) {
              final scale = isComplete ? 1.0 : 1.0 + _logoPulseCtrl.value * 0.03;
              return Transform.scale(
                scale: scale,
                child: SvgPicture.asset(
                  'assets/icons/logo.svg',
                  width: 70,
                  height: 70,
                  placeholderBuilder: (context) => Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      color: const Color(0xFF3871C1).withOpacity(0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      LucideIcons.shield,
                      color: Color(0xFF3871C1),
                      size: 48,
                    ),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildAppNameBlock(bool isComplete, String message) {
    return Column(
      children: [
        const Text(
          "SECUREVISION",
          style: TextStyle(
            color: Colors.white,
            fontSize: 18,
            fontWeight: FontWeight.w800,
            letterSpacing: 4,
          ),
        ),
        const SizedBox(height: 6),
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 300),
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.3),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: Text(
            isComplete ? "Ready" : message,
            key: ValueKey(isComplete ? "done" : message),
            style: TextStyle(
              color: Colors.white.withOpacity(0.38),
              fontSize: 11,
              letterSpacing: 1,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProgressBar(double progress) {
    return SizedBox(
      width: 140,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: Stack(
          children: [
            Container(
              height: 2,
              color: const Color(0xFF3871C1).withOpacity(0.18),
            ),
            AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
              height: 2,
              width: 140 * progress,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [
                    const Color(0xFF3871C1),
                    const Color(0xFF3871C1).withOpacity(0.5),
                  ],
                ),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF3871C1).withOpacity(0.6),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  final double sweepFraction;
  final Color color;
  final double strokeWidth;
  final double opacity;
  final bool fadeEnds;

  const _ArcPainter({
    required this.sweepFraction,
    required this.color,
    required this.strokeWidth,
    this.opacity = 1.0,
    this.fadeEnds = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final sweep = sweepFraction * 2 * pi;

    if (fadeEnds) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..shader = SweepGradient(
          colors: [
            color.withOpacity(0),
            color.withOpacity(0.9),
            color.withOpacity(0),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect);

      canvas.drawArc(rect.deflate(strokeWidth / 2), -pi / 2, sweep, false, paint);
    } else {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..color = color.withOpacity(opacity);

      canvas.drawArc(rect.deflate(strokeWidth / 2), -pi / 2, sweep, false, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _ArcPainter oldDelegate) => false;
}
import 'dart:async';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'package:lucide_icons_flutter/lucide_icons.dart';

class CameraView extends StatefulWidget {
  final bool isLive;
  final String cameraId;
  final bool threatDetected;
  final Widget? cameraFeed;
  final VoidCallback? onPersonDetectionToggle;
  final VoidCallback? onFireDetectionToggle;
  final bool personDetectionEnabled;
  final bool fireDetectionEnabled;

  const CameraView({
    super.key,
    this.isLive = true,
    this.cameraId = "CAM 01",
    this.threatDetected = false,
    this.cameraFeed,
    this.onPersonDetectionToggle,
    this.onFireDetectionToggle,
    this.personDetectionEnabled = true,
    this.fireDetectionEnabled = true,
  });

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView>
    with TickerProviderStateMixin {
  late AnimationController _scanLineController;
  late AnimationController _livePulseController;
  late AnimationController _threatBorderController;
  Timer? _timer;
  DateTime _currentTime = DateTime.now();

  @override
  void initState() {
    super.initState();
    
    _scanLineController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 3),
    )..repeat();
    
    _livePulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    
    _threatBorderController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..repeat(reverse: true);
    
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _currentTime = DateTime.now();
        });
      }
    });
  }

  @override
  void dispose() {
    _scanLineController.dispose();
    _livePulseController.dispose();
    _threatBorderController.dispose();
    _timer?.cancel();
    super.dispose();
  }

  String _formatTimestamp() {
    return '${_currentTime.year}-${_currentTime.month.toString().padLeft(2, '0')}-${_currentTime.day.toString().padLeft(2, '0')}  ${_currentTime.hour.toString().padLeft(2, '0')}:${_currentTime.minute.toString().padLeft(2, '0')}:${_currentTime.second.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _threatBorderController,
      builder: (context, child) {
        return Container(
          margin: const EdgeInsets.symmetric(vertical: 0),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFF00D4FF).withOpacity(0.15),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
            border: widget.threatDetected
                ? Border.all(
                    color: const Color(0xFFFF3B3B).withOpacity(0.5 + _threatBorderController.value * 0.5),
                    width: 2,
                  )
                : null,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Camera Feed
                  Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0D1117), Color(0xFF1A2332)],
                      ),
                    ),
                    child: widget.cameraFeed ?? _buildPlaceholderFeed(),
                  ),

                  // Grid Overlay - Smaller squares (more grid lines)
                  CustomPaint(
                    painter: SurveillanceGridPainter(
                      threatDetected: widget.threatDetected,
                    ),
                    size: Size.infinite,
                  ),

                  // Scan Line Animation
                  _buildScanLine(),

                  // LIVE Badge (Top Left)
                  Positioned(
                    top: 12,
                    left: 12,
                    child: _buildLiveBadge(),
                  ),

                  // Camera Info Badge (Top Right)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: _buildCameraInfoBadge(),
                  ),

                  // Timestamp (Bottom Left)
                  Positioned(
                    bottom: 12,
                    left: 12,
                    child: _buildTimestamp(),
                  ),

                  // Status Icons (Bottom Right)
                  Positioned(
                    bottom: 12,
                    right: 12,
                    child: _buildStatusIcons(),
                  ),

                  // Threat Detection Overlay
                  if (widget.threatDetected) _buildThreatOverlay(),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildScanLine() {
    return AnimatedBuilder(
      animation: _scanLineController,
      builder: (context, child) {
        return Positioned(
          top: _scanLineController.value * (MediaQuery.of(context).size.height - 200),
          left: 0,
          right: 0,
          child: Container(
            height: 2,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  Colors.transparent,
                  const Color(0xFF00D4FF).withOpacity(0.8),
                  Colors.transparent,
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildPlaceholderFeed() {
    return Container(
      color: const Color(0xFF0D1117),
      child: const Center(
        child: Icon(
          Icons.videocam_off,
          color: Colors.white24,
          size: 48,
        ),
      ),
    );
  }

  Widget _buildLiveBadge() {
    return AnimatedBuilder(
      animation: _livePulseController,
      builder: (context, child) {
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: const Color(0xFFFF3B3B).withOpacity(0.85),
            borderRadius: BorderRadius.circular(8),
            boxShadow: [
              BoxShadow(
                color: const Color(0xFFFF3B3B).withOpacity(0.4),
                blurRadius: 8,
                spreadRadius: 1,
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.white.withOpacity(0.8),
                      blurRadius: 4,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              const Text(
                'LIVE',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.5,
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCameraInfoBadge() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.6),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.white.withOpacity(0.2)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                FluentIcons.video_16_filled,
                size: 10,
                color: Color.fromARGB(255, 247, 248, 248),
              ),
              const SizedBox(width: 4),
              Text(
                widget.cameraId,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTimestamp() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.5),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        _formatTimestamp(),
        style: const TextStyle(
          fontFamily: 'Courier',
          color: Color.fromARGB(255, 251, 252, 252),
          fontSize: 11,
          fontWeight: FontWeight.w600,
          letterSpacing: 1,
        ),
      ),
    );
  }

  Widget _buildStatusIcons() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter(
        filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.5),
            borderRadius: BorderRadius.circular(20),
            // border: Border.all(
            //   color: const Color(0xFF00D4FF).withOpacity(0.3),
            //   width: 0.5,
            // ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: widget.onPersonDetectionToggle,
                child: Icon(
                  widget.personDetectionEnabled
                      ? LucideIcons.shield
                      : LucideIcons.shield,
                  size: 14,
                  color: widget.personDetectionEnabled
                      ? const Color(0xFF00FF88)
                      : Colors.white,
                ),
              ),
              const SizedBox(width: 12),
              GestureDetector(
                onTap: widget.onFireDetectionToggle,
                child: Icon(
                  widget.fireDetectionEnabled ? Icons.local_fire_department : Icons.local_fire_department,
                  size: 14,
                  color: widget.fireDetectionEnabled
                      ? const Color(0xFFFF6600)
                      : Colors.white,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThreatOverlay() {
    return Positioned.fill(
      child: Stack(
        children: [
          Container(
            color: Colors.black.withOpacity(0.3),
          ),
          Positioned(
            top: MediaQuery.of(context).size.height * 0.25,
            left: MediaQuery.of(context).size.width * 0.2,
            right: MediaQuery.of(context).size.width * 0.2,
            bottom: MediaQuery.of(context).size.height * 0.45,
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(
                  color: const Color(0xFFFF3B3B),
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Stack(
                children: [
                  Positioned(
                    top: -4,
                    left: -4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                          left: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -4,
                    right: -4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        border: Border(
                          top: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                          right: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -4,
                    left: -4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                          left: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: -4,
                    right: -4,
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                          right: BorderSide(color: const Color(0xFFFF3B3B), width: 2),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -20,
                    left: 0,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFF3B3B),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.warning, size: 10, color: Colors.white),
                          SizedBox(width: 4),
                          Text(
                            'THREAT DETECTED',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// Custom Painter for Surveillance Grid - PERFECT SQUARES
class SurveillanceGridPainter extends CustomPainter {
  final bool threatDetected;

  SurveillanceGridPainter({this.threatDetected = false});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF00D4FF).withOpacity(threatDetected ? 0.35 : 0.25)
      ..strokeWidth = 0.6
      ..style = PaintingStyle.stroke;

    final double width = size.width;
    final double height = size.height;

    // Horizontal lines for 9 rows (creates square cells with 16 columns)
    for (int i = 1; i <= 8; i++) {
      final y = (height / 9) * i;
      canvas.drawLine(Offset(0, y), Offset(width, y), paint);
    }

    // Vertical lines for 16 columns (creates square cells with 9 rows)
    for (int i = 1; i <= 15; i++) {
      final x = (width / 16) * i;
      canvas.drawLine(Offset(x, 0), Offset(x, height), paint);
    }

    // Corner bracket markers
    final cornerPaint = Paint()
      ..color = const Color(0xFF00D4FF).withOpacity(0.6)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    // Draw corner brackets
    _drawCornerBracket(canvas, Offset(0, 0), cornerPaint, isTopLeft: true);
    _drawCornerBracket(canvas, Offset(width, 0), cornerPaint, isTopRight: true);
    _drawCornerBracket(canvas, Offset(0, height), cornerPaint, isBottomLeft: true);
    _drawCornerBracket(canvas, Offset(width, height), cornerPaint, isBottomRight: true);

    // Center crosshair
    final crosshairPaint = Paint()
      ..color = const Color(0xFF00FF88).withOpacity(0.4)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    final centerX = width / 2;
    final centerY = height / 2;

    canvas.drawLine(Offset(centerX - 12, centerY), Offset(centerX + 12, centerY), crosshairPaint);
    canvas.drawLine(Offset(centerX, centerY - 12), Offset(centerX, centerY + 12), crosshairPaint);
  }

  void _drawCornerBracket(Canvas canvas, Offset pos, Paint paint,
      {bool isTopLeft = false, bool isTopRight = false, bool isBottomLeft = false, bool isBottomRight = false}) {
    const int armLength = 10;

    if (isTopLeft) {
      canvas.drawLine(Offset(pos.dx + armLength, pos.dy), pos, paint);
      canvas.drawLine(pos, Offset(pos.dx, pos.dy + armLength), paint);
    } else if (isTopRight) {
      canvas.drawLine(Offset(pos.dx - armLength, pos.dy), pos, paint);
      canvas.drawLine(pos, Offset(pos.dx, pos.dy + armLength), paint);
    } else if (isBottomLeft) {
      canvas.drawLine(Offset(pos.dx + armLength, pos.dy), pos, paint);
      canvas.drawLine(pos, Offset(pos.dx, pos.dy - armLength), paint);
    } else if (isBottomRight) {
      canvas.drawLine(Offset(pos.dx - armLength, pos.dy), pos, paint);
      canvas.drawLine(pos, Offset(pos.dx, pos.dy - armLength), paint);
    }
  }

  @override
  bool shouldRepaint(covariant SurveillanceGridPainter oldDelegate) {
    return oldDelegate.threatDetected != threatDetected;
  }
}
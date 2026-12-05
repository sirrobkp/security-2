import 'dart:async';
import 'package:fluentui_system_icons/fluentui_system_icons.dart';
import 'package:flutter/material.dart';
import 'dart:ui' as ui;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'zone_widgets.dart';

class CameraView extends StatefulWidget {
  final bool isLive;
  final String cameraId;
  final bool threatDetected;
  final Widget? cameraFeed;
  final VoidCallback? onPersonDetectionToggle;
  final VoidCallback? onFireDetectionToggle;
  final bool personDetectionEnabled;
  final bool fireDetectionEnabled;

  /// Non-null while the user is drawing a detection zone on this view.
  final ZoneEditorController? zoneEditor;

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
    this.zoneEditor,
  });

  @override
  State<CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<CameraView> with TickerProviderStateMixin {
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
                  // Camera Feed Container
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [Color(0xFF0D1117), Color(0xFF1A2332)],
                      ),
                    ),
                    child: widget.cameraFeed ?? _buildPlaceholderFeed(),
                  ),

                  // Detection zone (read-only) — dims everything outside it
                  if (widget.zoneEditor == null)
                    const ZoneOverlay(key: ValueKey('zone-overlay')),

                  // Grid Overlay
                  CustomPaint(
                    painter: SurveillanceGridPainter(
                      threatDetected: widget.threatDetected,
                    ),
                    size: Size.infinite,
                  ),

                  // Scan Line Animation (hidden while drawing — too distracting)
                  if (widget.zoneEditor == null) _buildScanLine(),

                  // Zone drawing canvas (touch + TV remote)
                  if (widget.zoneEditor != null)
                    ZoneEditorCanvas(
                      key: const ValueKey('zone-editor'),
                      controller: widget.zoneEditor!,
                    ),

                  // LIVE Badge (Top Left) — hidden while drawing a zone (less distracting)
                  if (widget.zoneEditor == null)
                    Positioned(
                      top: 12,
                      left: 12,
                      child: _buildLiveBadge(),
                    ),

                  // Camera Info Badge (Top Right) - hidden while drawing a zone (less distracting)
                  if (widget.zoneEditor == null)
                    Positioned(
                      top: 12,
                      right: 12,
                      child: _buildCameraInfoBadge(),
                    ),

                  // Timestamp (Bottom Left) — hidden while drawing a zone
                  if (widget.zoneEditor == null)
                    Positioned(
                      bottom: 12,
                      left: 12,
                      child: _buildTimestamp(),
                    ),

                  // Status Icons (Bottom Right) — person/fire detection toggles, hidden while drawing a zone
                  if (widget.zoneEditor == null)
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
          LucideIcons.videoOff,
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
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _StatusIconButton(
                onTap: widget.onPersonDetectionToggle,
                icon: LucideIcons.shield,
                color: widget.personDetectionEnabled
                    ? const Color(0xFF00FF88)
                    : Colors.white,
              ),
              const SizedBox(width: 4),
              _StatusIconButton(
                onTap: widget.onFireDetectionToggle,
                icon: Icons.local_fire_department,
                color: widget.fireDetectionEnabled
                    ? const Color(0xFFFF6600)
                    : Colors.white,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildThreatOverlay() {
    return Positioned.fill(
      child: IgnorePointer(
        child: Container(
          color: Colors.black.withOpacity(0.3),
        ),
      ),
    );
  }
}

/// A status icon that works with touch AND a TV remote (focus ring + OK).
class _StatusIconButton extends StatelessWidget {
  const _StatusIconButton({
    required this.onTap,
    required this.icon,
    required this.color,
  });

  final VoidCallback? onTap;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return TvFocusable(
      onActivate: onTap,
      borderRadius: 20,
      builder: (context, focused) => Padding(
        // Bigger hit area than the 14px glyph so it's usable with a finger or a D-pad.
        padding: const EdgeInsets.all(6),
        child: Icon(icon, size: 16, color: color),
      ),
    );
  }
}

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

    for (int i = 1; i <= 8; i++) {
      final y = (height / 9) * i;
      canvas.drawLine(Offset(0, y), Offset(width, y), paint);
    }

    for (int i = 1; i <= 15; i++) {
      final x = (width / 16) * i;
      canvas.drawLine(Offset(x, 0), Offset(x, height), paint);
    }

    final cornerPaint = Paint()
      ..color = const Color(0xFF00D4FF).withOpacity(0.6)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    _drawCornerBracket(canvas, Offset(0, 0), cornerPaint, isTopLeft: true);
    _drawCornerBracket(canvas, Offset(width, 0), cornerPaint, isTopRight: true);
    _drawCornerBracket(canvas, Offset(0, height), cornerPaint, isBottomLeft: true);
    _drawCornerBracket(canvas, Offset(width, height), cornerPaint, isBottomRight: true);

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
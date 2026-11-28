import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/zone_service.dart';

// ─────────────────────────────────────────────────────────────────────────
// Detection-zone UI. Built for touch AND for a TV remote:
//  * every control is focusable with a clear focus ring, and activates with
//    OK/Enter/Select as well as a tap;
//  * the drawing canvas has a D-pad cursor (arrows move, OK adds/picks up a
//    corner, Delete removes one) and hands focus to the toolbar when you
//    push past its bottom edge.
// ─────────────────────────────────────────────────────────────────────────

class ZoneColors {
  ZoneColors._();
  static const Color accent = Color(0xFF00D4FF);
  static const Color good = Color(0xFF00FF88);
  static const Color warn = Color(0xFFFFB020);
  static const Color bad = Color(0xFFFF3B3B);
  static const Color surface = Color(0xFF0D1117);
}

/// TVs and tablets get bigger controls and text.
bool zoneIsLargeScreen(BuildContext context) {
  final s = MediaQuery.of(context).size;
  return s.width >= 900 || s.shortestSide >= 600;
}

// ── Focusable building block ─────────────────────────────────────────────

class TvFocusable extends StatefulWidget {
  const TvFocusable({
    super.key,
    required this.builder,
    required this.onActivate,
    this.autofocus = false,
    this.focusNode,
    this.borderRadius = 14,
    this.enabled = true,
  });

  final Widget Function(BuildContext context, bool focused) builder;
  final VoidCallback? onActivate;
  final bool autofocus;
  final FocusNode? focusNode;
  final double borderRadius;
  final bool enabled;

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled && widget.onActivate != null;
    return FocusableActionDetector(
      enabled: enabled,
      autofocus: widget.autofocus,
      focusNode: widget.focusNode,
      mouseCursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onShowFocusHighlight: (value) {
        if (mounted) setState(() => _focused = value);
      },
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onActivate?.call();
            return null;
          },
        ),
      },
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? widget.onActivate : null,
        child: AnimatedScale(
          scale: _focused ? 1.06 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOut,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.borderRadius),
              border: Border.all(
                color: _focused ? Colors.white : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: _focused
                  ? [
                      BoxShadow(
                        color: ZoneColors.accent.withOpacity(0.55),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: widget.builder(context, _focused),
          ),
        ),
      ),
    );
  }
}

enum ZoneButtonStyle { primary, secondary, danger, ghost }

class ZoneButton extends StatelessWidget {
  const ZoneButton({
    super.key,
    required this.label,
    required this.icon,
    required this.onPressed,
    this.style = ZoneButtonStyle.secondary,
    this.autofocus = false,
    this.focusNode,
    this.expand = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final ZoneButtonStyle style;
  final bool autofocus;
  final FocusNode? focusNode;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final large = zoneIsLargeScreen(context);
    final enabled = onPressed != null;

    Color fg;
    BoxDecoration deco;
    switch (style) {
      case ZoneButtonStyle.primary:
        fg = Colors.white;
        deco = BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFF0EA5E9), Color(0xFF2563EB)],
          ),
          borderRadius: BorderRadius.circular(12),
        );
        break;
      case ZoneButtonStyle.danger:
        fg = const Color(0xFFFF8A8A);
        deco = BoxDecoration(
          color: ZoneColors.bad.withOpacity(0.16),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: ZoneColors.bad.withOpacity(0.5)),
        );
        break;
      case ZoneButtonStyle.ghost:
        fg = Colors.white.withOpacity(0.85);
        deco = BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withOpacity(0.14)),
        );
        break;
      case ZoneButtonStyle.secondary:
        fg = Colors.white;
        deco = BoxDecoration(
          color: Colors.white.withOpacity(0.09),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white.withOpacity(0.16)),
        );
        break;
    }

    return Opacity(
      opacity: enabled ? 1.0 : 0.38,
      child: TvFocusable(
        autofocus: autofocus,
        focusNode: focusNode,
        enabled: enabled,
        onActivate: onPressed,
        borderRadius: 14,
        builder: (context, focused) {
          return Container(
            height: large ? 56 : 46,
            padding: EdgeInsets.symmetric(horizontal: large ? 22 : 16),
            decoration: deco,
            child: Row(
              mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: large ? 24 : 20, color: fg),
                SizedBox(width: large ? 10 : 8),
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: large ? 17 : 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// ── Editor state ─────────────────────────────────────────────────────────

/// Holds the zone being drawn (a draft — nothing is saved until the user
/// presses Save) plus the cursor/selection used for D-pad editing.
class ZoneEditorController extends ChangeNotifier {
  ZoneEditorController({List<Offset>? initial})
      : _points = List<Offset>.of(initial ?? const <Offset>[]);

  static const int maxPoints = 12;

  final List<Offset> _points;
  final List<List<Offset>> _undo = [];
  int? _selected;
  Offset _cursor = const Offset(0.5, 0.5);
  bool _grabbing = false;
  bool _keyboardMode = false;

  List<Offset> get points => List<Offset>.unmodifiable(_points);
  int? get selected => _selected;
  Offset get cursor => _cursor;
  bool get grabbing => _grabbing;
  bool get keyboardMode => _keyboardMode;
  bool get canSave => _points.length >= 3;
  bool get canUndo => _undo.isNotEmpty;
  bool get hasSelection => _selected != null;

  void _pushUndo() {
    _undo.add(List<Offset>.of(_points));
    if (_undo.length > 40) _undo.removeAt(0);
  }

  Offset _clamp(Offset p) => Offset(
        p.dx.clamp(0.0, 1.0).toDouble(),
        p.dy.clamp(0.0, 1.0).toDouble(),
      );

  /// Index of the corner within [radiusPx] of [n], or null.
  int? hitTest(Offset n, Size size, double radiusPx) {
    int? best;
    double bestDist = radiusPx;
    for (int i = 0; i < _points.length; i++) {
      final dx = (_points[i].dx - n.dx) * size.width;
      final dy = (_points[i].dy - n.dy) * size.height;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d <= bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }

  /// Adds a corner. Once there are 3+, the new corner is inserted on the
  /// nearest edge so the outline stays tidy instead of criss-crossing.
  bool addPointAt(Offset n) {
    if (_points.length >= maxPoints) return false;
    _pushUndo();
    final p = _clamp(n);
    if (_points.length < 3) {
      _points.add(p);
      _selected = _points.length - 1;
    } else {
      final edge = ZoneGeometry.nearestEdgeIndex(_points, p);
      _points.insert(edge + 1, p);
      _selected = edge + 1;
    }
    _grabbing = false;
    notifyListeners();
    return true;
  }

  void selectIndex(int? index) {
    _selected = index;
    _grabbing = false;
    notifyListeners();
  }

  void beginDrag(int index) {
    _pushUndo();
    _selected = index;
    notifyListeners();
  }

  void dragTo(Offset n) {
    final i = _selected;
    if (i == null || i >= _points.length) return;
    _points[i] = _clamp(n);
    notifyListeners();
  }

  void moveCursor(double dx, double dy) {
    _cursor = _clamp(Offset(_cursor.dx + dx, _cursor.dy + dy));
    final i = _selected;
    if (_grabbing && i != null && i < _points.length) {
      _points[i] = _cursor;
    }
    notifyListeners();
  }

  /// OK on the remote: drop a corner being carried, pick up a corner under
  /// the cursor, or add a new one.
  void activateAtCursor(Size size, double radiusPx) {
    if (_grabbing) {
      _grabbing = false;
      notifyListeners();
      return;
    }
    final hit = hitTest(_cursor, size, radiusPx);
    if (hit != null) {
      _pushUndo();
      _selected = hit;
      _grabbing = true;
      _cursor = _points[hit];
      notifyListeners();
    } else {
      addPointAt(_cursor);
    }
  }

  void cancelGrab() {
    if (_grabbing || _selected != null) {
      _grabbing = false;
      _selected = null;
      notifyListeners();
    }
  }

  void deleteSelected() {
    final i = _selected;
    if (i == null || i >= _points.length) return;
    _pushUndo();
    _points.removeAt(i);
    _selected = null;
    _grabbing = false;
    notifyListeners();
  }

  void undo() {
    if (_undo.isEmpty) return;
    final prev = _undo.removeLast();
    _points
      ..clear()
      ..addAll(prev);
    _selected = null;
    _grabbing = false;
    notifyListeners();
  }

  void clear() {
    if (_points.isEmpty) return;
    _pushUndo();
    _points.clear();
    _selected = null;
    _grabbing = false;
    notifyListeners();
  }

  /// Quick start: a centred rectangle the user can then reshape.
  void rectangle() {
    _pushUndo();
    _points
      ..clear()
      ..addAll(const [
        Offset(0.15, 0.15),
        Offset(0.85, 0.15),
        Offset(0.85, 0.85),
        Offset(0.15, 0.85),
      ]);
    _selected = null;
    _grabbing = false;
    notifyListeners();
  }

  void setKeyboardMode(bool value) {
    if (_keyboardMode == value) return;
    _keyboardMode = value;
    notifyListeners();
  }
}

// ── Painter ──────────────────────────────────────────────────────────────

class ZonePainter extends CustomPainter {
  ZonePainter({
    required this.points,
    this.phase = 0,
    this.selected,
    this.cursor,
    this.cursorOnHandle = false,
    this.grabbing = false,
    this.editing = false,
    this.focused = false,
    this.live = const [],
  });

  final List<Offset> points; // normalized view space
  final double phase; // 0..1, repeats — drives the marching outline + pulse
  final int? selected;
  final Offset? cursor;
  final bool cursorOnHandle;
  final bool grabbing;
  final bool editing;
  final bool focused;
  final List<LiveDetection> live;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final pts = points.map((p) => Offset(p.dx * w, p.dy * h)).toList();
    final full = Rect.fromLTWH(0, 0, w, h);
    final closed = pts.length >= 3;

    if (closed) {
      final poly = Path()..addPolygon(pts, true);

      // Dim everything outside so the zone pops.
      final outside = Path.combine(PathOperation.difference, Path()..addRect(full), poly);
      canvas.drawPath(
        outside,
        Paint()..color = Colors.black.withOpacity(editing ? 0.50 : 0.38),
      );

      final b = poly.getBounds();
      canvas.drawPath(
        poly,
        Paint()
          ..shader = ui.Gradient.linear(b.topLeft, b.bottomRight, [
            ZoneColors.accent.withOpacity(0.26),
            ZoneColors.accent.withOpacity(0.08),
          ]),
      );

      canvas.drawPath(
        poly,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 7
          ..color = ZoneColors.accent.withOpacity(0.28)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7),
      );

      if (editing) {
        _dashed(
          canvas,
          poly,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..color = Colors.white.withOpacity(0.92),
          11,
          7,
          phase * 18,
        );
      } else {
        canvas.drawPath(
          poly,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.6
            ..strokeJoin = StrokeJoin.round
            ..color = ZoneColors.accent,
        );
      }
    } else if (pts.length == 2) {
      final line = Path()
        ..moveTo(pts[0].dx, pts[0].dy)
        ..lineTo(pts[1].dx, pts[1].dy);
      _dashed(
        canvas,
        line,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withOpacity(0.8),
        11,
        7,
        phase * 18,
      );
    }

    // Corner handles.
    if (editing) {
      final pulse = (math.sin(phase * 2 * math.pi) + 1) / 2;
      for (int i = 0; i < pts.length; i++) {
        final sel = i == selected;
        final c = pts[i];
        final color = sel ? ZoneColors.warn : ZoneColors.accent;
        final r = sel ? 12.0 : 9.0;
        canvas.drawCircle(
          c,
          r + 6,
          Paint()
            ..color = color.withOpacity(0.35)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
        );
        canvas.drawCircle(c, r, Paint()..color = Colors.white);
        canvas.drawCircle(c, sel ? 6 : 4.5, Paint()..color = color);
        if (sel) {
          canvas.drawCircle(
            c,
            15 + pulse * 6,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2
              ..color = color.withOpacity((1 - pulse) * 0.55),
          );
        }
      }
    }

    // D-pad cursor.
    final cur = cursor;
    if (editing && cur != null) {
      final c = Offset(cur.dx * w, cur.dy * h);
      final col = grabbing
          ? ZoneColors.warn
          : (cursorOnHandle ? ZoneColors.good : Colors.white);
      if (grabbing) {
        canvas.drawCircle(c, 15, Paint()..color = ZoneColors.warn.withOpacity(0.25));
      }
      canvas.drawCircle(
        c,
        15,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.2
          ..color = col,
      );
      final tick = Paint()
        ..strokeWidth = 2.2
        ..strokeCap = StrokeCap.round
        ..color = col;
      canvas.drawLine(c + const Offset(-24, 0), c + const Offset(-10, 0), tick);
      canvas.drawLine(c + const Offset(10, 0), c + const Offset(24, 0), tick);
      canvas.drawLine(c + const Offset(0, -24), c + const Offset(0, -10), tick);
      canvas.drawLine(c + const Offset(0, 10), c + const Offset(0, 24), tick);
      canvas.drawCircle(c, 2.4, Paint()..color = col);
    }

    // Live detection boxes (test overlay): green = counts, red = ignored.
    if (editing) {
      final now = DateTime.now();
      for (final d in live) {
        final age = now.difference(d.at).inMilliseconds;
        if (age > 1500) continue;
        final fade = (1 - age / 1500).clamp(0.25, 1.0).toDouble();
        final r = Rect.fromLTRB(
          d.viewRect.left * w,
          d.viewRect.top * h,
          d.viewRect.right * w,
          d.viewRect.bottom * h,
        );
        final inside =
            !closed || ZoneGeometry.rectInside(points, d.viewRect, isFire: d.isFire);
        final color = inside ? ZoneColors.good : ZoneColors.bad;
        final rr = RRect.fromRectAndRadius(r, const Radius.circular(8));
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 5
            ..color = color.withOpacity(0.25 * fade)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
        );
        canvas.drawRRect(
          rr,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..color = color.withOpacity(fade),
        );
        final ref = d.isFire ? r.center : Offset(r.center.dx, r.bottom);
        canvas.drawCircle(ref, 4, Paint()..color = color.withOpacity(fade));
        _label(
          canvas,
          size,
          r,
          '${d.label.toUpperCase()} ${(d.confidence * 100).round()}% · '
          '${inside ? 'INSIDE' : 'OUTSIDE'}',
          color,
          fade,
        );
      }
    }

    // Focus frame so a TV user can see the canvas is active.
    if (editing && focused) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(full.deflate(1.5), const Radius.circular(14)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = ZoneColors.accent.withOpacity(0.9),
      );
    }
  }

  void _dashed(Canvas canvas, Path path, Paint paint, double dash, double gap, double offset) {
    for (final metric in path.computeMetrics()) {
      double distance = -(offset % (dash + gap));
      while (distance < metric.length) {
        final start = math.max(0.0, distance);
        final end = math.min(metric.length, distance + dash);
        if (end > start) {
          canvas.drawPath(metric.extractPath(start, end), paint);
        }
        distance += dash + gap;
      }
    }
  }

  void _label(Canvas canvas, Size size, Rect box, String text, Color color, double fade) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: Colors.black.withOpacity(fade),
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    const padH = 6.0;
    const padV = 3.0;
    final chipW = tp.width + padH * 2;
    final chipH = tp.height + padV * 2;
    double x = box.left;
    double y = box.top - chipH - 2;
    if (y < 0) y = box.top + 2;
    x = x.clamp(0.0, math.max(0.0, size.width - chipW)).toDouble();
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(x, y, chipW, chipH), const Radius.circular(6)),
      Paint()..color = color.withOpacity(0.92 * fade),
    );
    tp.paint(canvas, Offset(x + padH, y + padV));
  }

  @override
  bool shouldRepaint(covariant ZonePainter oldDelegate) => true;
}

// ── Read-only overlay (normal monitoring) ────────────────────────────────

/// Shows the saved zone on the live view while it is active.
class ZoneOverlay extends StatelessWidget {
  const ZoneOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ZoneService.instance,
      builder: (context, _) {
        final zs = ZoneService.instance;
        final zone = zs.activeZone;
        if (!zs.isActive || zone == null) return const SizedBox.shrink();
        return IgnorePointer(
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.infinite,
              painter: ZonePainter(points: zone.points),
            ),
          ),
        );
      },
    );
  }
}

// ── Drawing canvas (touch + D-pad) ───────────────────────────────────────

class ZoneEditorCanvas extends StatefulWidget {
  const ZoneEditorCanvas({super.key, required this.controller});

  final ZoneEditorController controller;

  @override
  State<ZoneEditorCanvas> createState() => _ZoneEditorCanvasState();
}

class _ZoneEditorCanvasState extends State<ZoneEditorCanvas>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 2),
  )..repeat();
  final FocusNode _focus = FocusNode(debugLabel: 'zone-canvas');

  Size _size = Size.zero;
  int _repeat = 0;
  bool _dragging = false;
  Offset _grabDelta = Offset.zero;

  double get _hit => zoneIsLargeScreen(context) ? 34.0 : 26.0;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  void _onFocusChange() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    _anim.dispose();
    super.dispose();
  }

  Offset _norm(Offset local) => Offset(
        (local.dx / _size.width).clamp(0.0, 1.0).toDouble(),
        (local.dy / _size.height).clamp(0.0, 1.0).toDouble(),
      );

  void _onTapUp(Offset local) {
    final c = widget.controller;
    c.setKeyboardMode(false);
    if (_size.isEmpty) return;
    final n = _norm(local);
    final hit = c.hitTest(n, _size, _hit);
    if (hit != null) {
      c.selectIndex(c.selected == hit ? null : hit);
    } else {
      c.addPointAt(n);
    }
    _focus.requestFocus();
  }

  void _onPanStart(Offset local) {
    final c = widget.controller;
    c.setKeyboardMode(false);
    if (_size.isEmpty) return;
    final n = _norm(local);
    final hit = c.hitTest(n, _size, _hit);
    if (hit != null) {
      _dragging = true;
      _grabDelta = c.points[hit] - n; // keep the corner where the finger grabbed it
      c.beginDrag(hit);
    }
  }

  void _onPanUpdate(Offset local) {
    if (!_dragging || _size.isEmpty) return;
    widget.controller.dragTo(_norm(local) + _grabDelta);
  }

  bool _isSelectKey(LogicalKeyboardKey k) =>
      k == LogicalKeyboardKey.select ||
      k == LogicalKeyboardKey.enter ||
      k == LogicalKeyboardKey.numpadEnter ||
      k == LogicalKeyboardKey.gameButtonA;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final c = widget.controller;
    final key = event.logicalKey;
    final isArrow = key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowRight;

    if (event is KeyUpEvent) {
      if (isArrow) _repeat = 0;
      return (isArrow || _isSelectKey(key)) ? KeyEventResult.handled : KeyEventResult.ignored;
    }

    if (isArrow) {
      c.setKeyboardMode(true);
      if (event is KeyDownEvent) {
        _repeat = 0;
      } else {
        _repeat++;
      }

      // Pushing against the bottom/top edge hands focus to the controls.
      if (event is KeyDownEvent) {
        if (key == LogicalKeyboardKey.arrowDown && c.cursor.dy >= 0.999) {
          if (node.focusInDirection(TraversalDirection.down)) return KeyEventResult.handled;
        }
        if (key == LogicalKeyboardKey.arrowUp && c.cursor.dy <= 0.001) {
          if (node.focusInDirection(TraversalDirection.up)) return KeyEventResult.handled;
        }
      }

      // Hold a key to accelerate.
      final step = 0.012 * (1 + math.min(_repeat, 24) / 4);
      double dx = 0;
      double dy = 0;
      if (key == LogicalKeyboardKey.arrowLeft) dx = -step;
      if (key == LogicalKeyboardKey.arrowRight) dx = step;
      if (key == LogicalKeyboardKey.arrowUp) dy = -step;
      if (key == LogicalKeyboardKey.arrowDown) dy = step;
      c.moveCursor(dx, dy);
      return KeyEventResult.handled;
    }

    if (_isSelectKey(key)) {
      if (event is KeyDownEvent) {
        c.setKeyboardMode(true);
        c.activateAtCursor(_size, _hit);
      }
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.backspace || key == LogicalKeyboardKey.delete) {
      if (event is KeyDownEvent) c.deleteSelected();
      return KeyEventResult.handled;
    }

    if (key == LogicalKeyboardKey.escape) {
      if (event is KeyDownEvent) c.cancelGrab();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    return LayoutBuilder(
      builder: (context, constraints) {
        _size = constraints.biggest;
        return Focus(
          focusNode: _focus,
          autofocus: true,
          onKeyEvent: _onKey,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            dragStartBehavior: DragStartBehavior.down,
            onTapUp: (d) => _onTapUp(d.localPosition),
            onPanStart: (d) => _onPanStart(d.localPosition),
            onPanUpdate: (d) => _onPanUpdate(d.localPosition),
            onPanEnd: (_) => _dragging = false,
            onPanCancel: () => _dragging = false,
            child: Stack(
              fit: StackFit.expand,
              children: [
                RepaintBoundary(
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      c,
                      _anim,
                      ZoneService.instance.liveDetections,
                    ]),
                    builder: (context, _) {
                      final showCursor = _focus.hasFocus &&
                          (c.keyboardMode ||
                              FocusManager.instance.highlightMode ==
                                  FocusHighlightMode.traditional);
                      return CustomPaint(
                        painter: ZonePainter(
                          points: c.points,
                          phase: _anim.value,
                          selected: c.selected,
                          cursor: showCursor ? c.cursor : null,
                          cursorOnHandle:
                              showCursor && c.hitTest(c.cursor, _size, _hit) != null,
                          grabbing: c.grabbing,
                          editing: true,
                          focused: _focus.hasFocus,
                          live: ZoneService.instance.liveDetections.value,
                        ),
                      );
                    },
                  ),
                ),
                ListenableBuilder(
                  listenable: c,
                  builder: (context, _) {
                    if (c.points.isNotEmpty) return const SizedBox.shrink();
                    final keys = c.keyboardMode ||
                        FocusManager.instance.highlightMode ==
                            FocusHighlightMode.traditional;
                    return IgnorePointer(
                      child: Center(
                        child: _HintPill(
                          icon: keys ? Icons.gamepad_outlined : Icons.touch_app_outlined,
                          text: keys
                              ? 'Press OK to place the first corner'
                              : 'Tap the video to place the first corner',
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _HintPill extends StatelessWidget {
  const _HintPill({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final large = zoneIsLargeScreen(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: large ? 22 : 16, vertical: large ? 14 : 10),
      decoration: BoxDecoration(
        color: Colors.black.withOpacity(0.62),
        borderRadius: BorderRadius.circular(40),
        border: Border.all(color: ZoneColors.accent.withOpacity(0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: ZoneColors.accent, size: large ? 26 : 20),
          SizedBox(width: large ? 12 : 8),
          Flexible(
            child: Text(
              text,
              style: TextStyle(
                color: Colors.white,
                fontSize: large ? 17 : 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Status bar shown under the camera view ───────────────────────────────

class ZoneBar extends StatelessWidget {
  const ZoneBar({super.key, required this.onDraw, required this.onEdit});

  final VoidCallback onDraw;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final large = zoneIsLargeScreen(context);
    return ListenableBuilder(
      listenable: ZoneService.instance,
      builder: (context, _) {
        final zs = ZoneService.instance;
        final has = zs.hasZone;
        final on = zs.isEnabled;

        final Color accent = !has
            ? Colors.white54
            : (on ? ZoneColors.good : ZoneColors.warn);
        final String title = !has
            ? 'Alerts for the whole view'
            : (on ? 'Detection zone is ON' : 'Detection zone is OFF');
        final String subtitle = !has
            ? 'Draw a zone and the alarm will only sound for a person or fire inside it.'
            : (on
                ? 'The alarm only sounds for a person or fire inside the highlighted area.'
                : 'Alerts fire for anything the camera sees.');

        final List<Widget> buttons = !has
            ? [
                ZoneButton(
                  label: 'Draw zone',
                  icon: Icons.gesture,
                  style: ZoneButtonStyle.primary,
                  onPressed: onDraw,
                ),
              ]
            : (on
                ? [
                    ZoneButton(
                      label: 'Edit zone',
                      icon: Icons.edit_outlined,
                      onPressed: onEdit,
                    ),
                    ZoneButton(
                      label: 'Turn off',
                      icon: Icons.visibility_off_outlined,
                      style: ZoneButtonStyle.ghost,
                      onPressed: () => zs.setEnabled(false),
                    ),
                  ]
                : [
                    ZoneButton(
                      label: 'Turn on',
                      icon: Icons.visibility_outlined,
                      style: ZoneButtonStyle.primary,
                      onPressed: () => zs.setEnabled(true),
                    ),
                    ZoneButton(
                      label: 'Edit zone',
                      icon: Icons.edit_outlined,
                      onPressed: onEdit,
                    ),
                  ]);

        final header = Row(
          children: [
            Container(
              width: large ? 52 : 44,
              height: large ? 52 : 44,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withOpacity(0.15),
                border: Border.all(color: accent.withOpacity(0.45)),
              ),
              child: Icon(Icons.crop_free, color: accent, size: large ? 26 : 22),
            ),
            SizedBox(width: large ? 16 : 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: large ? 18 : 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.55),
                      fontSize: large ? 14 : 12,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        );

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          padding: EdgeInsets.all(large ? 18 : 14),
          decoration: BoxDecoration(
            color: Colors.black.withOpacity(0.38),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth >= 640;
              if (wide) {
                return Row(
                  children: [
                    Expanded(child: header),
                    const SizedBox(width: 16),
                    Wrap(spacing: 10, runSpacing: 10, children: buttons),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  header,
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 10, children: buttons),
                ],
              );
            },
          ),
        );
      },
    );
  }
}

// ── Toolbar shown while drawing ──────────────────────────────────────────

class ZoneEditorToolbar extends StatelessWidget {
  const ZoneEditorToolbar({
    super.key,
    required this.controller,
    required this.onSave,
    required this.onCancel,
  });

  final ZoneEditorController controller;
  final VoidCallback onSave;
  final VoidCallback onCancel;

  static const List<int?> _rotationCycle = [null, 0, 1, 2, 3];

  String _hint(ZoneEditorController c) {
    final keys = c.keyboardMode ||
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final n = c.points.length;
    if (c.grabbing) return 'Move the corner with the arrows, then press OK to drop it.';
    if (n == 0) {
      return keys
          ? 'Use the arrow keys to move the cursor and press OK to place a corner.'
          : 'Tap on the video to place the corners of your zone.';
    }
    if (n < 3) return 'Add at least 3 corners ($n of 3).';
    return keys
        ? 'OK adds a corner or picks one up · Delete removes the selected corner · '
            'press Down at the bottom edge to reach these buttons.'
        : 'Drag a corner to adjust it · tap near an edge to add a corner · '
            'tap a corner, then Delete point, to remove it.';
  }

  @override
  Widget build(BuildContext context) {
    final large = zoneIsLargeScreen(context);
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ZoneService.instance]),
      builder: (context, _) {
        final c = controller;
        final zs = ZoneService.instance;
        final n = c.points.length;
        final ok = c.canSave;
        final override = zs.rotationOverride;
        final mappingLabel =
            'Mapping: ${override == null ? 'Auto' : '${override * 90}°'}';

        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.gesture, color: ZoneColors.accent, size: large ? 28 : 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Draw your detection zone',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: large ? 20 : 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                _CountChip(count: n, ok: ok),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _hint(c),
              style: TextStyle(
                color: Colors.white.withOpacity(0.65),
                fontSize: large ? 15 : 12.5,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                ZoneButton(
                  label: 'Rectangle',
                  icon: Icons.crop_square,
                  onPressed: c.rectangle,
                ),
                ZoneButton(
                  label: 'Undo',
                  icon: Icons.undo,
                  onPressed: c.canUndo ? c.undo : null,
                ),
                ZoneButton(
                  label: 'Delete point',
                  icon: Icons.remove_circle_outline,
                  onPressed: c.hasSelection ? c.deleteSelected : null,
                ),
                ZoneButton(
                  label: 'Clear',
                  icon: Icons.delete_sweep_outlined,
                  style: ZoneButtonStyle.danger,
                  onPressed: n > 0 ? c.clear : null,
                ),
                ZoneButton(
                  label: mappingLabel,
                  icon: Icons.screen_rotation,
                  style: ZoneButtonStyle.ghost,
                  onPressed: () {
                    final i = _rotationCycle.indexOf(override);
                    zs.setRotationOverride(_rotationCycle[(i + 1) % _rotationCycle.length]);
                  },
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 18,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _LegendDot(color: ZoneColors.good, text: 'Inside zone → alarm'),
                _LegendDot(color: ZoneColors.bad, text: 'Outside → ignored'),
                Text(
                  'Walk through the view to test. Boxes in the wrong place? Change Mapping.',
                  style: TextStyle(
                    color: Colors.white.withOpacity(0.4),
                    fontSize: large ? 13 : 11,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ZoneButton(
                    label: 'Cancel',
                    icon: Icons.close,
                    style: ZoneButtonStyle.ghost,
                    expand: true,
                    onPressed: onCancel,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 2,
                  child: ZoneButton(
                    label: ok ? 'Save zone' : 'Add $n/3 corners',
                    icon: Icons.check,
                    style: ZoneButtonStyle.primary,
                    expand: true,
                    onPressed: ok ? onSave : null,
                  ),
                ),
              ],
            ),
          ],
        );

        return Container(
          margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          padding: EdgeInsets.all(large ? 20 : 14),
          decoration: BoxDecoration(
            color: ZoneColors.surface.withOpacity(0.9),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: ZoneColors.accent.withOpacity(0.28)),
            boxShadow: [
              BoxShadow(
                color: ZoneColors.accent.withOpacity(0.12),
                blurRadius: 24,
                spreadRadius: 1,
              ),
            ],
          ),
          // Never let the toolbar crowd the video out on short screens.
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(context).size.height * 0.46,
            ),
            child: SingleChildScrollView(child: content),
          ),
        );
      },
    );
  }
}

class _CountChip extends StatelessWidget {
  const _CountChip({required this.count, required this.ok});

  final int count;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final color = ok ? ZoneColors.good : ZoneColors.warn;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withOpacity(0.15),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withOpacity(0.5)),
      ),
      child: Text(
        '$count ${count == 1 ? 'corner' : 'corners'}',
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            shape: BoxShape.circle,
            boxShadow: [BoxShadow(color: color.withOpacity(0.6), blurRadius: 6)],
          ),
        ),
        const SizedBox(width: 6),
        Text(
          text,
          style: TextStyle(
            color: Colors.white.withOpacity(0.75),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

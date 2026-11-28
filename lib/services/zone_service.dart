import 'dart:convert';
import 'dart:ui' show Offset, Rect;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show DeviceOrientation;
import 'package:shared_preferences/shared_preferences.dart';

// ─────────────────────────────────────────────────────────────────────────
// DETECTION ZONE
// The user draws a polygon on the live camera view. Person/fire alerts are
// only raised when the detection is inside it.
//
// COORDINATE SPACES (the part that is easy to get wrong):
//  * The zone is stored in VIEW space: (0,0) top-left of the camera box on
//    screen, (1,1) bottom-right — exactly what the user sees and draws on.
//  * The models report boxes in FRAME space: normalized to the raw camera
//    frame, which on a phone is usually rotated relative to what's on screen
//    (a portrait phone's sensor is landscape). [FrameOrientation] converts
//    frame space -> view space before any hit-test.
//  * Assumption: the camera feed fills the view box (stretched to it), which
//    is how CameraView lays it out today. If you ever letterbox the feed
//    inside the box, the mapping must account for the bars.
// ─────────────────────────────────────────────────────────────────────────

/// How a raw camera frame maps onto what's displayed on screen.
@immutable
class FrameOrientation {
  /// Clockwise quarter turns that turn a raw frame upright.
  final int quarterTurnsCw;

  /// True when the on-screen view is mirrored left-right (front camera).
  final bool mirrorX;

  const FrameOrientation(this.quarterTurnsCw, this.mirrorX);

  static const FrameOrientation upright = FrameOrientation(0, false);

  /// Standard camera formula: the frame is delivered in the sensor's native
  /// orientation, so it has to be rotated by the sensor orientation minus
  /// the current device rotation (plus, for the mirrored front camera).
  factory FrameOrientation.fromController(CameraController c) {
    final sensor = c.description.sensorOrientation;
    final device = c.value.lockedCaptureOrientation ?? c.value.deviceOrientation;
    final deviceDegrees = switch (device) {
      DeviceOrientation.portraitUp => 0,
      DeviceOrientation.landscapeLeft => 90,
      DeviceOrientation.portraitDown => 180,
      DeviceOrientation.landscapeRight => 270,
    };
    final front = c.description.lensDirection == CameraLensDirection.front;
    final degrees =
        front ? (sensor + deviceDegrees) % 360 : (sensor - deviceDegrees + 360) % 360;
    return FrameOrientation((degrees ~/ 90) % 4, front);
  }

  FrameOrientation withQuarterTurns(int turns) => FrameOrientation(turns % 4, mirrorX);

  /// Maps a normalized point in frame space to normalized view space.
  Offset toView(Offset p) {
    final Offset r = switch (quarterTurnsCw % 4) {
      1 => Offset(1 - p.dy, p.dx), // 90° clockwise
      2 => Offset(1 - p.dx, 1 - p.dy), // 180°
      3 => Offset(p.dy, 1 - p.dx), // 270° clockwise
      _ => p,
    };
    return mirrorX ? Offset(1 - r.dx, r.dy) : r;
  }
}

/// A user-drawn zone (normalized view space) for one camera source.
@immutable
class DetectionZone {
  final List<Offset> points;
  final bool enabled;

  const DetectionZone({required this.points, this.enabled = true});

  bool get isValid => points.length >= 3;

  DetectionZone copyWith({List<Offset>? points, bool? enabled}) =>
      DetectionZone(points: points ?? this.points, enabled: enabled ?? this.enabled);

  Map<String, dynamic> toJson() => {
        'points': points.map((p) => [p.dx, p.dy]).toList(),
        'enabled': enabled,
      };

  factory DetectionZone.fromJson(Map<String, dynamic> json) {
    final raw = (json['points'] as List?) ?? const [];
    final pts = <Offset>[];
    for (final e in raw) {
      if (e is List && e.length >= 2) {
        final x = (e[0] as num).toDouble().clamp(0.0, 1.0).toDouble();
        final y = (e[1] as num).toDouble().clamp(0.0, 1.0).toDouble();
        pts.add(Offset(x, y));
      }
    }
    return DetectionZone(points: pts, enabled: json['enabled'] as bool? ?? true);
  }
}

/// One recent model detection, already mapped into view space. Used by the
/// zone editor's live test overlay.
class LiveDetection {
  final String label;
  final double confidence;
  final Rect viewRect; // normalized view space
  final bool isFire;
  final DateTime at;

  const LiveDetection({
    required this.label,
    required this.confidence,
    required this.viewRect,
    required this.isFire,
    required this.at,
  });
}

/// Pure geometry helpers (no Flutter state) — kept static so they're easy to
/// reason about and test.
class ZoneGeometry {
  ZoneGeometry._();

  /// Even-odd ray casting: is [p] inside the polygon [poly]?
  static bool contains(List<Offset> poly, Offset p) {
    if (poly.length < 3) return false;
    bool inside = false;
    for (int i = 0, j = poly.length - 1; i < poly.length; j = i++) {
      final a = poly[i];
      final b = poly[j];
      final crosses = (a.dy > p.dy) != (b.dy > p.dy);
      if (crosses) {
        final xAtY = (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx;
        if (p.dx < xAtY) inside = !inside;
      }
    }
    return inside;
  }

  /// Fraction (0..1) of [r] covered by the polygon, estimated on an n×n grid.
  static double overlapFraction(List<Offset> poly, Rect r, {int n = 8}) {
    if (poly.length < 3) return 0;
    int hits = 0;
    for (int iy = 0; iy < n; iy++) {
      for (int ix = 0; ix < n; ix++) {
        final p = Offset(
          r.left + r.width * (ix + 0.5) / n,
          r.top + r.height * (iy + 0.5) / n,
        );
        if (contains(poly, p)) hits++;
      }
    }
    return hits / (n * n);
  }

  /// Rule for "is this detection in the zone":
  ///  * a person counts if their FEET (bottom-centre of the box) are inside,
  ///    since that's where they actually stand;
  ///  * a fire counts if the CENTRE of the flames is inside;
  ///  * either also counts if at least [minOverlap] of the box overlaps the
  ///    zone, so something straddling the edge isn't missed.
  static bool rectInside(
    List<Offset> poly,
    Rect r, {
    required bool isFire,
    double minOverlap = 0.25,
  }) {
    if (poly.length < 3) return true;
    final ref = isFire ? r.center : Offset(r.center.dx, r.bottom);
    if (contains(poly, ref)) return true;
    return overlapFraction(poly, r) >= minOverlap;
  }

  static double distanceToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final lenSq = ab.dx * ab.dx + ab.dy * ab.dy;
    if (lenSq == 0) return (p - a).distance;
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / lenSq).clamp(0.0, 1.0);
    final proj = Offset(a.dx + ab.dx * t, a.dy + ab.dy * t);
    return (p - proj).distance;
  }

  /// Index i of the edge (i -> i+1) closest to [p]; a new point belongs at i+1.
  static int nearestEdgeIndex(List<Offset> poly, Offset p) {
    int best = 0;
    double bestDist = double.infinity;
    for (int i = 0; i < poly.length; i++) {
      final a = poly[i];
      final b = poly[(i + 1) % poly.length];
      final d = distanceToSegment(p, a, b);
      if (d < bestDist) {
        bestDist = d;
        best = i;
      }
    }
    return best;
  }
}

/// App-wide zone state. A singleton ChangeNotifier so it can be used from the
/// UI and from HomeModeService without touching the Provider tree.
class ZoneService extends ChangeNotifier {
  ZoneService._() {
    _load();
  }
  static final ZoneService instance = ZoneService._();

  static const String _prefsKey = 'detection_zones_v1';

  final Map<String, DetectionZone> _zones = {};
  final Map<String, int> _rotation = {}; // per-source manual quarter-turn override
  String _activeKey = 'camera';
  CameraController? _controller;

  /// Recent detections in view space, for the editor's live test overlay.
  final ValueNotifier<List<LiveDetection>> liveDetections =
      ValueNotifier<List<LiveDetection>>(const []);

  // ── Source selection ───────────────────────────────────────────────────

  String get activeKey => _activeKey;

  /// Zones are remembered per camera source so each one keeps its own.
  void setActiveSource(String key) {
    if (key == _activeKey) return;
    _activeKey = key;
    liveDetections.value = const [];
    notifyListeners();
  }

  /// Stable key for an RTSP source. The URL itself is hashed so credentials
  /// embedded in it never end up as a storage key.
  static String keyForUrl(String url) {
    int hash = 0x811c9dc5; // FNV-1a
    for (final unit in url.codeUnits) {
      hash ^= unit;
      hash = (hash * 0x01000193) & 0xffffffff;
    }
    return 'rtsp:${hash.toRadixString(16)}';
  }

  /// Give the service the live camera so it can work out frame rotation.
  /// Pass null for sources whose frames are already upright (RTSP, video).
  void bindCamera(CameraController? controller) {
    _controller = controller;
  }

  // ── Zone for the active source ─────────────────────────────────────────

  DetectionZone? get activeZone => _zones[_activeKey];
  bool get hasZone => activeZone?.isValid ?? false;
  bool get isEnabled => activeZone?.enabled ?? false;

  /// True when a valid, enabled zone exists — i.e. alerts must be filtered.
  bool get isActive => hasZone && isEnabled;

  Future<void> saveZone(List<Offset> points) async {
    _zones[_activeKey] = DetectionZone(points: List<Offset>.of(points), enabled: true);
    notifyListeners();
    await _save();
  }

  Future<void> setEnabled(bool enabled) async {
    final z = _zones[_activeKey];
    if (z == null) return;
    _zones[_activeKey] = z.copyWith(enabled: enabled);
    notifyListeners();
    await _save();
  }

  Future<void> clearZone() async {
    _zones.remove(_activeKey);
    notifyListeners();
    await _save();
  }

  // ── Frame -> view mapping ──────────────────────────────────────────────

  /// Manual rotation override (0..3 quarter turns), or null for automatic.
  int? get rotationOverride => _rotation[_activeKey];

  Future<void> setRotationOverride(int? quarterTurns) async {
    if (quarterTurns == null) {
      _rotation.remove(_activeKey);
    } else {
      _rotation[_activeKey] = quarterTurns % 4;
    }
    liveDetections.value = const [];
    notifyListeners();
    await _save();
  }

  FrameOrientation? _lastAutoCamera;

  FrameOrientation get frameOrientation {
    FrameOrientation auto = FrameOrientation.upright;
    if (_activeKey == 'camera') {
      final c = _controller;
      if (c != null && c.value.isInitialized) {
        try {
          auto = FrameOrientation.fromController(c);
          _lastAutoCamera = auto;
        } catch (_) {
          auto = _lastAutoCamera ?? FrameOrientation.upright;
        }
      } else {
        // Controller momentarily unavailable (e.g. the camera tab isn't on
        // screen): keep the last rotation we knew rather than assuming upright.
        auto = _lastAutoCamera ?? FrameOrientation.upright;
      }
    }
    final override = _rotation[_activeKey];
    return override == null ? auto : auto.withQuarterTurns(override);
  }

  /// Converts a model box [x1,y1,x2,y2] (frame space) to a view-space rect.
  Rect frameBboxToView(List<double> bbox) {
    final o = frameOrientation;
    return Rect.fromPoints(
      o.toView(Offset(bbox[0], bbox[1])),
      o.toView(Offset(bbox[2], bbox[3])),
    );
  }

  /// The gate used by HomeModeService: returns true if there is no active
  /// zone (no filtering) or if the detection falls inside it.
  bool isInside(List<double> bboxFrame, {required bool isFire}) {
    final z = activeZone;
    if (z == null || !z.enabled || !z.isValid) return true;
    return ZoneGeometry.rectInside(z.points, frameBboxToView(bboxFrame), isFire: isFire);
  }

  // ── Live detections (for the editor's test overlay) ────────────────────

  void reportDetections({
    required List<Map<String, dynamic>> persons,
    required List<Map<String, dynamic>> fires,
  }) {
    final now = DateTime.now();
    final out = <LiveDetection>[];
    LiveDetection? build(Map<String, dynamic> d, String label, bool isFire) {
      final raw = d['bbox'];
      if (raw is! List || raw.length < 4) return null;
      final bbox = raw.map((e) => (e as num).toDouble()).toList();
      return LiveDetection(
        label: label,
        confidence: (d['confidence'] as num?)?.toDouble() ?? 0,
        viewRect: frameBboxToView(bbox),
        isFire: isFire,
        at: now,
      );
    }

    for (final d in persons) {
      final ld = build(d, 'person', false);
      if (ld != null) out.add(ld);
    }
    for (final d in fires) {
      final ld = build(d, 'fire', true);
      if (ld != null) out.add(ld);
    }
    liveDetections.value = out;
  }

  // ── Persistence ────────────────────────────────────────────────────────

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefsKey);
      if (raw != null) {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          final zones = decoded['zones'];
          if (zones is Map) {
            zones.forEach((k, v) {
              try {
                _zones[k.toString()] =
                    DetectionZone.fromJson(Map<String, dynamic>.from(v as Map));
              } catch (_) {
                // One unreadable zone shouldn't discard the others.
              }
            });
          }
          final rot = decoded['rotation'];
          if (rot is Map) {
            rot.forEach((k, v) {
              if (v is num) _rotation[k.toString()] = v.toInt() % 4;
            });
          }
        }
      }
    } catch (e) {
      debugPrint('⚠️ ZoneService: could not load saved zones: $e');
    }
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _prefsKey,
        jsonEncode({
          'zones': _zones.map((k, v) => MapEntry(k, v.toJson())),
          'rotation': _rotation,
        }),
      );
    } catch (e) {
      debugPrint('❌ ZoneService: could not save zones: $e');
    }
  }
}

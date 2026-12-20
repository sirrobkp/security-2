import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../services/onvif_discovery_service.dart';

/// What the sheet hands back when the user finishes picking a camera.
class OnvifPickResult {
  /// Playable rtsp:// URL (credentials embedded).
  final String rtspUrl;

  /// Friendly name from the camera (e.g. "Hikvision DS-2CD2143"), or null when
  /// the user typed a URL by hand.
  final String? suggestedName;

  /// Camera IP/host — lets the settings screen mark cameras as "Added".
  final String host;

  const OnvifPickResult({
    required this.rtspUrl,
    required this.host,
    this.suggestedName,
  });
}

/// Opens the discovery bottom sheet. Returns null if the user dismisses it.
Future<OnvifPickResult?> showOnvifDiscoverySheet(
  BuildContext context, {
  Set<String> alreadyUsedHosts = const {},
}) {
  return showModalBottomSheet<OnvifPickResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    barrierColor: Colors.black.withOpacity(0.6),
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.9,
      child: OnvifDiscoverySheet(alreadyUsedHosts: alreadyUsedHosts),
    ),
  );
}

enum _Phase { scanning, results, credentials, connecting, manual }

class OnvifDiscoverySheet extends StatefulWidget {
  final Set<String> alreadyUsedHosts;
  const OnvifDiscoverySheet({super.key, this.alreadyUsedHosts = const {}});

  @override
  State<OnvifDiscoverySheet> createState() => _OnvifDiscoverySheetState();
}

class _OnvifDiscoverySheetState extends State<OnvifDiscoverySheet>
    with SingleTickerProviderStateMixin {
  static const _blue = Color(0xFF3b82f6);
  static const _blueLight = Color(0xFF60a5fa);
  static const _green = Color(0xFF22c55e);
  static const _red = Color(0xFFef4444);

  final _service = OnvifDiscoveryService();
  late final AnimationController _radar;

  _Phase _phase = _Phase.scanning;
  List<DiscoveredCamera> _cameras = [];
  DiscoveredCamera? _selected;
  String? _error;
  bool _disposed = false;

  final _userCtrl = TextEditingController(text: 'admin');
  final _passCtrl = TextEditingController();
  final _manualCtrl = TextEditingController();
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    _radar = AnimationController(vsync: this, duration: const Duration(milliseconds: 2400))
      ..repeat();
    _scan();
  }

  @override
  void dispose() {
    _disposed = true;
    _radar.dispose();
    _userCtrl.dispose();
    _passCtrl.dispose();
    _manualCtrl.dispose();
    super.dispose();
  }

  Future<void> _scan() async {
    setState(() {
      _phase = _Phase.scanning;
      _cameras = [];
      _error = null;
    });

    List<DiscoveredCamera> found = [];
    try {
      found = await _service.scanForCameras(timeout: const Duration(seconds: 6));
    } catch (_) {
      // Socket/multicast failure — fall through to the empty state.
    }
    if (_disposed) return;

    found.sort((a, b) => a.ipAddress.compareTo(b.ipAddress));
    setState(() {
      _cameras = found;
      _phase = _Phase.results;
    });

    // Fill in manufacturer/model in the background; cards update as they land.
    for (final cam in found) {
      _service.fetchDeviceInfo(cam).then((_) {
        if (!_disposed && mounted) setState(() {});
      });
    }
  }

  Future<void> _connect() async {
    final cam = _selected;
    if (cam == null) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _phase = _Phase.connecting;
      _error = null;
    });

    final url = await _service.resolveStreamUri(
      camera: cam,
      username: _userCtrl.text.trim(),
      password: _passCtrl.text,
    );
    if (_disposed || !mounted) return;

    if (url == null) {
      setState(() {
        _phase = _Phase.credentials;
        _error = "Couldn't sign in to this camera. Check the username and "
            'password (the ones you set in the camera\'s own app) and try again.';
      });
      return;
    }

    Navigator.of(context).pop(OnvifPickResult(
      rtspUrl: url,
      host: cam.ipAddress,
      suggestedName: cam.displayName,
    ));
  }

  void _useManual() {
    final text = _manualCtrl.text.trim();
    if (!text.toLowerCase().startsWith('rtsp://')) {
      setState(() => _error = 'The link must start with rtsp://');
      return;
    }
    String host = '';
    try {
      host = Uri.parse(text).host;
    } catch (_) {}
    Navigator.of(context).pop(OnvifPickResult(rtspUrl: text, host: host));
  }

  // ─────────────────────────── UI ───────────────────────────

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF0f172a), Color(0xFF0b1120)],
        ),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        border: Border.all(color: Colors.white.withOpacity(0.08)),
      ),
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.2),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            _buildHeader(),
            Expanded(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                switchInCurve: Curves.easeOutCubic,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: Tween<Offset>(begin: const Offset(0, 0.03), end: Offset.zero)
                        .animate(anim),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey(_phase),
                  child: _buildBody(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    String title;
    String subtitle;
    bool showBack = false;
    switch (_phase) {
      case _Phase.scanning:
        title = 'Searching your network';
        subtitle = 'Looking for IP cameras on this WiFi…';
        break;
      case _Phase.results:
        title = _cameras.isEmpty ? 'No cameras found' : 'Cameras found';
        subtitle = _cameras.isEmpty
            ? "Let's figure out why"
            : '${_cameras.length} camera${_cameras.length == 1 ? '' : 's'} on your network — tap one to add it';
        break;
      case _Phase.credentials:
      case _Phase.connecting:
        title = 'Sign in to camera';
        subtitle = _selected?.displayName ?? '';
        showBack = _phase == _Phase.credentials;
        break;
      case _Phase.manual:
        title = 'Enter link manually';
        subtitle = 'For cameras that can\'t be discovered automatically';
        showBack = true;
        break;
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 6),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            child: showBack
                ? IconButton(
                    icon: const Icon(LucideIcons.chevronLeft, color: Colors.white70),
                    onPressed: () => setState(() {
                      _error = null;
                      _phase = _Phase.results;
                    }),
                  )
                : null,
          ),
          Expanded(
            child: Column(
              children: [
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(subtitle,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13)),
              ],
            ),
          ),
          SizedBox(
            width: 44,
            child: IconButton(
              icon: Icon(LucideIcons.x, color: Colors.white.withOpacity(0.6), size: 20),
              onPressed: () => Navigator.of(context).pop(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody() {
    switch (_phase) {
      case _Phase.scanning:
        return _buildScanning();
      case _Phase.results:
        return _cameras.isEmpty ? _buildEmpty() : _buildResults();
      case _Phase.credentials:
        return _buildCredentials();
      case _Phase.connecting:
        return _buildConnecting();
      case _Phase.manual:
        return _buildManual();
    }
  }

  // ── Scanning: animated radar ──
  Widget _buildScanning() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: 260,
            height: 260,
            child: AnimatedBuilder(
              animation: _radar,
              builder: (_, __) => CustomPaint(
                painter: _RadarPainter(_radar.value),
                child: Center(
                  child: Container(
                    width: 72,
                    height: 72,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                          colors: [_blue, Color(0xFF2563eb)],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight),
                      boxShadow: [
                        BoxShadow(color: _blue.withOpacity(0.5), blurRadius: 24, spreadRadius: 2),
                      ],
                    ),
                    child: const Icon(LucideIcons.wifi, color: Colors.white, size: 30),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 28),
          Text('Make sure your phone is on the same WiFi as your cameras',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withOpacity(0.45), fontSize: 12.5)),
        ],
      ),
    );
  }

  // ── Results list ──
  Widget _buildResults() {
    return Column(
      children: [
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
            itemCount: _cameras.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, i) {
              final cam = _cameras[i];
              final added = widget.alreadyUsedHosts.contains(cam.ipAddress);
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: Duration(milliseconds: 350 + i * 90),
                curve: Curves.easeOutCubic,
                builder: (_, t, child) => Opacity(
                  opacity: t,
                  child: Transform.translate(offset: Offset(0, (1 - t) * 18), child: child),
                ),
                child: _cameraCard(cam, added),
              );
            },
          ),
        ),
        _bottomBar(children: [
          Expanded(
            child: _ghostButton(
              icon: LucideIcons.refreshCw,
              label: 'Scan again',
              onTap: _scan,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _ghostButton(
              icon: LucideIcons.link,
              label: 'Enter link',
              onTap: () => setState(() {
                _error = null;
                _phase = _Phase.manual;
              }),
            ),
          ),
        ]),
      ],
    );
  }

  Widget _cameraCard(DiscoveredCamera cam, bool added) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () => setState(() {
          _selected = cam;
          _error = null;
          _phase = _Phase.credentials;
        }),
        child: Ink(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.05),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: added ? _green.withOpacity(0.4) : Colors.white.withOpacity(0.08)),
          ),
          child: Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                      colors: [_blue, Color(0xFF2563eb)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(LucideIcons.cctv, color: Colors.white, size: 26),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(cam.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(color: _green, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 6),
                        Text(cam.ipAddress,
                            style: TextStyle(
                                color: Colors.white.withOpacity(0.55),
                                fontSize: 12.5,
                                fontFeatures: const [FontFeature.tabularFigures()])),
                      ],
                    ),
                  ],
                ),
              ),
              if (added)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: _green.withOpacity(0.15),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: const Text('Added',
                      style: TextStyle(color: _green, fontSize: 11, fontWeight: FontWeight.w600)),
                )
              else
                Icon(LucideIcons.chevronRight, color: Colors.white.withOpacity(0.4), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  // ── Empty state ──
  Widget _buildEmpty() {
    final tips = const [
      (LucideIcons.wifi, 'Phone and cameras must be on the same WiFi (not guest WiFi or mobile data)'),
      (LucideIcons.settings2, 'ONVIF must be enabled in the camera\'s own settings'),
      (LucideIcons.shieldOff, 'Turn off any VPN, then scan again'),
    ];
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
            children: [
              Center(
                child: Container(
                  width: 84,
                  height: 84,
                  decoration: BoxDecoration(
                    color: Colors.white.withOpacity(0.05),
                    shape: BoxShape.circle,
                    border: Border.all(color: Colors.white.withOpacity(0.08)),
                  ),
                  child: Icon(LucideIcons.videoOff, color: Colors.white.withOpacity(0.5), size: 36),
                ),
              ),
              const SizedBox(height: 24),
              for (final t in tips)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.04),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(
                      children: [
                        Icon(t.$1, color: _blueLight, size: 20),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(t.$2,
                              style: TextStyle(
                                  color: Colors.white.withOpacity(0.75), fontSize: 13, height: 1.35)),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        _bottomBar(children: [
          Expanded(
            child: _ghostButton(
              icon: LucideIcons.link,
              label: 'Enter link',
              onTap: () => setState(() {
                _error = null;
                _phase = _Phase.manual;
              }),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: _primaryButton(icon: LucideIcons.refreshCw, label: 'Scan again', onTap: _scan)),
        ]),
      ],
    );
  }

  // ── Credentials ──
  Widget _buildCredentials() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 8),
            children: [
              if (_selected != null) _cameraCard(_selected!, false).ignoringTaps(),
              const SizedBox(height: 22),
              Text('Use the username and password you set up for this camera.',
                  style: TextStyle(color: Colors.white.withOpacity(0.55), fontSize: 13)),
              const SizedBox(height: 16),
              _field(
                controller: _userCtrl,
                label: 'Username',
                icon: LucideIcons.user,
              ),
              const SizedBox(height: 12),
              _field(
                controller: _passCtrl,
                label: 'Password',
                icon: LucideIcons.lock,
                obscure: _obscure,
                suffix: IconButton(
                  icon: Icon(_obscure ? LucideIcons.eye : LucideIcons.eyeOff,
                      color: Colors.white.withOpacity(0.5), size: 18),
                  onPressed: () => setState(() => _obscure = !_obscure),
                ),
                onSubmit: (_) => _connect(),
              ),
              if (_error != null) _errorBox(_error!),
            ],
          ),
        ),
        _bottomBar(children: [
          Expanded(child: _primaryButton(icon: LucideIcons.plugZap, label: 'Connect', onTap: _connect)),
        ]),
      ],
    );
  }

  Widget _buildConnecting() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(
            width: 44,
            height: 44,
            child: CircularProgressIndicator(strokeWidth: 3, color: _blue),
          ),
          const SizedBox(height: 22),
          const Text('Connecting…',
              style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
          const SizedBox(height: 6),
          Text('Fetching the video stream from ${_selected?.ipAddress ?? 'camera'}',
              style: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13)),
        ],
      ),
    );
  }

  // ── Manual fallback ──
  Widget _buildManual() {
    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
            children: [
              _field(
                controller: _manualCtrl,
                label: 'RTSP link',
                hint: 'rtsp://user:password@192.168.1.100:554/stream1',
                icon: LucideIcons.link,
                keyboard: TextInputType.url,
                onSubmit: (_) => _useManual(),
              ),
              if (_error != null) _errorBox(_error!),
            ],
          ),
        ),
        _bottomBar(children: [
          Expanded(child: _primaryButton(icon: LucideIcons.check, label: 'Use this link', onTap: _useManual)),
        ]),
      ],
    );
  }

  // ── Shared bits ──
  Widget _bottomBar({required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: Colors.white.withOpacity(0.06))),
      ),
      child: SafeArea(top: false, child: Row(children: children)),
    );
  }

  Widget _primaryButton({required IconData icon, required String label, required VoidCallback onTap}) {
    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(colors: [_blue, Color(0xFF2563eb)]),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [BoxShadow(color: _blue.withOpacity(0.35), blurRadius: 16, offset: const Offset(0, 6))],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: Colors.white, size: 18),
                const SizedBox(width: 8),
                Text(label,
                    style: const TextStyle(
                        color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14.5)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _ghostButton({required IconData icon, required String label, required VoidCallback onTap}) {
    return Material(
      color: Colors.white.withOpacity(0.06),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 15),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white70, size: 18),
              const SizedBox(width: 8),
              Text(label,
                  style: const TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w600, fontSize: 14)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required String label,
    required IconData icon,
    String? hint,
    bool obscure = false,
    Widget? suffix,
    TextInputType? keyboard,
    ValueChanged<String>? onSubmit,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscure,
      keyboardType: keyboard,
      autocorrect: false,
      enableSuggestions: false,
      onSubmitted: onSubmit,
      style: const TextStyle(color: Colors.white, fontSize: 14.5),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        labelStyle: TextStyle(color: Colors.white.withOpacity(0.5), fontSize: 13),
        hintStyle: TextStyle(color: Colors.white.withOpacity(0.25), fontSize: 12.5),
        prefixIcon: Icon(icon, color: _blueLight, size: 18),
        suffixIcon: suffix,
        filled: true,
        fillColor: Colors.white.withOpacity(0.05),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide(color: Colors.white.withOpacity(0.08)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: const BorderSide(color: _blue, width: 1.5),
        ),
      ),
    );
  }

  Widget _errorBox(String message) {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _red.withOpacity(0.1),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _red.withOpacity(0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(LucideIcons.circleAlert, color: Color(0xFFf87171), size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 12.5, height: 1.35)),
          ),
        ],
      ),
    );
  }
}

extension on Widget {
  Widget ignoringTaps() => IgnorePointer(child: this);
}

/// Concentric pulsing rings plus a rotating sweep.
class _RadarPainter extends CustomPainter {
  final double t; // 0..1, loops
  _RadarPainter(this.t);

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final maxR = size.width / 2;
    const blue = Color(0xFF3b82f6);

    // Static guide rings.
    final guide = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = Colors.white.withOpacity(0.06);
    for (final f in [0.45, 0.7, 1.0]) {
      canvas.drawCircle(c, maxR * f, guide);
    }

    // Three expanding pulse rings, staggered.
    for (int i = 0; i < 3; i++) {
      final p = (t + i / 3) % 1.0;
      final r = 36 + (maxR - 36) * p;
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = blue.withOpacity((1 - p) * 0.55);
      canvas.drawCircle(c, r, ring);
    }

    // Rotating sweep.
    final angle = t * 2 * math.pi;
    final sweep = Paint()
      ..shader = SweepGradient(
        startAngle: 0,
        endAngle: math.pi * 2,
        colors: [blue.withOpacity(0), blue.withOpacity(0.35)],
        stops: const [0.75, 1.0],
        transform: GradientRotation(angle - math.pi / 2),
      ).createShader(Rect.fromCircle(center: c, radius: maxR));
    canvas.drawCircle(c, maxR, sweep);
  }

  @override
  bool shouldRepaint(_RadarPainter old) => old.t != t;
}

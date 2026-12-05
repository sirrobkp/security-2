import 'package:flutter/material.dart';

// ─────────────────────────────────────────────────────────────────────────
// TV / remote-control building blocks shared across screens.
//
// A TV remote moves focus with the D-pad and presses with OK/Select, so every
// interactive thing must (a) be focusable and (b) SHOW that it has focus.
// A plain GestureDetector is neither — it only reacts to touch.
// ─────────────────────────────────────────────────────────────────────────

const Color _kFocusGlow = Color(0xFF00D4FF);

/// TVs, tablets and desktop windows get larger text and controls.
bool isLargeScreen(BuildContext context) {
  final s = MediaQuery.of(context).size;
  return s.width >= 900 || s.shortestSide >= 600;
}

/// Text scale for 10-foot viewing. 1.0 on phones.
double tvTextScale(BuildContext context) =>
    MediaQuery.of(context).size.width >= 900 ? 1.2 : 1.0;

/// Makes text larger on TV/large screens ONLY, and builds on top of the user's
/// own system font size. On phones it returns [child] untouched, so the text
/// keeps following the phone's font-size setting exactly like every other screen.
/// (Replacing the scale with a fixed number would make this screen's text differ
/// from the rest of the app whenever the system font size isn't the default.)
Widget tvTextScaled(BuildContext context, Widget child) {
  final extra = tvTextScale(context);
  if (extra == 1.0) return child;
  final mq = MediaQuery.of(context);
  final base = mq.textScaler.scale(1.0);
  return MediaQuery(
    data: mq.copyWith(textScaler: TextScaler.linear(base * extra)),
    child: child,
  );
}

/// Horizontal padding that keeps a settings-style column readable instead of
/// stretching edge to edge across a 1080p/4K screen.
double tvHorizontalPadding(BuildContext context, {double maxContentWidth = 1000}) {
  final w = MediaQuery.of(context).size.width;
  return w > maxContentWidth + 40 ? (w - maxContentWidth) / 2 : 20.0;
}

/// Makes any widget reachable by D-pad and pressable with OK/Enter/Select,
/// with a clear focus ring — and still tappable by touch.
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
          scale: _focused ? 1.04 : 1.0,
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
                        color: _kFocusGlow.withOpacity(0.55),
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

/// Draws a focus ring around a widget that is ALREADY focusable (a Slider, a
/// TextField, an ElevatedButton…). Use this instead of [TvFocusable] when the
/// child handles its own input — wrapping it in TvFocusable would create two
/// focus stops. The ring only shows for keyboard/remote focus, not for touch.
class TvFocusRing extends StatelessWidget {
  const TvFocusRing({super.key, required this.child, this.borderRadius = 14});

  final Widget child;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      child: Builder(
        builder: (context) {
          final focused = Focus.of(context).hasFocus &&
              FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
          return AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(borderRadius),
              border: Border.all(
                color: focused ? Colors.white : Colors.transparent,
                width: 2.5,
              ),
              boxShadow: focused
                  ? [
                      BoxShadow(
                        color: _kFocusGlow.withOpacity(0.55),
                        blurRadius: 18,
                        spreadRadius: 1,
                      ),
                    ]
                  : const [],
            ),
            child: child,
          );
        },
      ),
    );
  }
}

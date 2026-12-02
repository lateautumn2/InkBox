import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';

/// Observes a pinch without taking single-finger turns or text selections out
/// of the reader's gesture arena.
class BoundSpreadGesture extends StatefulWidget {
  const BoundSpreadGesture({
    super.key,
    required this.enabled,
    required this.onExit,
    required this.child,
  });

  final bool enabled;
  final VoidCallback onExit;
  final Widget child;

  @override
  State<BoundSpreadGesture> createState() => _BoundSpreadGestureState();
}

class _BoundSpreadGestureState extends State<BoundSpreadGesture> {
  static const _preferenceKey = 'inkbox_bound_spread_pinch_hint_seen';
  final _points = <int, Offset>{};
  double? _initialSpan;
  bool _handled = false;
  bool _showHint = false;
  Timer? _hideHint;

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _offerHint();
  }

  Future<void> _offerHint() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || !widget.enabled || prefs.getBool(_preferenceKey) == true) {
      return;
    }
    setState(() => _showHint = true);
    _hideHint?.cancel();
    _hideHint = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) setState(() => _showHint = false);
    });
    await prefs.setBool(_preferenceKey, true);
  }

  @override
  void didUpdateWidget(BoundSpreadGesture oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled == widget.enabled) return;
    _points.clear();
    _initialSpan = null;
    _handled = false;
    _hideHint?.cancel();
    _showHint = false;
    if (widget.enabled) _offerHint();
  }

  @override
  void dispose() {
    _hideHint?.cancel();
    super.dispose();
  }

  double get _span => (_points.values.first - _points.values.last).distance;

  void _down(PointerDownEvent event) {
    if (!widget.enabled || event.kind != PointerDeviceKind.touch) return;
    _points[event.pointer] = event.position;
    if (_points.length == 2 && !_handled) {
      _initialSpan = _span;
    } else if (_points.length > 2) {
      _handled = true;
    }
  }

  void _move(PointerMoveEvent event) {
    if (!_points.containsKey(event.pointer) || _handled) return;
    _points[event.pointer] = event.position;
    final initial = _initialSpan;
    if (_points.length != 2 || initial == null) return;
    final current = _span;
    if (initial - current >= 32 && current <= initial * .74) {
      _handled = true;
      widget.onExit();
    }
  }

  void _end(PointerEvent event) {
    if (_points.remove(event.pointer) == null) return;
    if (_initialSpan != null) _handled = true;
    _initialSpan = null;
    if (_points.isEmpty) _handled = false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _end,
      onPointerCancel: _end,
      child: Stack(
        fit: StackFit.expand,
        children: [
          widget.child,
          if (widget.enabled)
            Positioned(
              left: 16,
              right: 16,
              bottom: MediaQuery.paddingOf(context).bottom + 46,
              child: IgnorePointer(
                child: AnimatedSwitcher(
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 240),
                  child: _showHint
                      ? const _PinchHint()
                      : const SizedBox.shrink(),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PinchHint extends StatelessWidget {
  const _PinchHint();

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final textColor =
        ThemeData.estimateBrightnessForColor(tokens.inkPrimary) ==
            Brightness.dark
        ? Colors.white
        : const Color(0xFF171717);
    return Material(
      color: tokens.inkPrimary,
      elevation: 2,
      borderRadius: BorderRadius.circular(20),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Icon(Icons.pinch_outlined, color: textColor, size: 17),
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                context.l10n.readerBoundPinchHint,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: textColor,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

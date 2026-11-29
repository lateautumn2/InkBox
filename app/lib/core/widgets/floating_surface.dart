import 'dart:ui';

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';
import 'ink_wash.dart';

/// Core FloatingCard container that adapts gracefully between
/// FloatingCard (elevated detached paper cards) and Classic MD3 surfaces.
class FloatingCard extends StatelessWidget {
  const FloatingCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin,
    this.radius,
    this.borderRadius,
    this.onTap,
    this.onLongPress,
    this.backgroundColor,
    this.borderColor,
    this.frosted = false,
    this.inkGlass = false,
    this.thickGlass = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry? margin;
  final double? radius;
  final BorderRadius? borderRadius;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? backgroundColor;
  final Color? borderColor;
  final bool frosted;
  final bool inkGlass;
  final bool thickGlass;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final media = MediaQuery.maybeOf(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final glass =
        frosted &&
        tokens.glassEnabled &&
        media?.highContrast != true &&
        media?.disableAnimations != true;
    final corners =
        borderRadius ?? BorderRadius.circular(radius ?? tokens.cardRadius);
    final defaultSurface = glass
        ? thickGlass && tokens.inkMenu
              ? tokens.cardSurface.withValues(alpha: .78)
              : tokens.glassSurface
        : tokens.cardSurface;
    final bg =
        backgroundColor ??
        (inkGlass
            ? tokens.inkPrimary.withValues(
                alpha: glass
                    ? Theme.of(context).brightness == Brightness.dark
                          ? .84
                          : .80
                    : 1,
              )
            : defaultSurface);
    final border = borderColor ?? tokens.subtleBorder;

    Widget surface = Container(
      foregroundDecoration: glass && !tokens.inkMenu
          ? BoxDecoration(
              borderRadius: corners,
              border: Border.all(color: const Color(0x25FFFFFF), width: .75),
            )
          : null,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: corners,
        gradient: glass
            ? RadialGradient(
                center: tokens.inkMenu
                    ? const Alignment(-.88, -1.7)
                    : Alignment.topLeft,
                radius: 1.45,
                colors: [
                  Color.alphaBlend(
                    Colors.white.withValues(
                      alpha: !tokens.inkMenu || dark
                          ? .14
                          : inkGlass
                          ? .30
                          : .55,
                    ),
                    bg,
                  ),
                  bg,
                ],
              )
            : null,
        border: Border.all(
          color: border,
          width: glass && tokens.inkMenu ? .5 : 1,
        ),
        boxShadow: glass ? null : tokens.cardShadows,
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          onLongPress: onLongPress,
          borderRadius: corners,
          child: Padding(padding: padding, child: child),
        ),
      ),
    );

    if (glass) {
      final sigma = thickGlass
          ? 30.0
          : dark && tokens.inkMenu
          ? 22.0
          : 20.0;
      final blur = ImageFilter.blur(sigmaX: sigma, sigmaY: sigma);
      final pane = ClipRRect(
        borderRadius: corners,
        child: BackdropFilter(
          filter: tokens.inkMenu
              ? ImageFilter.compose(
                  outer: _saturation(dark ? 1.5 : 1.7),
                  inner: blur,
                )
              : blur,
          child: surface,
        ),
      );
      surface = RepaintBoundary(
        child: tokens.inkMenu
            ? CustomPaint(
                painter: _GlassShadow(corners, dark),
                foregroundPainter: _GlassRim(corners, dark, inkGlass),
                child: pane,
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: corners,
                  boxShadow: tokens.dockShadows,
                ),
                child: pane,
              ),
      );
    }

    if (margin != null) {
      surface = Padding(padding: margin!, child: surface);
    }
    return surface;
  }
}

ColorFilter _saturation(double amount) {
  final red = .2126 * (1 - amount);
  final green = .7152 * (1 - amount);
  final blue = .0722 * (1 - amount);
  return ColorFilter.matrix([
    red + amount,
    green,
    blue,
    0,
    0,
    red,
    green + amount,
    blue,
    0,
    0,
    red,
    green,
    blue + amount,
    0,
    0,
    0,
    0,
    0,
    1,
    0,
  ]);
}

class _GlassShadow extends CustomPainter {
  const _GlassShadow(this.corners, this.dark);
  final BorderRadius corners;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rim = corners.toRRect(rect);
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(rect.inflate(40)),
      Path()..addRRect(rim),
    );
    canvas.save();
    canvas.clipPath(outside, doAntiAlias: false);
    final shadows = [
      BoxShadow(
        blurRadius: dark ? 24 : 22,
        spreadRadius: -7,
        offset: const Offset(0, 10),
        color: dark ? const Color(0xAE000000) : const Color(0x48111111),
      ),
      BoxShadow(
        blurRadius: 8,
        spreadRadius: -2,
        offset: const Offset(0, 3),
        color: dark ? const Color(0x47000000) : const Color(0x20111111),
      ),
    ];
    for (final shadow in shadows) {
      canvas.drawRRect(
        rim.shift(shadow.offset).inflate(shadow.spreadRadius),
        shadow.toPaint(),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlassShadow oldDelegate) =>
      oldDelegate.corners != corners || oldDelegate.dark != dark;
}

class _GlassRim extends CustomPainter {
  const _GlassRim(this.corners, this.dark, this.ink);
  final BorderRadius corners;
  final bool dark;
  final bool ink;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bright = Colors.white.withValues(
      alpha: ink
          ? dark
                ? .95
                : .55
          : dark
          ? .40
          : .95,
    );
    final faint = Colors.white.withValues(alpha: dark && !ink ? .05 : .14);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..shader = SweepGradient(
        colors: [bright, faint, bright, faint, bright],
        stops: const [0, .24, .50, .76, 1],
        transform: const GradientRotation(215 * math.pi / 180),
      ).createShader(rect);
    canvas.drawRRect(corners.toRRect(rect).deflate(.5), paint);
  }

  @override
  bool shouldRepaint(_GlassRim oldDelegate) =>
      oldDelegate.corners != corners ||
      oldDelegate.dark != dark ||
      oldDelegate.ink != ink;
}

/// Top header bar that renders as a detached FloatingCard island in
/// FloatingCard mode, or a clean flush header in Classic mode.
class FloatingHeaderBar extends StatelessWidget {
  const FloatingHeaderBar({
    super.key,
    required this.title,
    this.titleTrailing,
    this.onTitleTap,
    this.actions = const [],
    this.compact = false,
  });

  final String title;
  final Widget? titleTrailing;
  final VoidCallback? onTitleTap;
  final List<Widget> actions;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    Widget titleNode = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
              fontFamily: compact && tokens.inkMenu ? inkTitleFont : null,
              fontSize: compact && tokens.inkMenu ? 25 : null,
              fontWeight: FontWeight.w700,
              letterSpacing: compact && tokens.inkMenu ? 1.1 : -0.2,
              color: tokens.inkPrimary,
            ),
          ),
        ),
        if (titleTrailing != null) ...[
          const SizedBox(width: 6),
          titleTrailing!,
        ],
      ],
    );

    if (onTitleTap != null) {
      titleNode = InkWell(
        onTap: onTitleTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
          child: titleNode,
        ),
      );
    }

    final row = Row(
      children: [
        Expanded(
          child: Align(alignment: Alignment.centerLeft, child: titleNode),
        ),
        ...actions,
      ],
    );

    if (compact) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 14, 2),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 44),
          child: row,
        ),
      );
    }

    if (tokens.isFloatingCard) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
        child: FloatingCard(
          radius: 18,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: row,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 14, 8),
      child: row,
    );
  }
}

/// Minimal circular icon button styled for InkBox's monochrome hand-drawn icons.
class InkCircleButton extends StatelessWidget {
  const InkCircleButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.highlighted = false,
    this.bare = false,
  });

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final bool highlighted;
  final bool bare;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final btn = Material(
      color: highlighted
          ? tokens.accentSoft
          : bare && tokens.inkMenu
          ? Colors.transparent
          : tokens.surfaceVariant,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(
            child: Opacity(opacity: onPressed == null ? .38 : 1, child: icon),
          ),
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

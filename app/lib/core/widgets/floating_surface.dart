import 'dart:ui';

import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';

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

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final media = MediaQuery.maybeOf(context);
    final glass =
        frosted &&
        tokens.glassEnabled &&
        media?.highContrast != true &&
        media?.disableAnimations != true;
    final corners =
        borderRadius ?? BorderRadius.circular(radius ?? tokens.cardRadius);
    final defaultSurface = glass ? tokens.glassSurface : tokens.cardSurface;
    final bg = backgroundColor ??
        (inkGlass ? tokens.inkPrimary.withValues(alpha: glass ? .84 : 1) : defaultSurface);
    final border = borderColor ?? tokens.subtleBorder;

    Widget surface = Container(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: corners,
        gradient: glass
            ? RadialGradient(
                center: Alignment.topLeft,
                radius: 1.45,
                colors: [Color.alphaBlend(const Color(0x26FFFFFF), bg), bg],
              )
            : null,
        border: Border.all(color: border, width: 1),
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
      surface = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: corners,
            boxShadow: tokens.dockShadows,
          ),
          child: ClipRRect(
            borderRadius: corners,
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: surface,
            ),
          ),
        ),
      );
    }

    if (margin != null) {
      surface = Padding(padding: margin!, child: surface);
    }
    return surface;
  }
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
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.2,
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
          child: Align(
            alignment: Alignment.centerLeft,
            child: titleNode,
          ),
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
  });

  final Widget icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final btn = Material(
      color: highlighted ? tokens.accentSoft : tokens.surfaceVariant,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 36,
          height: 36,
          child: Center(child: icon),
        ),
      ),
    );
    if (tooltip != null) {
      return Tooltip(message: tooltip!, child: btn);
    }
    return btn;
  }
}

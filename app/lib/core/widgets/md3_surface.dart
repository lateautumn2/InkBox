import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';
import 'ink_wash.dart';

/// Standard Material Design 3 surface card (outlined tonal container, zero floating shadow).
class InkCard extends StatelessWidget {
  const InkCard({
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
    this.elevation = 0,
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
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final corners =
        borderRadius ?? BorderRadius.circular(radius ?? tokens.cardRadius);
    final bg = backgroundColor ?? tokens.cardSurface;
    final border = borderColor ?? tokens.subtleBorder;

    Widget content = Padding(padding: padding, child: child);
    if (onTap != null || onLongPress != null) {
      content = InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: corners,
        child: content,
      );
    }

    Widget card = Material(
      color: bg,
      elevation: elevation,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: corners,
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: content,
    );

    if (margin != null) {
      card = Padding(padding: margin!, child: card);
    }
    return card;
  }
}

/// Flush Material Design 3 top header bar.
class InkHeaderBar extends StatelessWidget {
  const InkHeaderBar({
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

    return Padding(
      padding: EdgeInsets.fromLTRB(16, compact ? 2 : 8, 14, compact ? 2 : 8),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: compact ? 44 : 48),
        child: Row(
          children: [
            Expanded(
              child: Align(alignment: Alignment.centerLeft, child: titleNode),
            ),
            ...actions,
          ],
        ),
      ),
    );
  }
}

/// Flush Material Design 3 modal bottom sheet container (28dp top corners, opaque tonal surface).
class InkBottomSheetSurface extends StatelessWidget {
  const InkBottomSheetSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(16, 12, 16, 16),
    this.showDragHandle = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool showDragHandle;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return Material(
      color: tokens.cardSurface,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: padding,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (showDragHandle) ...[
                Center(
                  child: Container(
                    width: 32,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.inkMuted.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              Flexible(child: child),
            ],
          ),
        ),
      ),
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
          : bare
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

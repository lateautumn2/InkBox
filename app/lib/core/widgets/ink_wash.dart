import 'package:material_ui/material_ui.dart';

import '../icons/ink_icons.dart';
import '../theme/inkbox_theme.dart';

const inkTitleFont = 'InkWenKai';

class InkPress extends StatefulWidget {
  const InkPress({super.key, required this.child, this.enabled = true});

  final Widget child;
  final bool enabled;

  @override
  State<InkPress> createState() => _InkPressState();
}

class _InkPressState extends State<InkPress> {
  bool _pressed = false;

  void _release(PointerEvent _) {
    if (_pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled || MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return Listener(
      onPointerDown: (_) => setState(() => _pressed = true),
      onPointerUp: _release,
      onPointerCancel: _release,
      child: AnimatedScale(
        scale: _pressed ? .97 : 1,
        duration: const Duration(milliseconds: 160),
        curve: const Cubic(.22, .61, .36, 1),
        child: widget.child,
      ),
    );
  }
}

class InkBrushStroke extends StatelessWidget {
  const InkBrushStroke({super.key});

  @override
  Widget build(BuildContext context) {
    final ink = InkBoxTokens.of(context).inkPrimary;
    // The matrix turns transparent black into ink. Keep it inside the brush bounds.
    return ClipRect(
      child: ColorFiltered(
        colorFilter: ColorFilter.matrix([
          0,
          0,
          0,
          0,
          ink.r * 255,
          0,
          0,
          0,
          0,
          ink.g * 255,
          0,
          0,
          0,
          0,
          ink.b * 255,
          -.2126,
          -.7152,
          -.0722,
          0,
          255,
        ]),
        child: Image.asset(
          'assets/ink_brush.png',
          fit: BoxFit.fill,
          excludeFromSemantics: true,
        ),
      ),
    );
  }
}

class InkFilterChip extends StatelessWidget {
  const InkFilterChip({
    super.key,
    required this.label,
    required this.onTap,
    this.selected = false,
    this.leading,
  });

  final String label;
  final VoidCallback? onTap;
  final bool selected;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final ink = selected ? tokens.cardSurface : tokens.inkPrimary;
    return Semantics(
      selected: selected,
      child: InkPress(
        enabled: onTap != null,
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            foregroundColor: ink,
            backgroundColor: selected ? tokens.inkPrimary : Colors.transparent,
            side: BorderSide(
              color: selected
                  ? tokens.inkPrimary
                  : tokens.inkMuted.withValues(alpha: .43),
            ),
            textStyle: const TextStyle(fontSize: 12),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (leading != null) ...[leading!, const SizedBox(width: 5)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InkTag extends StatelessWidget {
  const InkTag(
    this.label, {
    super.key,
    this.warning = false,
    this.solid = false,
  });

  final String label;
  final bool warning;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: warning
            ? tokens.accentWarm.withValues(alpha: .13)
            : solid
            ? tokens.inkPrimary
            : tokens.surfaceVariant,
        borderRadius: BorderRadius.circular(3),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            height: 1.1,
            fontSize: 11,
            color: warning
                ? tokens.accentWarm
                : solid
                ? tokens.cardSurface
                : tokens.inkMuted,
          ),
        ),
      ),
    );
  }
}

class InkLaunch extends StatelessWidget {
  const InkLaunch({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 480),
      curve: const Interval(.25, 1, curve: Curves.easeOutCubic),
      child: child,
      builder: (context, opacity, content) {
        return Stack(
          fit: StackFit.expand,
          children: [
            content!,
            if (tokens.inkMenu &&
                opacity > 0 &&
                !MediaQuery.disableAnimationsOf(context))
              IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    opacity: opacity,
                    child: ColoredBox(
                      color: tokens.canvasBg,
                      child: Center(
                        child: SizedBox.square(
                          dimension: 260,
                          child: Stack(
                            alignment: Alignment.center,
                            children: [
                              Opacity(
                                opacity: dark ? .20 : .12,
                                child: ShaderMask(
                                  blendMode: BlendMode.dstIn,
                                  shaderCallback: (bounds) =>
                                      const RadialGradient(
                                        colors: [
                                          Colors.white,
                                          Colors.transparent,
                                        ],
                                        stops: [.58, 1],
                                      ).createShader(bounds),
                                  child: Image.asset(
                                    'assets/ink_launch_wash.png',
                                    color: dark ? Colors.white : null,
                                    colorBlendMode: dark
                                        ? BlendMode.difference
                                        : null,
                                  ),
                                ),
                              ),
                              Text(
                                '墨\n匣',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: tokens.inkPrimary,
                                  fontFamily: inkTitleFont,
                                  fontSize: 70,
                                  height: .94,
                                  decoration: TextDecoration.none,
                                ),
                              ),
                              const Positioned(
                                bottom: 42,
                                right: 68,
                                child: InkShelfSeal(),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class InkShelfNavigation extends StatelessWidget {
  const InkShelfNavigation({
    super.key,
    required this.segments,
    required this.shelf,
    required this.onShelfTap,
  });

  final Widget? segments;
  final String shelf;
  final VoidCallback onShelfTap;

  @override
  Widget build(BuildContext context) {
    final shelfButton = TextButton(
      onPressed: onShelfTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        textStyle: const TextStyle(fontSize: 11),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(shelf, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          const SizedBox(width: 3),
          const InkIconWidget(InkIcon.chevronDown, size: 13),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          if (segments case final selector?) Flexible(flex: 3, child: selector),
          Flexible(flex: 2, child: shelfButton),
        ],
      ),
    );
  }
}

class InkShelfSeal extends StatelessWidget {
  const InkShelfSeal({super.key});

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: InkBoxTokens.of(context).accentWarm,
        borderRadius: BorderRadius.circular(3),
        border: Border.all(color: const Color(0x65FFFFFF)),
      ),
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 3, vertical: 2),
        child: Text(
          '墨匣\n藏书',
          textScaler: TextScaler.noScaling,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: inkTitleFont,
            fontSize: 9,
            height: 1,
            color: Colors.white,
          ),
        ),
      ),
    ),
  );
}

/// Full-bleed paper cover for books whose cover image is unavailable.
class InkThreadCover extends StatelessWidget {
  const InkThreadCover({super.key, required this.title, this.badge});

  final String title;
  final Widget? badge;

  @override
  Widget build(BuildContext context) {
    const palette = [
      Color(0xFF191919),
      Color(0xFF373737),
      Color(0xFF6F6F6D),
      Color(0xFFE0DFDA),
    ];
    final cloth = palette[title.hashCode.abs() % palette.length];
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(4),
          boxShadow: const [
            BoxShadow(
              color: Color(0x34111111),
              blurRadius: 8,
              spreadRadius: -3,
              offset: Offset(0, 5),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth;
              final height = constraints.maxHeight;
              final slipWidth = (width * .22).clamp(10.0, 25.0);
              final slipHeight = height * .58;
              final inset = (height * .09).clamp(3.0, 13.0);
              final glyphs = title.trim().runes.take(12).toList();
              final glyphCount = glyphs.isEmpty ? 1 : glyphs.length;
              final size = ((slipHeight - 6) / glyphCount / 1.2).clamp(
                1.0,
                slipWidth * .72,
              );
              return ColoredBox(
                color: cloth,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    const CustomPaint(painter: _StitchPainter()),
                    PositionedDirectional(
                      top: inset,
                      end: width * .12,
                      width: slipWidth,
                      height: slipHeight,
                      child: ColoredBox(
                        color: const Color(0xFFF7F6F2),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: ExcludeSemantics(
                            child: Text(
                              glyphs.map(String.fromCharCode).join('\n'),
                              textAlign: TextAlign.center,
                              maxLines: 12,
                              textScaler: TextScaler.noScaling,
                              style: TextStyle(
                                fontFamily: inkTitleFont,
                                fontSize: size,
                                height: 1.18,
                                color: const Color(0xFF191919),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (badge case final child?)
                      PositionedDirectional(start: 5, bottom: 5, child: child),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _StitchPainter extends CustomPainter {
  const _StitchPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final back = size.width * .10;
    final stroke = Paint()
      ..color = const Color(0x4DFFFFFF)
      ..strokeWidth = .65;
    canvas.drawRect(
      Rect.fromLTWH(0, 0, back, size.height),
      Paint()..color = const Color(0x29000000),
    );
    canvas.drawLine(Offset(back, 0), Offset(back, size.height), stroke);
    for (var i = 1; i <= 4; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(back + 2, y), stroke);
    }
  }

  @override
  bool shouldRepaint(_StitchPainter oldDelegate) => false;
}

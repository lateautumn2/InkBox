import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';

CustomTransitionPage<void> bookOpeningPage(LocalKey key, Widget child) =>
    CustomTransitionPage<void>(
      key: key,
      child: child,
      transitionDuration: const Duration(milliseconds: 460),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      transitionsBuilder: (context, animation, _, child) {
        final reducedMotion = MediaQuery.disableAnimationsOf(context);
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final t = reducedMotion ? 1.0 : animation.value;
            final closing = animation.status == AnimationStatus.reverse;
            final page = closing
                ? t
                : const Interval(.16, .78, curve: Curves.easeOut).transform(t);
            return Stack(
              fit: StackFit.expand,
              children: [
                if (t < 1 && !closing)
                  ColoredBox(
                    key: const ValueKey('reader-opening-background'),
                    color: Theme.of(context).scaffoldBackgroundColor
                        .withValues(alpha: const Interval(0, .38).transform(t)),
                  ),
                Opacity(
                  key: const ValueKey('reader-opening-content'),
                  opacity: page,
                  child: Transform.scale(
                    scale: closing ? 1.0 : .975 + .025 * page,
                    child: child,
                  ),
                ),
                if (t < 1 && !closing)
                  IgnorePointer(
                    key: const ValueKey('reader-opening-cover'),
                    child: _OpeningCover(progress: t),
                  ),
              ],
            );
          },
        );
      },
    );

class _OpeningCover extends StatelessWidget {
  const _OpeningCover({required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final width = math.min(
      328.0,
      math.min(size.width * .47, size.height * .49),
    );
    final tokens = InkBoxTokens.of(context);
    final opening = const Interval(
      .06,
      .94,
      curve: Curves.easeInOutCubic,
    ).transform(progress);
    final alpha =
        const Interval(0, .14, curve: Curves.easeOut).transform(progress) *
        (1 -
            const Interval(.56, .97, curve: Curves.easeIn).transform(progress));
    final angle = -math.pi * opening;
    final inside = opening > .5;
    final cover = inside ? tokens.cardSurface : tokens.inkPrimary;
    final edge = inside ? tokens.subtleBorder : tokens.inkMuted;
    return Center(
      child: Transform.translate(
        offset: Offset(width * .45 * opening, 0),
        child: Opacity(
          opacity: alpha,
          child: Transform(
            alignment: Alignment.centerLeft,
            transform: Matrix4.identity()
              ..setEntry(3, 2, .0014)
              ..rotateY(angle),
            child: Container(
              width: width,
              height: width * 1.38,
              decoration: BoxDecoration(
                color: cover,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(3),
                  right: Radius.circular(9),
                ),
                border: Border.all(color: edge),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x44000000),
                    blurRadius: 22,
                    offset: Offset(4, 10),
                  ),
                ],
                gradient: LinearGradient(
                  colors: [
                    Color.lerp(cover, edge, .55)!,
                    cover,
                    cover,
                    Color.lerp(cover, edge, .24)!,
                  ],
                  stops: const [0, .08, .96, 1],
                ),
              ),
              padding: EdgeInsets.all(width * .12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: edge.withValues(alpha: .55)),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

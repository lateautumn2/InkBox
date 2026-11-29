part of 'bound_book_paper.dart';

class BoundBookSpread extends StatelessWidget {
  const BoundBookSpread({
    super.key,
    required this.paper,
    required this.progress,
    required this.bookmarked,
    required this.child,
  });

  final Color paper;
  final double progress;
  final bool bookmarked;
  final Widget child;

  static Color deskColor(Color paper) => paper.computeLuminance() < .22
      ? const Color(0xFF0A0A0A)
      : const Color(0xFFE8E6E1);

  /// The paginator and both leaves must agree on the exact paper rectangle.
  static EdgeInsets insetsFor(Size viewport) => EdgeInsets.fromLTRB(
    (viewport.width * .029).clamp(9.0, 30.0),
    (viewport.height * .0285).clamp(5.0, 20.0),
    (viewport.width * .029).clamp(9.0, 30.0),
    (viewport.height * .0255).clamp(5.0, 18.0),
  );

  @override
  Widget build(BuildContext context) {
    final dark = paper.computeLuminance() < .22;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final insets = insetsFor(size);
        return ColoredBox(
          color: deskColor(paper),
          child: Stack(
            fit: StackFit.expand,
            children: [
              Positioned(
                right: 0,
                bottom: 0,
                width: size.width * .76,
                height: size.height * .41,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const RadialGradient(
                    center: Alignment.bottomRight,
                    radius: .95,
                    colors: [Colors.white, Colors.transparent],
                  ).createShader(rect),
                  child: ColorFiltered(
                    // The reference wash is ink on white. Map its luminance
                    // to alpha so that only the painted strokes reach the desk.
                    colorFilter: ColorFilter.matrix([
                      0,
                      0,
                      0,
                      0,
                      dark ? 255 : 0,
                      0,
                      0,
                      0,
                      0,
                      dark ? 255 : 0,
                      0,
                      0,
                      0,
                      0,
                      dark ? 255 : 0,
                      -.045,
                      -.15,
                      -.015,
                      .21,
                      0,
                    ]),
                    child: Image.asset(
                      'assets/ink_menu_mountains.png',
                      fit: BoxFit.cover,
                      alignment: Alignment.bottomRight,
                      excludeFromSemantics: true,
                    ),
                  ),
                ),
              ),
              RepaintBoundary(
                child: CustomPaint(
                  painter: _SpreadPaperPainter(paper, progress.clamp(0, 1)),
                ),
              ),
              Padding(padding: insets, child: child),
              if (bookmarked)
                Positioned(
                  left: size.width / 2 + (size.width * .025).clamp(12.0, 26.0),
                  top: insets.top - 2,
                  child: IgnorePointer(
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 420),
                      builder: (_, t, ribbon) => Transform.rotate(
                        angle: .045 * (1 - t) * math.sin(t * math.pi * 2),
                        alignment: Alignment.topCenter,
                        child: ribbon,
                      ),
                      child: InkBookmarkRibbon(
                        color: InkBoxTokens.of(context).accentWarm,
                        width: 13,
                        height: (size.height * .27).clamp(45.0, 180.0),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SpreadPaperPainter extends CustomPainter {
  const _SpreadPaperPainter(this.paper, this.progress);
  final Color paper;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = paper.computeLuminance() < .22;
    final leaves = BoundBookSpread.insetsFor(size)
        .deflateRect(Offset.zero & size);
    if (leaves.isEmpty) return;
    final cover = RRect.fromRectAndRadius(
      Rect.fromLTRB(
        leaves.left - 9,
        leaves.top - 6,
        leaves.right + 9,
        leaves.bottom + 7,
      ),
      const Radius.circular(5),
    );
    canvas.drawShadow(
      Path()..addRRect(cover),
      const Color(0x80000000),
      8,
      false,
    );
    canvas.drawRRect(
      cover,
      Paint()..color = dark ? const Color(0xFF2A2A28) : const Color(0xFF1C1C1C),
    );

    final edgeFill = Paint()
      ..color = dark ? const Color(0xFF222220) : const Color(0xFFE2E0DA);
    final edgeRule = Paint()
      ..color = dark ? const Color(0xFF33332F) : const Color(0xFFC9C6BF)
      ..strokeWidth = .6;
    final leftStack = 2 + 6 * progress;
    final rightStack = 8 - 6 * progress;
    for (final edge in [
      Rect.fromLTWH(
        leaves.left - leftStack,
        leaves.top + 1,
        leftStack,
        leaves.height - 2,
      ),
      Rect.fromLTWH(
        leaves.right,
        leaves.top + 1,
        rightStack,
        leaves.height - 2,
      ),
    ]) {
      canvas.drawRect(edge, edgeFill);
      for (var x = edge.left + .5; x < edge.right; x += 1.6) {
        canvas.drawLine(Offset(x, edge.top), Offset(x, edge.bottom), edgeRule);
      }
    }

    canvas.drawRect(leaves, Paint()..color = paper);
    final fiber = Paint()..strokeWidth = .5;
    for (var y = 3; y < leaves.height; y += 3) {
      fiber.color = (dark ? Colors.white : Colors.black).withValues(
        alpha: (y % 11) * (dark ? .0012 : .0017),
      );
      canvas.drawLine(
        Offset(leaves.left, leaves.top + y),
        Offset(leaves.right, leaves.top + y),
        fiber,
      );
    }
    final shadowWidth = math.min(70.0, leaves.width / 4);
    final crease = Rect.fromCenter(
      center: leaves.center,
      width: 2 * shadowWidth,
      height: leaves.height,
    );
    final center = Colors.black.withValues(alpha: dark ? .55 : .16);
    final shoulder = Colors.black.withValues(alpha: dark ? .18 : .05);
    canvas.drawRect(
      crease,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Colors.transparent,
            shoulder,
            center,
            shoulder,
            Colors.transparent,
          ],
          stops: const [0, .31, .5, .69, 1],
        ).createShader(crease),
    );
    canvas.drawLine(
      crease.topCenter,
      crease.bottomCenter,
      Paint()..color = dark ? const Color(0x24FFFFFF) : const Color(0x2E000000),
    );
  }

  @override
  bool shouldRepaint(_SpreadPaperPainter oldDelegate) =>
      oldDelegate.paper != paper || oldDelegate.progress != progress;
}

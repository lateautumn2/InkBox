import 'dart:math' as math;

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';

/// Where the tapped book sits on screen and what its cover looks like, so the
/// opening transition can start from exactly that book.
class BookOpenOrigin {
  const BookOpenOrigin._(this.rect, this.cover);
  final Rect rect;
  final Widget cover;

  static BookOpenOrigin? _pending;
  static DateTime _pendingAt = DateTime.fromMillisecondsSinceEpoch(0);
  static final Map<LocalKey, BookOpenOrigin?> _claimed = {};

  static void record(Rect rect, Widget cover) {
    _pending = BookOpenOrigin._(rect, cover);
    _pendingAt = DateTime.now();
  }

  /// Claims the pending origin for a page. Repeated calls with the same key
  /// (the router may rebuild pages) return the same origin.
  static BookOpenOrigin? claim(LocalKey key) {
    if (_claimed.containsKey(key)) return _claimed[key];
    final fresh =
        DateTime.now().difference(_pendingAt) < const Duration(seconds: 2);
    final origin = fresh ? _pending : null;
    _pending = null;
    if (_claimed.length > 8) _claimed.remove(_claimed.keys.first);
    return _claimed[key] = origin;
  }
}

/// Wrap a book cover with this so tapping it opens the book from the cover.
class BookOpenSource extends StatelessWidget {
  const BookOpenSource({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: (_) {
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.hasSize || !box.attached) return;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      BookOpenOrigin.record(rect, child);
    },
    child: child,
  );
}

/// The tapped book grows to the centre, then its cover swings open like a book
/// cover around the left spine while the book keeps growing until the reader fills the screen.
CustomTransitionPage<void> bookOpeningPage(LocalKey key, Widget child) {
  final origin = BookOpenOrigin.claim(key);
  return CustomTransitionPage<void>(
    key: key,
    child: child,
    transitionDuration: const Duration(milliseconds: 1100),
    reverseTransitionDuration: const Duration(milliseconds: 180),
    transitionsBuilder: (context, animation, _, child) {
      final reducedMotion = MediaQuery.disableAnimationsOf(context);
      return AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (context, child) {
          final t = reducedMotion ? 1.0 : animation.value;
          final closing = animation.status == AnimationStatus.reverse;
          return _OpeningBook(
            progress: t,
            closing: closing,
            origin: origin,
            child: child!,
          );
        },
      );
    },
  );
}

class _OpeningBook extends StatefulWidget {
  const _OpeningBook({
    required this.progress,
    required this.closing,
    required this.origin,
    required this.child,
  });
  final double progress;
  final bool closing;
  final BookOpenOrigin? origin;
  final Widget child;

  @override
  State<_OpeningBook> createState() => _OpeningBookState();
}

class _OpeningBookState extends State<_OpeningBook> {
  /// Global offset of this overlay, so the tapped book's global rect can be
  /// mapped into local coordinates. Unknown until the first frame is laid out.
  Offset? _offset;

  double get progress => widget.progress;
  bool get closing => widget.closing;
  BookOpenOrigin? get origin => widget.origin;
  Widget get child => widget.child;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final box = context.findRenderObject();
      if (!mounted || box is! RenderBox || !box.attached) return;
      setState(() => _offset = box.localToGlobal(Offset.zero));
    });
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _buildBook(context, constraints.biggest),
  );

  Widget _buildBook(BuildContext context, Size screen) {
    final screenRect = Offset.zero & screen;
    final t = closing ? 1.0 : progress;

    // Stage 1: tapped book -> large, centred closed book.
    final aspect = origin == null || origin!.rect.height <= 0
        ? 1 / 1.38
        : (origin!.rect.width / origin!.rect.height).clamp(.45, 1.0);
    final bigH = math.min(screen.height * .62, screen.width * .78 / aspect);
    final bigRect = Rect.fromCenter(
      center: screenRect.center,
      width: bigH * aspect,
      height: bigH,
    );
    final originRect = origin?.rect.shift(-(_offset ?? Offset.zero));
    final startRect =
        originRect ??
        Rect.fromCenter(
          center: screenRect.center,
          width: bigRect.width * .55,
          height: bigRect.height * .55,
        );
    final grow = const Interval(
      0,
      .42,
      curve: Curves.easeInOutCubic,
    ).transform(t);
    // Stage 2: keep growing to the full screen while opening.
    final fill = const Interval(
      .40,
      .92,
      curve: Curves.easeInOutCubic,
    ).transform(t);
    final rect = Rect.lerp(
      Rect.lerp(startRect, bigRect, grow),
      screenRect,
      fill,
    )!;
    final scale = math.max(
      rect.width / screen.width,
      rect.height / screen.height,
    );

    final open = const Interval(
      .40,
      .86,
      curve: Curves.easeInOutCubic,
    ).transform(t);
    final angle = math.pi * .9 * open;
    final fadeIn = closing
        ? progress
        : origin != null
        ? (_offset == null ? 0.0 : 1.0)
        : const Interval(0, .12, curve: Curves.easeOut).transform(t);
    final coverAlpha =
        1 - const Interval(.80, .90, curve: Curves.easeIn).transform(t);
    final scrim =
        const Interval(0, .35).transform(t) *
        (1 - const Interval(.6, 1).transform(t));
    final radius = BorderRadius.circular(6 * (1 - fill));
    final cover = origin?.cover ?? const _FallbackCover();

    return Stack(
      fit: StackFit.expand,
      children: [
        ColoredBox(
          key: const ValueKey('reader-opening-background'),
          color: const Color(0xFF000000).withValues(alpha: .45 * scrim),
        ),
        Positioned.fromRect(
          rect: rect,
          child: Opacity(
            opacity: fadeIn,
            child: Stack(
              clipBehavior: Clip.none,
              fit: StackFit.expand,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: radius,
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0x66000000),
                        blurRadius: 26 * (1 - fill),
                        offset: Offset(0, 12 * (1 - fill)),
                      ),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: radius,
                    child: ColoredBox(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      child: OverflowBox(
                        minWidth: screen.width,
                        maxWidth: screen.width,
                        minHeight: screen.height,
                        maxHeight: screen.height,
                        child: Transform.scale(
                          key: const ValueKey('reader-opening-content'),
                          scale: scale,
                          child: IgnorePointer(ignoring: t < 1, child: child),
                        ),
                      ),
                    ),
                  ),
                ),
                if (t < 1 && !closing)
                  IgnorePointer(
                    key: const ValueKey('reader-opening-cover'),
                    child: Opacity(
                      opacity: coverAlpha,
                      child: _CoverLeaf(
                        angle: angle,
                        size: rect.size,
                        radius: radius,
                        cover: cover,
                        backColor: Theme.of(context).scaffoldBackgroundColor,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// The front cover, hinged on the left spine. It swings towards the viewer like
/// the cover of a real book; past 90 degrees its inner side becomes visible.
class _CoverLeaf extends StatelessWidget {
  const _CoverLeaf({
    required this.angle,
    required this.size,
    required this.radius,
    required this.cover,
    required this.backColor,
  });
  final double angle;
  final Size size;
  final BorderRadius radius;
  final Widget cover;
  final Color backColor;

  @override
  Widget build(BuildContext context) {
    final showBack = angle > math.pi / 2;
    // 0 when flat, 1 when edge-on: shading follows how much the leaf is turned.
    final turn = math.sin(angle).clamp(0.0, 1.0);
    final face = ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (showBack)
            ColoredBox(
              color: Color.lerp(backColor, const Color(0xFF000000), .06)!,
            )
          else
            cover,
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: showBack ? Alignment.centerRight : Alignment.centerLeft,
                end: showBack ? Alignment.centerLeft : Alignment.centerRight,
                colors: [
                  const Color(0xFF000000).withValues(alpha: .10 + .30 * turn),
                  const Color(0x00000000),
                ],
                stops: const [0, .30],
              ),
            ),
          ),
        ],
      ),
    );
    return Transform(
      alignment: Alignment.centerLeft,
      transform: Matrix4.identity()
        ..setEntry(3, 2, .3 / math.max(size.width, 1))
        ..rotateY(-angle),
      child: showBack
          ? Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()..rotateY(math.pi),
              child: face,
            )
          : face,
    );
  }
}

class _FallbackCover extends StatelessWidget {
  const _FallbackCover();

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final color = tokens.inkPrimary;
    final edge = tokens.inkMuted;
    return LayoutBuilder(
      builder: (context, c) => Container(
        decoration: BoxDecoration(
          color: color,
          border: Border.all(color: edge),
        ),
        padding: EdgeInsets.all(c.maxWidth * .12),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: edge.withValues(alpha: .55)),
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      ),
    );
  }
}

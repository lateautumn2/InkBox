import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/icons/ink_icons.dart';
import '../../core/widgets/ink_wash.dart';

export 'bound_spread_gesture.dart';

part 'bound_book_spread.dart';

class ReaderFormCards extends StatelessWidget {
  const ReaderFormCards({
    super.key,
    required this.bound,
    required this.onChanged,
  });

  final bool bound;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.readerFormLabel,
          style: TextStyle(
            fontSize: 11,
            letterSpacing: 2,
            color: tokens.inkMuted,
          ),
        ),
        const SizedBox(height: 7),
        Row(
          spacing: 8,
          children: [
            for (final option in [false, true])
              Expanded(
                child: Semantics(
                  selected: option == bound,
                  child: OutlinedButton(
                    onPressed: () => onChanged(option),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 63),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 8,
                      ),
                      backgroundColor: tokens.cardSurface.withValues(
                        alpha: .50,
                      ),
                      side: BorderSide(
                        color: option == bound
                            ? tokens.inkPrimary
                            : tokens.subtleBorder,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Row(
                          children: [
                            SizedBox(
                              width: 32,
                              height: 41,
                              child: CustomPaint(
                                painter: _ReaderFormPreview(
                                  option,
                                  tokens.inkPrimary,
                                  tokens.accentWarm,
                                ),
                              ),
                            ),
                            const SizedBox(width: 7),
                            Expanded(
                              child: Text(
                                option
                                    ? l10n.readerFormBound
                                    : l10n.readerFormEbook,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: inkTitleFont,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (option == bound)
                          PositionedDirectional(
                            top: -10,
                            end: -7,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: tokens.accentWarm,
                                borderRadius: BorderRadius.circular(3),
                              ),
                              child: const Padding(
                                padding: EdgeInsets.all(2),
                                child: InkIconWidget(
                                  InkIcon.check,
                                  size: 12,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _ReaderFormPreview extends CustomPainter {
  const _ReaderFormPreview(this.bound, this.ink, this.seal);
  final bool bound;
  final Color ink;
  final Color seal;

  @override
  void paint(Canvas canvas, Size size) {
    final border = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = bound ? 1.5 : .7
      ..color = ink.withValues(alpha: bound ? .85 : .35);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(1),
        const Radius.circular(2),
      ),
      border,
    );
    final line = Paint()
      ..color = ink.withValues(alpha: .35)
      ..strokeWidth = .7;
    for (var y = 8.0; y < size.height - 6; y += 5) {
      canvas.drawLine(
        Offset(bound ? 6 : 5, y),
        Offset(size.width - 5, y),
        line,
      );
    }
    if (bound) {
      canvas.drawLine(const Offset(4, 2), Offset(4, size.height - 1), border);
      canvas.drawRect(
        Rect.fromLTWH(size.width - 9, 2, 3, 13),
        Paint()..color = seal,
      );
    }
  }

  @override
  bool shouldRepaint(_ReaderFormPreview oldDelegate) =>
      oldDelegate.bound != bound ||
      oldDelegate.ink != ink ||
      oldDelegate.seal != seal;
}

class BoundBookPaper extends StatelessWidget {
  const BoundBookPaper({
    super.key,
    required this.paper,
    required this.child,
    this.remaining = 0,
  });

  static const horizontalMargin = 11.0;
  static const verticalMargin = 5.0;

  static Widget wrap({
    required bool bound,
    required Color paper,
    required Widget child,
  }) => bound ? BoundBookPaper(paper: paper, child: child) : child;

  final Color paper;
  final Widget child;
  final double remaining;

  @override
  Widget build(BuildContext context) {
    final dark = paper.computeLuminance() < .22;
    return ColoredBox(
      color: dark ? const Color(0xFF101010) : const Color(0xFFECEBE7),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: horizontalMargin,
          vertical: verticalMargin,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF777572) : const Color(0xFF252525),
            borderRadius: BorderRadius.circular(3),
            boxShadow: const [
              BoxShadow(
                color: Color(0x27000000),
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(2, 2, 3, 3),
            child: ColoredBox(
              color: paper,
              child: CustomPaint(
                foregroundPainter: _BoundPaperEdges(dark, remaining),
                child: child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BoundPaperEdges extends CustomPainter {
  const _BoundPaperEdges(this.dark, this.remaining);

  final bool dark;
  final double remaining;

  @override
  void paint(Canvas canvas, Size size) {
    final shadow = dark ? const Color(0x4D000000) : const Color(0x26000000);
    final spine = Rect.fromLTWH(0, 0, 15, size.height);
    canvas.drawRect(
      spine,
      Paint()
        ..shader = LinearGradient(colors: [shadow, Colors.transparent])
            .createShader(spine),
    );
    final line = Paint()
      ..color = dark ? const Color(0x0FFFFFFF) : const Color(0x0F000000)
      ..strokeWidth = .5;
    for (var i = 1; i <= 3; i++) {
      final x = size.width - i * (1 + remaining);
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    final fiber = Paint()..strokeWidth = .5;
    for (var y = 3; y < size.height; y += 3) {
      fiber.color = (dark ? Colors.white : Colors.black).withValues(
        alpha: (y % 11) * (dark ? .0012 : .0017),
      );
      canvas.drawLine(
        Offset(0, y.toDouble()),
        Offset(size.width, y.toDouble()),
        fiber,
      );
    }
  }

  @override
  bool shouldRepaint(_BoundPaperEdges oldDelegate) =>
      oldDelegate.dark != dark || oldDelegate.remaining != remaining;
}

class InkBookmarkRibbon extends StatelessWidget {
  const InkBookmarkRibbon({
    super.key,
    required this.color,
    this.width = 10,
    this.height = 83,
  });

  final Color color;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: CustomPaint(painter: _RibbonPainter(color)),
  );
}

class _RibbonPainter extends CustomPainter {
  const _RibbonPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height)
      ..lineTo(size.width / 2, size.height - 7)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawShadow(path, const Color(0x66000000), 2, true);
    canvas.drawPath(
      path,
      Paint()
        ..shader = LinearGradient(
          colors: [
            Color.lerp(color, Colors.black, .21)!,
            color,
            Color.lerp(color, Colors.white, .19)!,
          ],
          stops: const [0, .38, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_RibbonPainter oldDelegate) => oldDelegate.color != color;
}

String boundFolio(int page, Locale locale) {
  if (locale.languageCode != 'zh' || page <= 0 || page > 9999) {
    return '— $page —';
  }
  const digits = '〇一二三四五六七八九';
  const units = ['千', '百', '十', ''];
  final chars = page.toString().padLeft(4, '0');
  final number = StringBuffer();
  var pendingZero = false;
  for (var i = 0; i < chars.length; i++) {
    final digit = int.parse(chars[i]);
    if (digit == 0) {
      pendingZero = number.isNotEmpty;
      continue;
    }
    if (pendingZero) number.write(digits[0]);
    if (!(i == 2 && digit == 1 && number.isEmpty)) number.write(digits[digit]);
    number.write(units[i]);
    pendingZero = false;
  }
  return '— $number —';
}

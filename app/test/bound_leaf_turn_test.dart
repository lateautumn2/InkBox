import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/features/book_reader/book_reader_settings.dart';
import 'package:inkbox/features/book_reader/bound_book_paper.dart';
import 'package:inkbox/features/book_reader/page_turn_painter.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a turned leaf exposes both faces while the case stays fixed', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(800, 500);
    addTearDown(tester.view.reset);
    final frame = GlobalKey();
    final livePage = GlobalKey();
    const desk = Color(0xFF224466);
    const red = Color(0xFFFF0000);
    const green = Color(0xFF00FF00);
    const blue = Color(0xFF0000FF);
    const yellow = Color(0xFFFFFF00);
    Widget spread(Color background, Color left, Color right, {Key? key}) =>
        ColoredBox(
          key: key,
          color: background,
          child: Padding(
            padding: BoundBookSpread.insetsFor(const Size(800, 500)),
            child: Row(
              children: [
                Expanded(
                  child: SizedBox.expand(child: ColoredBox(color: left)),
                ),
                Expanded(
                  child: SizedBox.expand(child: ColoredBox(color: right)),
                ),
              ],
            ),
          ),
        );
    var commits = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: RepaintBoundary(
          key: frame,
          child: PageTurnStage(
            boundSpread: true,
            isDualSpread: true,
            mode: PageTurnMode.simulation,
            currentPage: spread(desk, red, green, key: livePage),
            nextPage: spread(Colors.white, blue, yellow),
            previousPage: spread(Colors.white, blue, yellow),
            paperColor: Colors.white,
            onTapNormalized: (_, _) {},
            onTurnNext: () => commits++,
            onTurnPrev: () => commits++,
          ),
        ),
      ),
    );

    Future<void> checkFrame(Map<int, Color> samples, {int y = 250}) async {
      final boundary =
          frame.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        for (final sample in {10: desk, 790: desk, ...samples}.entries) {
          final offset = (y * image.width + sample.key) * 4;
          // Fold highlights change luminance; each channel still identifies the page.
          for (var channel = 0; channel < 3; channel++) {
            final expected =
                (sample.value.toARGB32() >> (16 - channel * 8)) & 255;
            expect(
              data.getUint8(offset + channel),
              closeTo(expected, 55),
              reason: 'x=${sample.key}, channel=$channel',
            );
          }
        }
        image.dispose();
      });
      expect(find.byKey(livePage), findsOneWidget);
    }

    final forward = await tester.startGesture(const Offset(752, 250));
    await forward.moveBy(const Offset(-25, 0));
    await forward.moveBy(const Offset(-175, 0));
    await tester.pump();
    await checkFrame({100: red, 490: green, 730: yellow});
    await forward.moveBy(const Offset(-200, 0));
    await tester.pump();
    // The upright leaf retains a narrow curl alongside the spine. The
    // free edge stays aligned from top to bottom through the midpoint.
    for (final y in [60, 250, 440]) {
      await checkFrame({395: red, 406: blue, 422: yellow}, y: y);
    }
    await forward.moveBy(const Offset(-200, 0));
    await tester.pump();
    await checkFrame({80: red, 280: blue, 680: yellow});
    await forward.cancel();
    await tester.pumpAndSettle();
    await checkFrame({100: red, 710: green});
    expect(commits, 0);

    final backward = await tester.startGesture(const Offset(48, 250));
    await backward.moveBy(const Offset(25, 0));
    await backward.moveBy(const Offset(175, 0));
    await tester.pump();
    await checkFrame({70: blue, 330: red, 610: green});
    await backward.moveBy(const Offset(200, 0));
    await tester.pump();
    for (final y in [60, 250, 440]) {
      await checkFrame({378: blue, 394: yellow, 405: green}, y: y);
    }
    await backward.moveBy(const Offset(200, 0));
    await tester.pump();
    await checkFrame({100: blue, 510: yellow, 725: green});
    await backward.up();
    await tester.pumpAndSettle();
    expect(commits, 1);
    expect(tester.takeException(), isNull);
  });
}

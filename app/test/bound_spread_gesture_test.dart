import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/features/book_reader/book_reader_settings.dart';
import 'package:inkbox/features/book_reader/bound_spread_gesture.dart';
import 'package:inkbox/features/book_reader/page_turn_painter.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'a deliberate two-finger pinch exits once; ordinary gestures still reach the page',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      var exits = 0;
      var taps = 0;
      var turns = 0;
      Future<void> showReader({bool enabled = true}) => tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(uiStyle: InkBoxUiStyle.floatingCard),
          home: Scaffold(
            body: BoundSpreadGesture(
              enabled: enabled,
              onExit: () => exits++,
              child: PageTurnStage(
                mode: PageTurnMode.cover,
                isDualSpread: true,
                currentPage: const SizedBox.expand(),
                previousPage: const SizedBox.expand(),
                nextPage: const SizedBox.expand(),
                paperColor: Colors.white,
                onTapNormalized: (_, _) => taps++,
                onTurnNext: () => turns++,
                onTurnPrev: () => turns++,
              ),
            ),
          ),
        ),
      );
      await showReader();
      await tester.pumpAndSettle();
      expect(find.text('双指捏合 · 回到电子书'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2400));
      await tester.pumpAndSettle();
      expect(find.text('双指捏合 · 回到电子书'), findsNothing);
      await tester.tapAt(const Offset(400, 300));
      expect(taps, 1);
      final left = await tester.startGesture(const Offset(230, 260));
      final right = await tester.startGesture(const Offset(530, 260));
      await left.moveBy(const Offset(-35, 0));
      await right.moveBy(const Offset(35, 0));
      expect(exits, 0);
      await left.moveTo(const Offset(350, 260));
      await right.moveTo(const Offset(410, 260));
      expect(exits, 1);
      await left.moveTo(const Offset(375, 260));
      await showReader(enabled: false);
      await right.up();
      await left.up();
      expect(exits, 1);
      await tester.pumpAndSettle();
      expect(turns, 0);
      expect(taps, 1);
      await showReader();
      await tester.pumpAndSettle();
      expect(find.text('双指捏合 · 回到电子书'), findsNothing);
    },
  );
}

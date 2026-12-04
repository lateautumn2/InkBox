import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/core/widgets/ink_status_panel.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('status action stays accessible with large text (dark=$dark)', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(310, 220);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      var retries = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? InkBoxTheme.dark() : InkBoxTheme.light(),
          home: Scaffold(
            body: InkStatusPanel(
              title: 'Could not open the online bookshelf',
              error: true,
              actionLabel: 'Retry',
              onAction: () => retries++,
            ),
          ),
        ),
      );
      final retry = find.widgetWithText(OutlinedButton, 'Retry');
      await tester.ensureVisible(retry);
      await tester.tap(retry);
      expect(retries, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

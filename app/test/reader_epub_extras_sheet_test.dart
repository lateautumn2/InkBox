import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/features/book_reader/reader_epub_extras_sheet.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('extras show footnotes and fetch only the selected image', (
    tester,
  ) async {
    final requests = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: kInkBoxLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: ReaderEpubExtrasSheet(
            chapterTitle: 'An EPUB chapter',
            illustrations: const ['missing.png', 'available.png'],
            footnotes: const ['A referenced passage.'],
            loadIllustration: (href) async {
              requests.add(href);
              throw StateError('Resource unavailable');
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('An EPUB chapter'), findsOneWidget);
    expect(find.text('1. A referenced passage.'), findsOneWidget);
    expect(requests, isEmpty);

    await tester.tap(find.text('Illustration 1'));
    await tester.pumpAndSettle();
    expect(requests, ['missing.png']);
    expect(find.text('This illustration could not be opened'), findsOneWidget);

    await tester.tap(find.text('Illustration 2'));
    await tester.pumpAndSettle();
    expect(requests, ['missing.png', 'available.png']);
    expect(find.text('This illustration could not be opened'), findsOneWidget);

    await tester.tap(find.text('Illustration 2'));
    await tester.pumpAndSettle();
    expect(find.text('This illustration could not be opened'), findsNothing);
  });
}

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/features/online/online_comic_pages.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

final _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
);

Widget _frame(OnlineComicPages pager) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('en'),
  home: MediaQuery(
    data: const MediaQueryData(
      size: Size(320, 550),
      textScaler: TextScaler.linear(2),
    ),
    child: Scaffold(body: pager),
  ),
);

void main() {
  testWidgets('turns by keyboard and ignores late results after cancellation', (
    tester,
  ) async {
    final requests = <(int, SearchCancellation, Completer<Uint8List>)>[];
    final changed = <int>[];
    Widget frame(String chapter, {int initialPage = 0}) => _frame(
      OnlineComicPages(
        chapterKey: chapter,
        pageCount: 3,
        initialPage: initialPage,
        loadPage: (page, cancel) {
          final result = Completer<Uint8List>();
          requests.add((page, cancel, result));
          return result.future;
        },
        onPageChanged: changed.add,
      ),
    );

    await tester.pumpWidget(frame('first'));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    expect(requests.single.$1, 0);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(changed, [1]);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(requests.first.$2.cancelled, isTrue);
    expect(requests.last.$1, 1);
    requests.first.$3.complete(_pixel);
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    requests.last.$3.complete(_pixel);
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);

    await tester.pumpWidget(frame('new chapter', initialPage: 100));
    expect(requests.last.$1, 2);
    expect(find.text('3 / 3'), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.byWidgetPredicate(
              (widget) => widget is IconButton && widget.tooltip == 'Next page',
            ),
          )
          .onPressed,
      isNull,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    expect(requests.last.$2.cancelled, isTrue);
  });

  testWidgets('a failed page retries itself, without turning or skipping it', (
    tester,
  ) async {
    var attempts = 0;
    final changed = <int>[];
    await tester.pumpWidget(
      _frame(
        OnlineComicPages(
          chapterKey: 'bad network',
          pageCount: 1,
          loadPage: (page, cancel) async {
            expect(page, 0);
            if (++attempts == 1) {
              throw const SourceException(SourceErrorKind.network, 'offline');
            }
            return _pixel;
          },
          onPageChanged: changed.add,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('1 / 1'), findsOneWidget);
    expect(attempts, 2);
    expect(changed, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

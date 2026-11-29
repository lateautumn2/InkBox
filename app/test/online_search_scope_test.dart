import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_pages.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/online_sources.dart';

class _SearchEngine extends Fake implements SourceEngine {
  final calls = <(String, String, int)>[];
  String? failing;
  Completer<void>? hold;

  @override
  Future<List<SourceBook>> search(
    OnlineSource source,
    String key,
    int page,
    SearchCancellation cancel,
  ) async {
    calls.add((source.name, key, page));
    await hold?.future;
    cancel.check();
    if (source.name == failing) {
      throw const SourceException(SourceErrorKind.network, 'Fixture offline');
    }
    if (page > 1) return [];
    return [SourceBook(source.id, '/one', '${source.name}书目')];
  }
}

void main() {
  late AppDatabase db;
  late _SearchEngine engine;
  late OnlineLibrary library;
  late int firstId;

  setUp(() async {
    db = AppDatabase.inMemory();
    engine = _SearchEngine();
    library = OnlineLibrary(db, SourceImporter(OnlineFixtureTransport()), {
      for (final kind in SourceEngineKind.values) kind: engine,
    });
    for (final (name, kind, enabled, searchable) in [
      ('甲站', 'legado', true, true),
      ('乙站', 'legado', true, true),
      ('丙站', 'qingyue', true, true),
      ('已停用站', 'legado', false, true),
      ('仅发现站', 'qingyue', true, false),
    ]) {
      final id = await db
          .into(db.onlineSources)
          .insert(
            OnlineSourcesCompanion.insert(
              engine: kind,
              identity: name,
              sourceUrl: 'https://books.example/$name',
              sourceGroup: '',
              name: name,
              original: '{}',
              enabled: enabled,
              discoverEnabled: true,
              searchable: searchable,
              discoverable: true,
            ),
          );
      if (name == '甲站') firstId = id;
    }
  });

  tearDown(() async {
    library.dispose();
    await db.close();
  });

  Future<void> openSearch(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineLibraryProvider.overrideWithValue(library)],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(uiStyle: InkBoxUiStyle.floatingCard),
          home: const OnlineSearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).last;
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets('跨引擎自选只请求勾选书源，加载更多和单源重试尊重范围', (tester) async {
    await openSearch(tester);
    await tap(tester, '全部书源');
    expect(find.text('已停用站'), findsNothing);
    expect(find.text('仅发现站'), findsNothing);
    await tap(tester, '全部书源');
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, '确定'))
          .onPressed,
      isNull,
    );
    await tap(tester, '甲站');
    await tap(tester, '丙站');
    await tap(tester, '确定');
    expect(find.text('已选 2 个书源'), findsOneWidget);

    engine.failing = '丙站';
    await tester.enterText(find.byType(TextField), '关键词');
    await tap(tester, '搜索');
    expect(engine.calls, unorderedEquals([('甲站', '关键词', 1), ('丙站', '关键词', 1)]));
    expect(find.byType(OnlineResultTile), findsOneWidget);
    engine.calls.clear();
    await tap(tester, '加载更多');
    expect(engine.calls, [('甲站', '关键词', 2)]);
    engine.failing = null;
    await tap(tester, '重试');
    expect(engine.calls.last, ('丙站', '关键词', 1));
    expect(find.byType(OnlineResultTile), findsNWidgets(2));

    // Apply to the last submitted search. The text currently being edited is private until submitted.
    await tester.enterText(find.byType(TextField), '未提交');
    await tap(tester, '已选 2 个书源');
    await tap(tester, '全部书源');
    engine.calls.clear();
    await tap(tester, '确定');
    expect(
      engine.calls,
      unorderedEquals([('甲站', '关键词', 1), ('乙站', '关键词', 1), ('丙站', '关键词', 1)]),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '未提交',
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('自选书源停用后不会悄悄切到全部', (tester) async {
    await openSearch(tester);
    await tap(tester, '全部书源');
    await tap(tester, '全部书源');
    await tap(tester, '甲站');
    await tap(tester, '确定');
    await tester.enterText(find.byType(TextField), '书');
    await tap(tester, '搜索');
    expect(engine.calls.single, ('甲站', '书', 1));
    await tester.runAsync(() => library.setEnabled(firstId, false));
    await tester.pumpAndSettle();
    await tap(tester, '搜索');
    expect(find.byType(OnlineResultTile), findsNothing);
    expect(find.text('所选书源已停用或不支持搜索'), findsOneWidget);
    expect(engine.calls.length, 1);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('搜索中更换范围，迟到的旧结果不会覆盖新书单', (tester) async {
    await openSearch(tester);
    final pending = engine.hold = Completer<void>();
    await tester.enterText(find.byType(TextField), '旧书');
    await tap(tester, '搜索');
    expect(engine.calls.length, 3);
    await tap(tester, '全部书源');
    await tap(tester, '全部书源');
    await tap(tester, '丙站');
    engine.hold = null;
    await tap(tester, '确定');
    expect(engine.calls.last, ('丙站', '旧书', 1));
    pending.complete();
    await tester.pumpAndSettle();
    final result = tester.widget<OnlineResultTile>(
      find.byType(OnlineResultTile),
    );
    expect(result.group.single.title, '丙站书目');
    expect(find.text('重试'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}

import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/data/providers/app_providers.dart';
import 'package:inkbox/features/online/online_cached_cover.dart';
import 'package:inkbox/features/online/online_detail.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_pages.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/online_sources.dart';

void main() {
  testWidgets('在线长按面板保留来源操作，目录跳过卷标题并禁止打开锁章', (tester) async {
    final db = AppDatabase.inMemory();
    final library = OnlineLibrary(
      db,
      SourceImporter(OnlineFixtureTransport()),
      {},
    );
    const cover = 'https://legado.example/cover.jpg';
    late int resultSourceId;
    final id = await tester.runAsync(() async {
      final preview = await library.importer.preview(
        legadoFixture,
        SearchCancellation(),
      );
      await library.importSources(preview.sources);
      final source = (await library.sources()).single;
      resultSourceId = source.id;
      final second = await library.importer.preview(
        legadoFixture.replaceAll('legado.example', 'edition.example'),
        SearchCancellation(),
      );
      await library.importSources(second.sources);
      final alternate = (await library.sources()).firstWhere(
        (s) => s.id != source.id,
      );
      final id = await library.open([
        SourceBook(source.id, '/work', '烟雨集', author: '林'),
        SourceBook(alternate.id, '/other', '烟雨集', author: '林', cover: cover),
      ], addToShelf: true);
      final edition = (await library.editionsFor(id))
          .firstWhere((e) => e.sourceId == source.id);
      final chapters = [
        const SourceChapter('vol', '上卷', 0, volume: true),
        const SourceChapter('one', '第一章', 1),
        const SourceChapter('two', '第二章', 2, locked: true),
        const SourceChapter('three', '第三章', 3),
      ];
      await db
          .into(db.onlineCatalogs)
          .insert(
            OnlineCatalogsCompanion.insert(
              editionId: edition.id,
              revision: source.revision,
              chapters: jsonEncode(
                chapters.map((chapter) => chapter.toJson()).toList(),
              ),
            ),
          );
      return id;
    });
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Scaffold(body: OnlineShelfPage()),
        ),
        GoRoute(
          path: '/online/book/:id',
          builder: (_, _) => OnlineDetailPage(workId: id!),
        ),
        GoRoute(
          path: '/results',
          builder: (_, _) => Scaffold(
            body: OnlineResultTile(
              group: [SourceBook(resultSourceId, '/work', '烟雨集', author: '林')],
              kind: SourceEngineKind.legado,
            ),
          ),
        ),
        GoRoute(
          path: '/reader/online/:id',
          builder: (_, state) => Scaffold(
            body: Text('chapter=${state.uri.queryParameters['chapter']}'),
          ),
        ),
      ],
    );
    addTearDown(() async {
      router.dispose();
      library.dispose();
      await db.close();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          onlineLibraryProvider.overrideWithValue(library),
          appDatabaseProvider.overrideWithValue(db),
        ],
        child: MaterialApp.router(
          locale: const Locale('zh'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<OnlineCachedCover>(find.byType(OnlineCachedCover)).url,
      cover,
    );
    await tester.tap(find.text('烟雨集'));
    await tester.pumpAndSettle();
    expect(find.text('chapter=null'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    await tester.longPress(find.text('烟雨集'));
    await tester.pumpAndSettle();
    expect(find.text('缓存书籍'), findsOneWidget);
    expect(find.text('换源'), findsOneWidget);
    expect(find.text('移架'), findsNothing);
    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OnlineCachedCover>(find.byType(OnlineCachedCover)).url,
      cover,
    );
    // A failed manual refresh must not erase the locally saved catalog.
    await tester.tap(find.byType(PopupMenuButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刷新目录'));
    await tester.pumpAndSettle();
    expect(find.text('章节目录 (3)'), findsOneWidget);
    final catalog = find.text('章节目录 (3)');
    final cacheCenter = tester.getCenter(find.text('缓存书籍'));
    final catalogCenter = tester.getCenter(catalog);
    expect(catalogCenter.dy, closeTo(cacheCenter.dy, 2));
    expect(catalogCenter.dx, greaterThan(cacheCenter.dx));
    expect(tester.getCenter(find.text('开始阅读')).dy, lessThan(catalogCenter.dy));
    await tester.tap(catalog);
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签'));
    await tester.pumpAndSettle();
    expect(find.text('这本书还没有书签'), findsOneWidget);
    await tester.tap(find.text('笔记'));
    await tester.pumpAndSettle();
    expect(find.text('这本书还没有划线或笔记'), findsOneWidget);
    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上卷'));
    await tester.tap(find.text('第二章'));
    expect(find.text('第三章'), findsOneWidget);
    await tester.tap(find.text('第三章'));
    await tester.pumpAndSettle();
    expect(find.text('chapter=2'), findsOneWidget);
    router.go('/results');
    await tester.pumpAndSettle();
    await tester.tap(find.text('烟雨集').last);
    await tester.pumpAndSettle();
    expect(find.byType(OnlineDetailPage), findsOneWidget);
    expect(find.text('chapter=null'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });
}

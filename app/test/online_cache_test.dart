import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_cache_page.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_reader.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/online_sources.dart';

class _Engine implements SourceEngine {
  var active = 0, peak = 0;
  final calls = <String>[];
  final failures = <String, SourceException>{};
  final replacementBodies = <String, String>{};
  SourceException? catalogFailure;
  Future<void> Function()? pause;
  Future<void> _visit(String key) async {
    calls.add(key);
    active++;
    if (active > peak) peak = active;
    try {
      await (pause?.call() ??
          Future<void>.delayed(const Duration(milliseconds: 8)));
    } finally {
      active--;
    }
  }

  @override
  Future<List<SourceBook>> search(
    OnlineSource source,
    String key,
    int page,
    SearchCancellation cancel,
  ) async {
    await _visit(source.identity);
    cancel.check();
    return [SourceBook(source.id, '/work', 'An offline book')];
  }

  @override
  Future<SourceBook> detail(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async => book;
  @override
  Future<List<SourceChapter>> toc(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async {
    if (catalogFailure case final failure?) throw failure;
    return List.generate(
      6,
      (i) => SourceChapter('ch$i', 'Chapter $i', i, locked: i == 5),
    );
  }
  @override
  Future<String> content(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  ) async {
    await _visit(chapter.id);
    cancel.check();
    if (failures[chapter.id] case final failure?) throw failure;
    if (replacementBodies[chapter.id] case final body?) return body;
    return '正文 · ${chapter.title}';
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<OnlineSource> _add(AppDatabase db, String name) async {
  final id = await db
      .into(db.onlineSources)
      .insert(
        OnlineSourcesCompanion.insert(
          engine: 'legado',
          identity: name,
          name: name,
          sourceUrl: 'https://example.com',
          sourceGroup: '',
          original: '{}',
          enabled: true,
          discoverEnabled: true,
          searchable: true,
          discoverable: true,
        ),
      );
  return (db.select(
    db.onlineSources,
  )..where((t) => t.id.equals(id))).getSingle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  late OnlineLibrary lib;
  late OnlineFixtureTransport transport;
  late _Engine engine;
  late OnlineSource source;
  late OnlineEdition edition;
  setUp(() async {
    db = AppDatabase.inMemory();
    transport = OnlineFixtureTransport();
    engine = _Engine();
    lib = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: engine,
    });
    source = await _add(db, 'first');
    final work = await lib.open([
      SourceBook(source.id, 'book', '离线阅读'),
    ], addToShelf: true);
    edition = (await lib.editionsFor(work)).single;
  });
  tearDown(() async {
    lib.dispose();
    await db.close();
  });

  test('real cover bytes are validated, isolated by source and revision, and available offline', () async {
    final url = Uri.parse('https://example.com/covers/one.png');
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2z8AAAAASUVORK5CYII=',
    );
    transport.overrides['$url'] = SourceResponse(url, '', bytes: bytes);
    final covers = await Future.wait(
      List.generate(4, (_) => lib.coverImage(source, '/covers/one.png')),
    );
    expect(covers, everyElement(bytes));
    expect(transport.sentRequests.single.binary, true);
    expect(transport.sentRequests.single.source?.id, source.id);
    transport.offline = true;
    expect(await lib.coverImage(source, '$url'), bytes);
    await expectLater(
      lib.coverImage(source.copyWith(revision: 2), '$url'),
      throwsA(isA<SourceException>()),
    );
    expect((await lib.watchCacheUsage().first).images, bytes.length);
    await lib.clearImages();
    expect((await lib.watchCacheUsage().first).images, 0);
    await expectLater(
      lib.coverImage(source, '$url'),
      throwsA(isA<SourceException>()),
    );
    transport.offline = false;
    transport.overrides['$url'] = SourceResponse(
      url,
      '',
      bytes: utf8.encode('<html>sign in</html>'),
    );
    await expectLater(lib.coverImage(source, '$url'), throwsA(anything));
    expect((await lib.watchCacheUsage().first).images, 0);
  });

  test('search and whole-book caching use persisted worker limits and skip paid chapters', () async {
    await lib.saveSourceOptions(
      defaultSourceOptions.copyWith(searchThreads: 2, cacheThreads: 2),
    );
    for (final name in ['two', 'three', 'four', 'five']) {
      await _add(db, name);
    }
    final found = <SourceSearchResult>[];
    await lib.search(
      await lib.sources(),
      'query',
      1,
      SearchCancellation(),
      found.add,
    );
    expect((found.length, engine.peak), (5, 2));
    engine.peak = 0;
    final progress = <DownloadProgress>[];
    await lib.downloadBook(edition.id, SearchCancellation(), progress.add);
    expect(engine.peak, 2);
    expect(engine.calls, isNot(contains('ch5')));
    expect(progress.last, (completed: 5, total: 5));
    final cached = await lib.cachedChapters(edition, source);
    expect(cached, hasLength(5));
    engine.calls.clear();
    await lib.downloadBook(edition.id, SearchCancellation(), progress.add);
    expect(engine.calls, isEmpty);
    final toc = await lib.cachedCatalog(edition, source);
    await lib.saveProgress(
      edition.workId,
      edition.id,
      source,
      toc![2],
      2,
      5,
      .5,
    );
    final usage = await lib.watchCacheUsage().first;
    final chapters = await db.select(db.onlineCachedChapters).get();
    final catalog = await db.select(db.onlineCatalogs).getSingle();
    expect(
      usage.books,
      utf8.encode(catalog.chapters).length +
          chapters.fold<int>(0, (n, ch) => n + utf8.encode(ch.content).length),
    );
    await lib.clearBooks(editionId: edition.id);
    expect((await lib.watchCacheUsage().first).books, 0);
    final work = await lib.workById(edition.workId);
    expect((work.onShelf, work.charOffset, work.progress), (true, 5, .5));
    expect((await lib.sourceOptions()).searchThreads, 2);
  });

  test('a malformed chapter does not interrupt caching and retry skips saved chapters', () async {
    await lib.saveSourceOptions(defaultSourceOptions.copyWith(cacheThreads: 1));
    engine.failures['ch1'] = const SourceException(
      SourceErrorKind.invalid,
      'Fixture cannot parse chapter',
    );
    final progress = <DownloadProgress>[];
    await expectLater(
      lib.downloadBook(edition.id, SearchCancellation(), progress.add),
      throwsA(
        isA<DownloadPartialFailure>()
            .having((error) => error.completed, 'completed', 4)
            .having((error) => error.total, 'total', 5)
            .having((error) => error.failed, 'failed', 1),
      ),
    );
    expect(engine.calls, ['ch0', 'ch1', 'ch2', 'ch3', 'ch4']);
    expect(progress.last, (completed: 4, total: 5));
    expect(await lib.cachedChapters(edition, source), hasLength(4));

    engine.failures.clear();
    engine.calls.clear();
    await lib.downloadBook(edition.id, SearchCancellation(), progress.add);
    expect(engine.calls, ['ch1']);
    expect(progress.last, (completed: 5, total: 5));
  });

  test('a network failure stops the remaining download queue', () async {
    await lib.saveSourceOptions(defaultSourceOptions.copyWith(cacheThreads: 1));
    engine.failures['ch1'] = const SourceException(
      SourceErrorKind.network,
      'Fixture network unavailable',
    );
    await expectLater(
      lib.downloadBook(edition.id, SearchCancellation(), (_) {}),
      throwsA(isA<SourceException>().having(
        (error) => error.kind,
        'kind',
        SourceErrorKind.network,
      )),
    );
    expect(engine.calls, ['ch0', 'ch1']);
    expect(await lib.cachedChapters(edition, source), hasLength(1));
  });

  test('clearing a running download prevents late writes and leaves other editions intact', () async {
    final other = await lib.open([SourceBook(source.id, 'other', 'Other')]);
    final otherEdition = (await lib.editionsFor(other)).single;
    await lib.downloadBook(otherEdition.id, SearchCancellation(), (_) {});
    final started = Completer<void>();
    final release = Completer<void>();
    engine.pause = () {
      if (!started.isCompleted) started.complete();
      return release.future;
    };
    final job = lib.downloadBook(edition.id, SearchCancellation(), (_) {});
    final finished = expectLater(job, throwsA(isA<SourceException>()));
    await started.future;
    await lib.clearBooks(editionId: edition.id);
    release.complete();
    await finished;
    expect(await lib.cachedChapters(edition, source), isEmpty);
    expect(await lib.cachedCatalog(edition, source), isNull);
    expect(await lib.cachedChapters(otherEdition, source), hasLength(5));
  });

  test('reader refresh retains offline copy until a valid replacement arrives', () async {
    final reader = OnlineReaderSession(lib, edition.workId);
    addTearDown(reader.dispose);
    final initial = await reader.initialize();
    final chapter = initial.toc.chapters.first;
    final saved = await reader.content(chapter);
    const offline = SourceException(SourceErrorKind.network, 'Offline fixture');
    engine.failures[chapter.href] = offline;
    engine.catalogFailure = offline;
    await expectLater(reader.refreshChapter(0), throwsA(same(offline)));
    await expectLater(reader.refreshCatalog(), throwsA(same(offline)));

    final reopened = OnlineReaderSession(lib, edition.workId);
    addTearDown(reopened.dispose);
    final model = await reopened.initialize();
    expect(model.toc.chapters.length, initial.toc.chapters.length);
    expect((await reopened.content(model.toc.chapters.first)).text, saved.text);

    engine.failures.clear();
    engine.catalogFailure = null;
    engine.replacementBodies[chapter.href] = ' ';
    await expectLater(reader.refreshChapter(0), throwsA(isA<SourceException>()));
    expect((await reopened.content(chapter)).text, saved.text);

    engine.replacementBodies[chapter.href] = 'Updated chapter body';
    await reader.refreshChapter(0);
    expect((await reopened.content(chapter)).text, 'Updated chapter body');
  });

  test('reader honors zero ahead, while foreground reading and cached neighbors remain available', () async {
    await lib.saveSourceOptions(defaultSourceOptions.copyWith(prefetch: 0));
    final reader = OnlineReaderSession(lib, edition.workId);
    final model = await reader.initialize();
    final chapters = model.toc.chapters;
    await reader.content(chapters[0]);
    await expectLater(
      reader.content(chapters[1], prefetch: true),
      throwsA(isA<SourceException>()),
    );
    expect(engine.calls, ['ch0']);
    await reader.content(chapters[1]);
    await reader.content(chapters[0], prefetch: true);
    expect(engine.calls, ['ch0', 'ch1']);
    reader.dispose();
  });

  test(
    'turning to a paginated neighbor advances the configured prefetch window',
    () async {
      await lib.saveSourceOptions(defaultSourceOptions.copyWith(prefetch: 1));
      final reader = OnlineReaderSession(lib, edition.workId);
      final chapters = (await reader.initialize()).toc.chapters;
      await reader.content(chapters[0]);
      await reader.content(chapters[1], prefetch: true);
      await reader.saveProgress(chapters[1], 0, .3);
      await reader.content(chapters[2], prefetch: true);
      expect(engine.calls, ['ch0', 'ch1', 'ch2']);
      reader.dispose();
    },
  );

  test('Legado binary covers honor source options and isolate account headers on CDNs', () async {
    lib = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: LegadoEngine(
        transport,
        AndroidSourceScriptRuntime(),
      ),
    });
    final configured = source.copyWith(
      original: jsonEncode({
        'header': jsonEncode({'Cookie': 'private=1', 'User-Agent': 'Reader'}),
      }),
    );
    final uri = Uri.parse('https://cdn.example.com/cover.png');
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+X2z8AAAAASUVORK5CYII=',
    );
    transport.overrides['$uri'] = SourceResponse(uri, '', bytes: bytes);
    expect(
      await lib.coverImage(
        configured,
        '$uri,{"headers":{"Referer":"https://example.com/book"}}',
      ),
      bytes,
    );
    final headers = transport.sentRequests.single.headers;
    expect(headers['referer'], 'https://example.com/book');
    expect(headers['user-agent'], 'Reader');
    expect(headers.containsKey('cookie'), isFalse);
    expect(transport.sentRequests.single.binary, true);
  });

  testWidgets(
    'a whole-book download keeps running after dismissing the sheet and can be cancelled on return',
    (tester) async {
      final release = Completer<void>();
      engine.pause = () => release.future;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [onlineLibraryProvider.overrideWithValue(lib)],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: InkBoxTheme.light(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showOnlineBookCache(context, editionId: edition.id),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('缓存全部可读章节'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('取消'), findsOneWidget);
      await tester.tap(find.text('取消'));
      release.complete();
      await tester.pumpAndSettle();
      expect(find.text('缓存已停止，已下载章节可离线阅读。'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  testWidgets('cache sheet shows partial results and retries missing chapters', (
    tester,
  ) async {
    engine.failures['ch1'] = const SourceException(
      SourceErrorKind.invalid,
      'Fixture cannot parse chapter',
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineLibraryProvider.overrideWithValue(lib)],
        child: MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showOnlineBookCache(context, editionId: edition.id),
                child: const Text('Open cache'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open cache'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download available chapters'));
    await tester.pumpAndSettle();
    expect(find.text('Saved 4 of 5 chapters. Could not cache 1.'), findsOneWidget);

    engine.failures.clear();
    engine.calls.clear();
    await tester.tap(find.text('Retry missing chapters'));
    await tester.pumpAndSettle();
    expect(find.text('All available chapters are cached.'), findsOneWidget);
    expect(engine.calls, ['ch1']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets(
    'cache cards expose their actual counts and clear only the chosen category',
    (tester) async {
      await tester.runAsync(
        () => lib.downloadBook(edition.id, SearchCancellation(), (_) {}),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [onlineLibraryProvider.overrideWithValue(lib)],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: InkBoxTheme.light(),
            home: const OnlineCachePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0 张封面'), findsOneWidget);
      expect(find.text('1 个目录'), findsOneWidget);
      expect(find.text('已缓存书籍'), findsOneWidget);
      await tester.tap(find.text('书本缓存'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '清空'));
      await tester.pumpAndSettle();
      expect(find.text('0 个目录'), findsOneWidget);
      expect(find.text('已缓存书籍'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(Duration.zero);
    },
  );

  test('schema 6 upgrades with original offline content and settings survive relaunch', () async {
    final dir = await Directory.systemTemp.createTemp('inkbox-v6-cache');
    final file = File('${dir.path}/db.sqlite');
    var legacy = AppDatabase(NativeDatabase(file));
    try {
      final saved = await _add(legacy, 'preserved');
      final store = OnlineLibrary(legacy, SourceImporter(transport), {
        SourceEngineKind.legado: engine,
      });
      final work = await store.open([SourceBook(saved.id, 'legacy', 'Legacy')]);
      final edition = (await store.editionsFor(work)).single;
      await store.downloadBook(edition.id, SearchCancellation(), (_) {});
      store.dispose();
      await legacy.customStatement('DROP TABLE online_cached_images');
      await legacy.customStatement('DROP TABLE online_source_settings');
      await legacy.customStatement('PRAGMA user_version = 6');
      await legacy.close();
      legacy = AppDatabase(NativeDatabase(file));
      final reopened = OnlineLibrary(legacy, SourceImporter(transport), {});
      expect(await reopened.cachedChapters(edition, saved), hasLength(5));
      expect(await reopened.sourceOptions(), defaultSourceOptions);
      final options = defaultSourceOptions.copyWith(
        prefetch: 7,
        cacheThreads: 3,
        searchThreads: 6,
      );
      await reopened.saveSourceOptions(options);
      reopened.dispose();
      await legacy.close();
      legacy = AppDatabase(NativeDatabase(file));
      expect(
        await legacy.select(legacy.onlineSourceSettings).getSingle(),
        options,
      );
    } finally {
      await legacy.close();
      await dir.delete(recursive: true);
    }
  });
}

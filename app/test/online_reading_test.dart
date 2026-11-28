import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_reader.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';

import 'fixtures/online_sources.dart';

class _StubScript implements SourceScriptRuntime {
  @override
  bool get available => false;

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async {
    throw const SourceException(
      SourceErrorKind.unsupported,
      'No fixture JavaScript',
    );
  }
}

OnlineLibrary _library(AppDatabase db, OnlineFixtureTransport transport) =>
    OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: LegadoEngine(transport, _StubScript()),
      SourceEngineKind.qingyue: QingyueEngine(
        _StubScript(),
        QingyueBridge(transport),
      ),
    });

Future<OnlineSource> _add(OnlineLibrary library, String raw) async {
  final preview = await library.importer.preview(raw, SearchCancellation());
  expect(preview.issues, isEmpty);
  await library.importSources(preview.sources);
  final draft = preview.sources.single;
  return (await library.sources()).singleWhere(
    (source) =>
        source.identity == draft.identity && source.engine == draft.engine.name,
  );
}

void main() {
  late AppDatabase db;
  late OnlineFixtureTransport transport;
  late OnlineLibrary library;

  setUp(() {
    db = AppDatabase.inMemory();
    transport = OnlineFixtureTransport();
    library = _library(db, transport);
  });

  tearDown(() async {
    library.dispose();
    await db.close();
  });

  test('legacy schema 4 keeps books when online tables are added', () async {
    final dir = await Directory.systemTemp.createTemp('inkbox_online_v4_');
    final file = File('${dir.path}/data.sqlite');
    var legacy = AppDatabase(NativeDatabase(file));
    try {
      await legacy
          .into(legacy.books)
          .insert(
            BooksCompanion.insert(
              contentHash: 'existing',
              title: 'Local book',
              format: 'TXT',
              filePath: 'fixture.txt',
              addedAtMs: 1,
              lastReadAtMs: 2,
            ),
          );
      for (final table in const [
        'online_cached_chapters',
        'online_catalogs',
        'online_editions',
        'online_works',
        'online_sources',
      ]) {
        await legacy.customStatement('DROP TABLE $table');
      }
      await legacy.customStatement('PRAGMA user_version = 4');
      await legacy.close();
      legacy = AppDatabase(NativeDatabase(file));
      expect(
        (await legacy.select(legacy.books).get()).single.title,
        'Local book',
      );
      expect(await legacy.select(legacy.onlineSources).get(), isEmpty);
      expect(await legacy.select(legacy.onlineCachedChapters).get(), isEmpty);
    } finally {
      await legacy.close();
      await dir.delete(recursive: true);
    }
  });

  test('preview is metadata-only, one-click and relative HTML imports preserve origin', () async {
    final url = Uri.parse('https://index.example/sources/all.json?channel=1');
    final htmlUri = Uri.parse(
      'https://index.example/sources/native/source.html',
    );
    final raw = jsonDecode(qingyueIndex(html: 'native/source.html')) as List;
    transport.overrides[url.toString()] = SourceResponse(
      url,
      jsonEncode([...raw, 42]),
    );
    transport.overrides[htmlUri.toString()] = SourceResponse(
      htmlUri,
      qingyueHtml,
    );
    final link =
        'yuedu://booksource/importonline?src=${Uri.encodeComponent(url.toString())}';
    final preview = await library.importer.preview(link, SearchCancellation());
    expect(preview.issues, hasLength(2));
    expect(preview.sources.single.engine, SourceEngineKind.qingyue);
    expect(preview.sources.single.scriptHtml, qingyueHtml);
    expect(
      (jsonDecode(preview.sources.single.original) as Map)['additional'],
      'retained',
    );
    expect(transport.requests, [url, htmlUri]);
    expect(await library.sources(), isEmpty);
    await library.importSources(preview.sources);
    final direct = await library.importer.preview(
      qingyueHtml,
      SearchCancellation(),
    );
    expect(
      direct.sources.single.identity,
      isNot(preview.sources.single.identity),
    );
  });

  test('source update is transactional, idempotent and retains local toggles and editions', () async {
    final original = await _add(library, legadoFixture);
    final sibling = await _add(library, qingyueIndex(url: original.sourceUrl));
    expect(sibling.id, isNot(original.id));
    await library.setEnabled(original.id, false);
    await library.setDiscovery(original.id, false);
    final book = SourceBook(
      original.id,
      'https://legado.example/books/alpha',
      'Alpha',
    );
    final id = await library.open([book], addToShelf: true);
    expect(await library.open([book], addToShelf: true), id);
    expect((await library.watchShelf().first).single.work.id, id);
    expect((await _add(library, legadoFixture)).revision, original.revision);
    final after = await _add(
      library,
      legadoFixture.replaceFirst('Fixture Legado', 'Updated'),
    );
    expect(after.id, original.id);
    expect(after.revision, original.revision + 1);
    expect(after.enabled, isFalse);
    expect(after.discoverEnabled, isFalse);
    expect(after.health, isNull);
    expect((await library.editionsFor(id)).single.sourceId, original.id);
  });

  test('Legado resolves redirects, parses TOC and content pagination, and reads offline', () async {
    final source = await _add(library, legadoFixture);
    final engine = library.engine(source);
    final cancel = SearchCancellation();
    final redirected = Uri.parse('https://legado.example/search');
    final search = Uri.parse('https://legado.example/search?q=Alpha&p=1');
    transport.overrides[search.toString()] = SourceResponse(
      redirected,
      '<article><h2>[New] Alpha</h2><i class="author">Reader</i><a href="books/alpha">Alpha</a></article>',
    );
    final book = (await engine.search(source, 'Alpha', 1, cancel)).single;
    expect(book.title, 'Alpha');
    expect(await engine.search(source, 'Alpha', 2, cancel), isEmpty);
    final discovery = (await engine.discoverEntries(source, cancel)).single;
    expect(
      await engine.discoverBooks(source, discovery, 1, cancel),
      hasLength(1),
    );
    final work = await library.open([book], addToShelf: true);
    final session = OnlineReaderSession(library, work);
    final first = await session.initialize();
    expect(first.toc.chapters.map((chapter) => chapter.title), [
      'Chapter One',
      'Chapter Two',
    ]);
    final chapter = await session.content(first.toc.chapters.first);
    expect(chapter.text, 'Legado chapter first.\n\nLegado chapter second.');
    expect(
      transport.requests.map((uri) => uri.path),
      isNot(contains('/text/two')),
    );
    await session.saveProgress(first.toc.chapters.first, 7, .2);
    session.dispose();
    await library.setEnabled(source.id, false);
    transport.offline = true;
    final offline = OnlineReaderSession(library, work);
    final resume = await offline.initialize();
    expect(resume.book.currentCharOffset, 7);
    expect(
      (await offline.content(resume.toc.chapters.first)).text,
      chapter.text,
    );
    expect(offline.cachedCount, 1);
    final requestsBeforePrefetch = transport.requests.length;
    await expectLater(
      offline.content(resume.toc.chapters.last, prefetch: true),
      throwsA(
        isA<SourceException>().having(
          (error) => error.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect(transport.requests.length, requestsBeforePrefetch);
    await expectLater(
      offline.content(resume.toc.chapters.last),
      throwsA(isA<SourceException>()),
    );
    offline.dispose();
  });

  test('aggregate search keeps successful results and never posts a cancelled batch', () async {
    final original = await _add(library, legadoFixture);
    final qingyue = await _add(library, qingyueIndex());
    final results = <SourceSearchResult>[];
    await library.search(
      [original, qingyue],
      'Alpha',
      1,
      SearchCancellation(),
      results.add,
    );
    expect(
      results.singleWhere((row) => row.source.id == original.id).books,
      hasLength(1),
    );
    expect(
      results.singleWhere((row) => row.source.id == qingyue.id).error?.kind,
      SourceErrorKind.unsupported,
    );
    final cancelled = SearchCancellation()..cancel();
    await library.search(
      [original],
      'Alpha',
      1,
      cancelled,
      (_) => fail('Cancelled result delivered'),
    );
    final started = Completer<void>();
    final release = Completer<void>();
    transport.pauses['https://legado.example/search?q=Alpha&p=1'] = () {
      started.complete();
      return release.future;
    };
    final inFlight = SearchCancellation();
    final pending = library.search(
      [original],
      'Alpha',
      1,
      inFlight,
      (_) => fail('Stale result delivered'),
    );
    await started.future;
    inFlight.cancel();
    release.complete();
    await pending;
  });

  test('Qingyue bridge state is source and revision scoped', () async {
    final first = await _add(library, qingyueIndex());
    final second = await _add(
      library,
      qingyueIndex(url: 'https://other.example'),
    );
    final bridge = QingyueBridge(transport);
    final cancel = SearchCancellation();
    final one = bridge.handler(first, cancel);
    final two = bridge.handler(second, cancel);
    await one('CookieJar', [true]);
    await one('cache.set', ['shared', 'first']);
    await one('cookie.setcookie', [
      'https://qingyue.example',
      'session',
      'one',
    ]);
    expect(await one('cookie.get', ['https://qingyue.example']), 'session=one');
    expect(await two('cookie.get', ['https://qingyue.example']), '');
    expect(await two('cache.get', ['shared']), isNull);
    final response = await one('http', [
      'get',
      'https://qingyue.example/search?q=Alpha&p=1',
      '',
      '{}',
      true,
      '',
    ]) as Map;
    expect(
      utf8.decode(base64Decode(response['body'] as String)),
      response['data'],
    );
    expect(response['statusCode'], 200);
    await expectLater(
      one('openurl', ['file:///data']),
      throwsA(isA<SourceException>()),
    );
    final updated = await _add(
      library,
      qingyueIndex(html: '$qingyueHtml<!-- revision -->'),
    );
    expect(
      await bridge.handler(updated, cancel)('cache.get', ['shared']),
      isNull,
    );
  });

  test(
    'public transport rejects LAN and loopback addresses before sending',
    () async {
      final http = PublicSourceTransport();
      await expectLater(
        http.request(
          SourceRequest(Uri.parse('http://127.0.0.1/')),
          SearchCancellation(),
        ),
        throwsA(isA<SourceException>()),
      );
      await expectLater(
        http.request(
          SourceRequest(Uri.parse('http://169.254.169.254/')),
          SearchCancellation(),
        ),
        throwsA(isA<SourceException>()),
      );
      expect(
        () => publicSourceUri('file:///file'),
        throwsA(isA<SourceException>()),
      );
    },
  );

  test('source switching verifies content, preserves matching bookmarks, and rolls back failures', () async {
    final original = await _add(library, legadoFixture);
    final other = await _add(
      library,
      legadoFixture.replaceFirst(
        '"https://legado.example"',
        '"https://legado.example?mirror=1"',
      ),
    );
    final cancel = SearchCancellation();
    final first =
        (await library.engine(original).search(original, 'Alpha', 1, cancel))
            .single;
    final second =
        (await library.engine(other).search(other, 'Alpha', 1, cancel)).single;
    final id = await library.open([first, second], addToShelf: true);
    final reader = OnlineReaderSession(library, id);
    final session = await reader.initialize();
    final initialContent = await reader.content(session.toc.chapters.first);
    await reader.saveProgress(session.toc.chapters.first, 6, .1);
    await db.upsertAnnotation(
      AnnotationsCompanion.insert(
        uuid: 'first-bookmark',
        contentHash: session.book.contentHash,
        mediaKind: 'online',
        kind: 'bookmark',
        locator: 'ch:0;off:6',
        excerpt: const Value('source text'),
        updatedAtMs: 10,
      ),
    );

    final initialWork = await library.workById(id);
    final newEdition = (await library.editionsFor(id))
        .singleWhere((edition) => edition.sourceId == other.id);
    final chapters = await library.catalog(newEdition, other, cancel);
    expect(await library.cachedChapters(newEdition, other), isEmpty);
    final index = (await library.alignedIndex(
      initialWork,
      newEdition,
      chapters,
    ))!;
    transport.offline = true;
    await expectLater(
      library.switchSource(
        initialWork,
        newEdition,
        other,
        chapters,
        index,
        cancel,
      ),
      throwsA(isA<SourceException>()),
    );
    expect(await library.workById(id), initialWork);
    transport.offline = false;
    await library.switchSource(
      initialWork,
      newEdition,
      other,
      chapters,
      index,
      cancel,
    );
    await reader.saveProgress(session.toc.chapters.first, 0, 0);
    reader.dispose();
    transport.offline = true;
    final next = OnlineReaderSession(library, id);
    final active = await next.initialize();
    expect(active.book.currentCharOffset, 6);
    expect(
      (await next.content(active.toc.chapters.first)).text,
      initialContent.text,
    );
    expect(
      (await db.getAnnotationsFor(active.book.contentHash)).single.locator,
      'ch:0;off:6',
    );
    expect(await db.getAnnotationsFor(session.book.contentHash), hasLength(1));
    expect(await db.getAllAnnotations(includeOnline: false), isEmpty);
    next.dispose();
  });

  test(
    'Legado evaluates JSONPath responses and explicit legacy encoding',
    () async {
      final base =
          (jsonDecode(legadoFixture) as List).single as Map<String, dynamic>;
      base['ruleSearch'] = {
        'bookList': r'@json:$.items[*]',
        'name': r'@json:$.title',
        'author': 'by',
        'bookUrl': 'url',
      };
      final url = Uri.parse('https://legado.example/search?q=Alpha&p=1');
      transport.overrides[url.toString()] = SourceResponse(
        url,
        jsonEncode({
          'items': [
            {'title': 'Alpha', 'by': 'Reader', 'url': '/books/alpha'},
          ],
        }),
      );
      final source = await _add(library, jsonEncode(base));
      final book =
          (await library
                  .engine(source)
                  .search(source, 'Alpha', 1, SearchCancellation()))
              .single;
      expect(
        (book.title, book.author, book.nativeId),
        ('Alpha', 'Reader', 'https://legado.example/books/alpha'),
      );
      expect(decodeSourceText([0xc4, 0xe3, 0xba, 0xc3], charset: 'gbk'), '你好');
    },
  );
}

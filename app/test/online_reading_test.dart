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

class _BookListScript extends _StubScript {
  String result = '[]';

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async {
    await bridge!('http', [
      'get',
      'https://qingyue.example/search',
      '',
      '{}',
      true,
      '',
    ]);
    return result;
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

  test('plain HTTPS and encoded one-click links keep the original file query', () async {
    final uri = Uri.parse('https://files.example/download?channel=a%2Bb&part=one%2Ftwo');
    transport.overrides[uri.toString()] = SourceResponse(uri, qingyueIndex());
    for (final input in [
      '  $uri\n',
      'qread://import/auto?src=${Uri.encodeComponent(uri.toString())}',
      'inkbox://sources/import?src=${Uri.encodeComponent(uri.toString())}',
    ]) {
      final preview = await library.importer.preview(input, SearchCancellation());
      expect(preview.issues, isEmpty);
      expect(preview.sources.single.engine, SourceEngineKind.qingyue);
      expect(transport.requests.last, uri);
    }
    await expectLater(
      library.importer.preview('yuedu://booksource/importonline?src=', SearchCancellation()),
      throwsA(isA<SourceAddressException>()),
    );
  });

test('a pasted Reader R book-source link preserves its encoded target', () async {
    final uri = Uri.parse('https://files.example/read?name=a%2Bb');
    transport.overrides[uri.toString()] = SourceResponse(uri, legadoFixture);
    final prefix = 'legado://import/bookSource?src=';
    final target = Uri.encodeComponent(uri.toString());
    final preview = await library.importer.preview(
      '$prefix$target',
      SearchCancellation(),
    );
    expect(preview.sources.single.engine, SourceEngineKind.legado);
    expect(preview.issues, isEmpty);
    expect(transport.requests.single, uri);
    await expectLater(
      library.importer.preview('$prefix$target&src=$target', SearchCancellation()),
      throwsA(isA<SourceAddressException>()),
    );
    expect(transport.requests, [uri]);
  });

  test('health check distinguishes empty output from a network failure', () async {
    final source = await _add(library, legadoFixture);
    await library.check(source, SearchCancellation());
    expect((await library.sourceById(source.id)).health, 'ok');

    final url = Uri.parse('https://legado.example/search?q=InkBox&p=1');
    transport.overrides[url.toString()] = SourceResponse(url, '<main></main>');
    await library.check(source, SearchCancellation());
    final empty = await library.sourceById(source.id);
    expect(empty.health, 'no_results');
    expect(empty.checkedAt, isNotNull);

    transport.offline = true;
    await library.check(source, SearchCancellation());
    expect((await library.sourceById(source.id)).health, 'network');
  });

  test('cancelled source checks do not overwrite the last health state', () async {
    final source = await _add(library, legadoFixture);
    await library.check(source, SearchCancellation());
    final healthy = await library.sourceById(source.id);
    final requested = Completer<void>();
    final release = Completer<void>();
    const url = 'https://legado.example/search?q=InkBox&p=1';
    transport.pauses[url] = () {
      requested.complete();
      return release.future;
    };
    final cancel = SearchCancellation();
    final pending = library.check(source, cancel);
    await requested.future.timeout(const Duration(seconds: 2));
    cancel.cancel();
    release.complete();
    await pending;
    final after = await library.sourceById(source.id);
    expect(after.health, healthy.health);
    expect(after.checkedAt, healthy.checkedAt);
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

  test('online update checking baselines the catalog and reports only newly appended chapters', () async {
    final source = await _add(library, legadoFixture);
    final cancel = SearchCancellation();
    final books = await library.engine(source).search(source, 'Alpha', 1, cancel);
    await library.open(books, addToShelf: true);
    final entry = (await library.watchShelf().first).single;
    final baseline = await library.checkForUpdates(entry, cancel);
    expect(baseline.added, isEmpty);
    expect(baseline.chapters, hasLength(2));

    final url = Uri.parse('https://legado.example/toc/second');
    transport.overrides[url.toString()] = SourceResponse(url,
        '<li class="chapter"><a href="../text/one">Chapter One</a></li>'
        '<li class="chapter"><a href="../text/two">Chapter Two</a></li>'
        '<li class="chapter"><a href="../text/three">Chapter Three</a></li>');
    final updated = await library.checkForUpdates(entry, cancel);
    expect(updated.chapters.last.title, 'Chapter Three');
    expect(updated.added, {'https://legado.example/text/three'});
    expect((await library.checkForUpdates(entry, cancel)).added, isEmpty);
  });

  test('online catalog append detection survives removal of the former last chapter', () async {
    final source = await _add(library, legadoFixture);
    final cancel = SearchCancellation();
    final books = await library.engine(source).search(source, 'Alpha', 1, cancel);
    await library.open(books, addToShelf: true);
    final entry = (await library.watchShelf().first).single;
    await library.checkForUpdates(entry, cancel);

    final url = Uri.parse('https://legado.example/toc/second');
    transport.overrides[url.toString()] = SourceResponse(
      url,
      '<li class="chapter"><a href="../text/three">Chapter Three</a></li>',
    );
    final updated = await library.checkForUpdates(entry, cancel);
    expect(updated.chapters.map((chapter) => chapter.title), [
      'Chapter One',
      'Chapter Three',
    ]);
    expect(updated.added, {'https://legado.example/text/three'});
    expect((await library.checkForUpdates(entry, cancel)).added, isEmpty);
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
    expect(await one('device', []), Platform.operatingSystem);
    // Qingyue #240 appends this handler's result directly to its search URL.
    expect(
      await one('utf8ToGbkUrlEncoded', ['三国 A+B&']),
      '%C8%FD%B9%FA%20A%2BB%26',
    );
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

  test('Qingyue empty search and discovery distinguish site verification from no matches', () async {
    final source = await _add(library, qingyueIndex());
    final script = _BookListScript();
    final engine = QingyueEngine(script, QingyueBridge(transport));
    final cancel = SearchCancellation();
    final uri = Uri.https('qingyue.example', '/search');
    transport.overrides[uri.toString()] = SourceResponse(
      uri,
      '<title>Just a moment...</title>',
      status: 403,
      headers: const {
        'cf-mitigated': ['challenge'],
      },
    );
    final verification = throwsA(
      isA<SourceException>().having(
        (e) => e.kind,
        'kind',
        SourceErrorKind.verification,
      ),
    );
    await expectLater(engine.search(source, '三国', 1, cancel), verification);
    await expectLater(
      engine.discoverBooks(
        source,
        const SourceDiscovery('分类', '/books'),
        1,
        cancel,
      ),
      verification,
    );
    script.result = '[{"name":"Other mirror","bookUrl":"/book/1"}]';
    expect(
      (await engine.search(source, '三国', 1, cancel)).single.title,
      'Other mirror',
    );
    script.result = '[]';
    transport.overrides[uri.toString()] = SourceResponse(uri, '<main></main>');
    expect(await engine.search(source, '三国', 1, cancel), isEmpty);
  });

  test(
    'HTTPS establishes TLS before writing a source request',
    () async {
      final listener = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final firstByte = Completer<int>();
      listener.listen((socket) async {
        try {
          firstByte.complete((await socket.first).first);
        } finally {
          socket.destroy();
        }
      });
      final parent = Zone.current;
      try {
        await IOOverrides.runZoned(
          () => expectLater(
            PublicSourceTransport().request(
              SourceRequest(Uri.parse('https://1.1.1.1/source.json')),
              SearchCancellation(),
            ),
            throwsA(isA<SourceException>()),
          ),
          // Only the TCP endpoint is replaced; the production TLS handshake runs.
          socketStartConnect: (host, port, {sourceAddress, sourcePort = 0}) {
            expect((host as InternetAddress).address, '1.1.1.1');
            expect(port, 443);
            return parent.run(() => Socket.startConnect(listener.address, listener.port));
          },
        );
        expect(await firstByte.future, 0x16, reason: 'Expected a TLS handshake record before HTTP');
      } finally {
        await listener.close();
      }
    },
  );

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

  test(
    'synthetic DNS for a public name retries with a checked public A record',
    () async {
      final host = 'books.example.com';
      final endpoint = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final received = Completer<String?>();
      endpoint.listen((request) async {
        received.complete(request.headers.value(HttpHeaders.hostHeader));
        request.response.write('ok');
        await request.response.close();
      });
      final resolved = <String>[];
      final transport = PublicSourceTransport(
        lookup: (_) async => [InternetAddress('198.18.1.1')],
        lookupPublic: (name, _) async {
          resolved.add(name);
          return [InternetAddress('8.8.8.8')];
        },
      );
      final parent = Zone.current;
      try {
        final response = await IOOverrides.runZoned(
          () => transport.request(
            SourceRequest(Uri.http(host, '/books')),
            SearchCancellation(),
          ),
          socketStartConnect: (address, port, {sourceAddress, sourcePort = 0}) {
            expect((address as InternetAddress).address, '8.8.8.8');
            expect(port, 80);
            return parent.run(
              () => Socket.startConnect(endpoint.address, endpoint.port),
            );
          },
        );
        expect((response.text, await received.future), ('ok', host));
        expect(resolved, [host]);
      } finally {
        await endpoint.close(force: true);
      }
    },
  );

  test('synthetic DNS recovery excludes local names, literals, mixed and private answers', () async {
    for (final (host, system, fallbackCalls) in [
      ('198.18.0.1', ['198.18.0.1'], 0),
      ('library.local', ['198.19.0.8'], 0),
      ('server.home.arpa', ['198.18.0.1'], 0),
      ('example.org', ['198.18.0.1', '10.0.0.1'], 0),
      ('example.org', ['127.0.0.1'], 0),
      ('example.org', ['198.19.0.1'], 1),
    ]) {
      var calls = 0;
      final transport = PublicSourceTransport(
        lookup: (_) async => system.map(InternetAddress.new).toList(),
        lookupPublic: (_, _) async {
          calls++;
          return [InternetAddress('8.8.8.8'), InternetAddress('10.0.0.1')];
        },
      );
      await expectLater(
        transport.request(
          SourceRequest(Uri.http(host, '/')),
          SearchCancellation(),
        ),
        throwsA(isA<NonPublicSourceAddress>()),
      );
      expect(calls, fallbackCalls, reason: host);
    }
  });

  test('cancelling a source request stops its pending public lookup', () async {
    final started = Completer<void>();
    final cancelled = Completer<void>();
    final cancel = SearchCancellation();
    final transport = PublicSourceTransport(
      lookup: (_) async => [InternetAddress('198.18.0.1')],
      lookupPublic: (_, operation) async {
        operation.listen(cancelled.complete);
        started.complete();
        await cancelled.future;
        return [InternetAddress('8.8.8.8')];
      },
    );
    final finished = expectLater(
      transport.request(SourceRequest(Uri.https('example.org', '/')), cancel),
      throwsA(
        isA<SourceException>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    await started.future;
    cancel.cancel();
    await finished;
    expect(cancelled.isCompleted, isTrue);
  });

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
    'Legado sends Chinese GET and POST keywords in the declared encoding',
    () async {
      final config = (jsonDecode(legadoFixture) as List).single;
      for (final isPost in [false, true]) {
        final options = {
          'charset': 'gbk',
          if (isPost) ...{'method': 'POST', 'body': 'q={{key}}&p={{page}}'},
        };
        final path = isPost ? '/search' : '/search?q={{key}}&p={{page}}';
        config['searchUrl'] = '$path,${jsonEncode(options)}';
        config['header'] = jsonEncode({'Referer': '{{baseUrl}}'});
        config['ruleSearch'] = {
          'bookList': '.module ul li||.col1',
          'bookUrl': 'a.0@href',
          'name': 'a.0@text',
          'author': 'a.1@text',
        };
        const expected = 'q=%C4%E3%BA%C3+%26&p=1';
        final url = Uri.parse(
          'https://legado.example/search${isPost ? '' : '?$expected'}',
        );
        transport.overrides[url.toString()] = SourceResponse(
          url,
          '<div class="module"><ul><li><a href="/book/42">你好</a>'
          '<a href="/author/22">作者</a></li></ul></div>',
        );
        final source = await _add(library, jsonEncode(config));
        final books = await library
            .engine(source)
            .search(source, '你好 &', 1, SearchCancellation());
        expect((books.single.title, books.single.author), ('你好', '作者'));
        final request = transport.sentRequests.last;
        expect(request.headers['referer'], source.sourceUrl);
        expect(isPost ? request.body : request.uri.query, expected);
        if (isPost) {
          expect(
            request.headers['content-type'],
            startsWith('application/x-www-form-urlencoded'),
          );
        }
      }
    },
  );

  test(
    'Legado searches by a URL path and uses book links on the matched row',
    () async {
      final config = (jsonDecode(legadoFixture) as List).single;
      config['searchUrl'] =
          '/search/{{key}}?q={{java.encodeURI(key)}}&p={{page}}';
      config['ruleSearch'] = {
        'bookList': '@css:article > a',
        'name': 'text',
        'bookUrl': 'href',
      };
      final source = await _add(library, jsonEncode(config));
      final url = Uri.parse('https://legado.example/search/A%20B?q=A+B&p=1');
      transport.overrides[url.toString()] = SourceResponse(
        url,
        '<article><a href="/book/42">三国演义</a></article>',
      );
      final books = await library
          .engine(source)
          .search(source, 'A B', 1, SearchCancellation());
      expect(books.single.title, '三国演义');
      expect(books.single.nativeId, 'https://legado.example/book/42');
    },
  );

  test('Legado sends literal text in JSON search bodies and reads list-valued JSONPath', () async {
    final config = (jsonDecode(legadoFixture) as List).single;
    config['searchUrl'] =
        '/api,${jsonEncode({
          'method': 'POST',
          'body': {'query': '{{key}}', 'page': '{{page}}'},
        })}';
    config['ruleSearch'] = {
      'bookList': r'$.data.books',
      'name': 'title',
      'bookUrl': 'url',
    };
    final source = await _add(library, jsonEncode(config));
    final url = Uri.parse('https://legado.example/api');
    const keyword = '三国 & "演义"';
    transport.overrides[url.toString()] = SourceResponse(
      url,
      jsonEncode({
        'data': {
          'books': [
            {'title': keyword, 'url': '/book/42'},
          ],
        },
      }),
    );
    final books = await library
        .engine(source)
        .search(source, keyword, 1, SearchCancellation());
    expect(books.single.title, keyword);
    final request = transport.sentRequests.last;
    expect(jsonDecode(request.body!), {'query': keyword, 'page': '1'});
    expect(request.headers['content-type'], startsWith('application/json'));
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

  test('deleteSource cleans up catalogs, chapters, states, images and orphaned works', () async {
    final source = await _add(library, qingyueHtml);
    final workId = await db
        .into(db.onlineWorks)
        .insert(
          OnlineWorksCompanion.insert(
            title: 'Orphan Work',
            author: 'Tester',
            onShelf: const Value(true),
          ),
        );
    final editionId = await db
        .into(db.onlineEditions)
        .insert(
          OnlineEditionsCompanion.insert(
            workId: workId,
            sourceId: source.id,
            nativeId: 'orphan-1',
            metadata: '{}',
          ),
        );
    await (db.update(db.onlineWorks)..where((row) => row.id.equals(workId)))
        .write(OnlineWorksCompanion(currentEdition: Value(editionId)));
    await db
        .into(db.onlineCatalogs)
        .insert(
          OnlineCatalogsCompanion.insert(
            editionId: editionId,
            revision: 1,
            chapters: '[]',
          ),
        );
    await db
        .into(db.onlineCachedChapters)
        .insert(
          OnlineCachedChaptersCompanion.insert(
            editionId: editionId,
            revision: 1,
            nativeId: 'ch1',
            content: 'Body',
          ),
        );
    await db
        .into(db.onlineSourceStates)
        .insert(
          OnlineSourceStatesCompanion.insert(
            sourceKey: '${source.engine}:${source.identity}',
            sourceId: source.id,
            kind: 'auth',
            itemKey: 'token',
            value: 'secret',
          ),
        );

    await library.deleteSource(source.id);

    expect(await db.select(db.onlineSources).get(), isEmpty);
    expect(await db.select(db.onlineEditions).get(), isEmpty);
    expect(await db.select(db.onlineCatalogs).get(), isEmpty);
    expect(await db.select(db.onlineCachedChapters).get(), isEmpty);
    expect(await db.select(db.onlineWorks).get(), isEmpty);
    expect(await db.select(db.onlineSourceStates).get(), isEmpty);
  });

  test('removing the active source does not transfer its text offset', () async {
    final oldSource = await _add(library, legadoFixture);
    final fallback = await _add(library, qingyueIndex());
    final workId = await db.into(db.onlineWorks).insert(
      OnlineWorksCompanion.insert(
        title: 'Multi-source work',
        author: 'Fixture',
        onShelf: const Value(true),
        chapterId: const Value('shared-native-id'),
        charOffset: const Value(27),
        locationRevision: Value(oldSource.revision),
        progress: const Value(0.4),
      ),
    );
    Future<int> edition(OnlineSource source) => db.into(db.onlineEditions).insert(
      OnlineEditionsCompanion.insert(
        workId: workId,
        sourceId: source.id,
        nativeId: 'book',
        metadata: '{}',
      ),
    );
    final oldEdition = await edition(oldSource);
    final fallbackEdition = await edition(fallback);
    await (db.update(db.onlineWorks)..where((row) => row.id.equals(workId)))
        .write(OnlineWorksCompanion(currentEdition: Value(oldEdition)));

    await library.deleteSource(oldSource.id);

    final work = await library.workById(workId);
    expect(work.onShelf, isTrue);
    expect(work.currentEdition, fallbackEdition);
    expect(work.chapterId, isNull);
    expect(work.locationRevision, isNull);
    expect(work.charOffset, 0);
    expect(work.progress, 0.4);
  });
}

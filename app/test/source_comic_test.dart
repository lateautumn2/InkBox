import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_comic_reader.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_comic.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class _Transport implements SourceTransport {
  final requests = <String>[];
  final requestsWithHeaders = <SourceRequest>[];
  bool htmlInsteadOfImage = false;

  static final pixel = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAIAAACQd1PeAAAADElEQVR4nGP4//8/AAX+Av4N70a4AAAAAElFTkSuQmCC',
  );

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    final path = request.uri.path;
    requests.add(path);
    requestsWithHeaders.add(request);
    return switch (path) {
      '/c/1' => SourceResponse(
        Uri.parse('https://reader.example/moved/first'),
        '<main><img src="page1.jpg"><img data-src="//cdn.example/2.jpg" '
        'src="/placeholder.png"></main><a class="next" href="/c/1-2"></a>',
      ),
      '/c/1-2' => SourceResponse(
        request.uri,
        '<main><img src="page3.jpg"><img src="page3.jpg"></main>'
        '<a class="next" href="/c/2"></a>',
      ),
      '/moved/page1.jpg' || '/2.jpg' => SourceResponse(
        request.uri,
        '',
        bytes: htmlInsteadOfImage ? utf8.encode('<html>Login</html>') : pixel,
      ),
      _ => throw StateError('Unexpected request: ${request.uri}'),
    };
  }
}

class _Runtime implements SourceScriptRuntime {
  _Runtime(this.body);
  final String body;
  final expressions = <String>[];

  @override
  bool get available => true;

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async {
    cancel.check();
    expressions.add(expression);
    return this.body;
  }
}

OnlineSource _source(String engine) => OnlineSource(
  id: 9,
  engine: engine,
  identity: 'https://reader.example',
  name: 'Fixture',
  sourceUrl: 'https://reader.example',
  sourceGroup: '',
  original: jsonEncode({
    'bookSourceName': 'Fixture',
    'bookSourceUrl': 'https://reader.example',
    'bookSourceType': 2,
    'searchUrl': '/search?q={{key}}',
    'ruleSearch': {'bookList': 'article'},
    'exploreUrl': 'Featured::/featured',
    'ruleContent': {
      'content': '@css:main@html',
      'nextContentUrl': '@css:.next@href',
    },
  }),
  sourceHtml: '<script>function content() { return ""; }</script>',
  revision: 1,
  enabled: true,
  discoverEnabled: true,
  searchable: true,
  discoverable: true,
);

const _comic = SourceBook(
  9,
  '/book/1',
  'Comic',
  mediaKind: SourceMediaKind.comic,
);
const _chapter = SourceChapter('/c/1', 'One', 0);

Matcher _failure(SourceErrorKind kind) =>
    isA<SourceException>().having((e) => e.kind, 'kind', kind);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Reading R preserves image order, resolves redirects and stops at next chapter', () async {
    final transport = _Transport();
    final engine = LegadoEngine(transport, _Runtime('unused'));
    final chapter = await engine.comicChapter(
      _source('legado'),
      _comic,
      const SourceChapter('https://reader.example/c/1', 'One', 0),
      const SourceChapter('https://reader.example/c/2', 'Two', 1),
      SearchCancellation(),
    );

    expect(transport.requests, ['/c/1', '/c/1-2']);
    expect(chapter.pages.map((uri) => uri.toString()), [
      'https://reader.example/moved/page1.jpg',
      'https://cdn.example/2.jpg',
      'https://reader.example/c/page3.jpg',
      'https://reader.example/c/page3.jpg',
    ]);
  });

  test(
    'Qingyue requests the declared chapter and keeps its ordered JSON URLs',
    () async {
      final runtime = _Runtime('["first.webp", "//cdn.example/second.webp"]');
      final transport = _Transport();
      final engine = QingyueEngine(runtime, QingyueBridge(transport));
      final chapter = await engine.comicChapter(
        _source('qingyue'),
        _comic,
        _chapter,
        null,
        SearchCancellation(),
      );

      expect(
        runtime.expressions.single,
        contains('content(...["/c/1","/book/1",0])'),
      );
      expect(transport.requests, isEmpty);
      expect(chapter.pages.map((uri) => uri.toString()), [
        'https://reader.example/c/first.webp',
        'https://cdn.example/second.webp',
      ]);
    },
  );

  test(
    'both engines reject text, volumes and locked chapters before fetching',
    () async {
      final transport = _Transport();
      final runtime = _Runtime('[]');
      final engines = <(String, SourceComicEngine)>[
        ('legado', LegadoEngine(transport, runtime)),
        ('qingyue', QingyueEngine(runtime, QingyueBridge(transport))),
      ];
      for (final (name, engine) in engines) {
        for (final (book, chapter, kind) in [
          (
            const SourceBook(9, '/novel/1', 'Text'),
            _chapter,
            SourceErrorKind.unsupported,
          ),
          (
            _comic,
            const SourceChapter('/c/1', 'Locked', 0, locked: true),
            SourceErrorKind.locked,
          ),
          (
            _comic,
            const SourceChapter('', 'Volume', 0, volume: true),
            SourceErrorKind.invalid,
          ),
        ]) {
          await expectLater(
            engine.comicChapter(
              _source(name),
              book,
              chapter,
              null,
              SearchCancellation(),
            ),
            throwsA(_failure(kind)),
          );
        }
      }
      expect(transport.requests, isEmpty);
      expect(runtime.expressions, isEmpty);
    },
  );

  test(
    'extracts image attributes without evaluating HTML or executing options',
    () {
      final base = Uri.parse('https://reader.example/c/1');
      final cancel = SearchCancellation();
      final parser = SourceComicPages()
        ..add(
          '<base href="https://elsewhere.example/">'
          '<script>const x = "<img src=bad>";</script>'
          '<img src="page.jpg?a=1&amp;b=2" onload="throw 0">',
          base,
          cancel,
        );
      expect(
        parser.finish().pages.single.toString(),
        'https://reader.example/c/page.jpg?a=1&b=2',
      );

      for (final input in [
        'file:///tmp/image.jpg',
        'http://localhost/private.jpg',
        'https://account:secret@cdn.example/page.jpg',
        'javascript:alert(1)',
        '#anchor',
        '["first.jpg", {}]',
      ]) {
        expect(
          () => SourceComicPages().add(input, base, cancel),
          throwsA(_failure(SourceErrorKind.invalid)),
        );
      }
      expect(
        () => SourceComicPages().add(
          'page.jpg,{"js":"this should never run"}',
          base,
          cancel,
        ),
        throwsA(_failure(SourceErrorKind.unsupported)),
      );
    },
  );

  test('library validates actual image bytes and isolates CDN requests and old revisions', () async {
    final db = AppDatabase.inMemory();
    final source = _source('legado');
    await db.into(db.onlineSources).insert(source.toCompanion(true));
    final transport = _Transport();
    final library = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: LegadoEngine(transport, _Runtime('unused')),
    });
    addTearDown(() async {
      library.dispose();
      await db.close();
    });
    final work = await library.open([_comic]);
    final edition = (await library.editionsFor(work)).single;
    final manifest = await library.loadComicChapter(
      edition,
      source,
      const SourceChapter('https://reader.example/c/1', 'One', 0),
      const SourceChapter('https://reader.example/c/2', 'Two', 1),
      SearchCancellation(),
    );
    expect(manifest.pageCount, 4);
    expect(
      await library.loadComicPage(manifest, 0, SearchCancellation()),
      _Transport.pixel,
    );
    final first = transport.requestsWithHeaders.last;
    expect(first.binary, isTrue);
    expect(first.source?.id, source.id);
    expect(first.allowedOrigin?.origin, 'https://reader.example');
    expect(
      await library.loadComicPage(manifest, 1, SearchCancellation()),
      _Transport.pixel,
    );
    final cdn = transport.requestsWithHeaders.last;
    expect(cdn.uri.host, 'cdn.example');
    expect(cdn.source, isNull);
    expect(cdn.allowedOrigin, isNull);
    expect(cdn.headers, {'Accept': 'image/*'});

    transport.htmlInsteadOfImage = true;
    await expectLater(
      library.loadComicPage(manifest, 0, SearchCancellation()),
      throwsA(_failure(SourceErrorKind.invalid)),
    );

    await (db.update(db.onlineSources)
          ..where((row) => row.id.equals(source.id)))
        .write(const OnlineSourcesCompanion(revision: Value(2)));
    final count = transport.requests.length;
    await expectLater(
      library.loadComicPage(manifest, 0, SearchCancellation()),
      throwsA(_failure(SourceErrorKind.cancelled)),
    );
    expect(transport.requests.length, count);
  });

  test(
    'v8 upgrade preserves novel offsets, comic pages and audio time separately',
    () async {
      final dir = await Directory.systemTemp.createTemp(
        'inkbox-comic-position',
      );
      final file = File('${dir.path}/inkbox.db');
      var db = AppDatabase(NativeDatabase(file));
      addTearDown(() async {
        await db.close();
        await dir.delete(recursive: true);
      });
      final source = _source('legado');
      await db.into(db.onlineSources).insert(source.toCompanion(true));
      final transport = _Transport();
      var library = OnlineLibrary(db, SourceImporter(transport), {});
      final comicId = await library.open([_comic]);
      final audioId = await library.open([
        const SourceBook(
          9,
          '/audio/1',
          'Audio',
          mediaKind: SourceMediaKind.audio,
        ),
      ]);
      final audio = (await library.editionsFor(audioId)).single;
      final novelId = await library.open([
        const SourceBook(9, '/novel/1', 'Novel'),
      ]);
      final comic = (await library.editionsFor(comicId)).single;
      final novel = (await library.editionsFor(novelId)).single;
      await (db.update(db.onlineWorks)..where((row) => row.id.equals(novelId)))
          .write(const OnlineWorksCompanion(charOffset: Value(123)));
      await (db.update(
        db.onlineSources,
      )..where((row) => row.id.equals(source.id))).write(
        const OnlineSourcesCompanion(
          enabled: Value(false),
          discoverEnabled: Value(false),
          searchable: Value(false),
          discoverable: Value(false),
        ),
      );
      await db.customStatement('DROP TABLE online_media_positions');
      await db.customStatement('PRAGMA user_version = 8');
      library.dispose();
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      library = OnlineLibrary(db, SourceImporter(transport), {});
      final upgraded = await library.sourceById(source.id);
      expect(upgraded.searchable, isTrue);
      expect(upgraded.discoverable, isTrue);
      expect(upgraded.enabled, isFalse);
      expect(upgraded.discoverEnabled, isFalse);
      expect(await library.mediaPosition(comic, SourceMediaKind.comic), isNull);
      await library.saveMediaPosition(
        comic,
        SourceMediaKind.comic,
        'stable-chapter',
        6,
      );
      expect(await library.mediaPosition(novel, SourceMediaKind.comic), isNull);
      await library.saveMediaPosition(
        audio,
        SourceMediaKind.audio,
        'episode-2',
        21456,
      );
      library.dispose();
      await db.close();

      db = AppDatabase(NativeDatabase(file));
      library = OnlineLibrary(db, SourceImporter(transport), {});
      final saved = (await library.mediaPosition(
        comic,
        SourceMediaKind.comic,
      ))!;
      expect(saved.chapterId, 'stable-chapter');
      expect(saved.position, 6);
      final playback = (await library.mediaPosition(
        audio,
        SourceMediaKind.audio,
      ))!;
      expect(playback.chapterId, 'episode-2');
      expect(playback.position, 21456);
      expect(await library.mediaPosition(audio, SourceMediaKind.comic), isNull);
      expect((await library.workById(novelId)).charOffset, 123);

      await library.deleteSource(source.id);
      expect(await library.mediaPosition(comic, SourceMediaKind.comic), isNull);
      library.dispose();
    },
  );

  testWidgets(
    'comic reader restores the saved page and exposes locked chapters',
    (tester) async {
      final db = AppDatabase.inMemory();
      final source = _source('legado');
      final transport = _Transport();
      final library = OnlineLibrary(db, SourceImporter(transport), {
        SourceEngineKind.legado: LegadoEngine(transport, _Runtime('unused')),
      });
      addTearDown(() async {
        library.dispose();
        await db.close();
      });
      final id = (await tester.runAsync(() async {
        await db.into(db.onlineSources).insert(source.toCompanion(true));
        final id = await library.open([_comic]);
        final edition = (await library.editionsFor(id)).single;
        const first = SourceChapter(
          'https://reader.example/c/1',
          'Chapter one',
          0,
        );
        const locked = SourceChapter(
          'https://reader.example/c/2',
          'Chapter two',
          1,
          locked: true,
        );
        await db
            .into(db.onlineCatalogs)
            .insert(
              OnlineCatalogsCompanion.insert(
                editionId: edition.id,
                revision: source.revision,
                chapters: jsonEncode([first.toJson(), locked.toJson()]),
              ),
            );
        await library.saveMediaPosition(
          edition,
          SourceMediaKind.comic,
          first.id,
          1,
        );
        return id;
      }))!;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [onlineLibraryProvider.overrideWithValue(library)],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: OnlineComicReaderPage(workId: id),
          ),
        ),
      );
      for (var i = 0; i < 40 && find.text('2 / 4').evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.text('Chapter one'), findsOneWidget);
      expect(find.text('2 / 4'), findsOneWidget);
      await tester.tap(find.byTooltip('Next'));
      await tester.pump();
      expect(find.text('Purchase required'), findsOneWidget);
      expect(transport.requests, isNot(contains('/c/2')));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    },
  );

  test(
    'search exposes readable and playable works but hides unknown media',
    () async {
      final transport = _Transport();
      final importer = SourceImporter(transport);
      final source = _source('legado');
      final draft = (await importer.preview(
        source.original,
        SearchCancellation(),
      )).sources.single;
      expect(draft.searchable, isTrue);
      expect(draft.discoverable, isTrue);

      final qingyue = QingyueEngine(
        _Runtime(
          jsonEncode([
            {'bookUrl': '/novel', 'name': 'Novel', 'type': 0},
            {'bookUrl': '/comic', 'name': 'Comic', 'type': '2'},
            {'bookUrl': '/audio', 'name': 'Audio', 'type': 1},
            {'bookUrl': '/drama', 'name': 'Drama', 'type': 4},
            {'bookUrl': '/unknown', 'name': 'Unknown', 'type': 99},
          ]),
        ),
        QingyueBridge(transport),
      );
      final books = await qingyue.search(
        _source('qingyue'),
        'any',
        1,
        SearchCancellation(),
      );
      expect(books.map((b) => b.mediaKind), [
        SourceMediaKind.text,
        SourceMediaKind.comic,
        SourceMediaKind.audio,
        SourceMediaKind.video,
      ]);
    },
  );

  test('rejects empty, oversized and cancelled comic manifests', () {
    final base = Uri.parse('https://reader.example/c/1');
    final cancel = SearchCancellation();
    expect(
      () => SourceComicPages().finish(),
      throwsA(_failure(SourceErrorKind.invalid)),
    );
    expect(
      () => SourceComicPages().add(
        List.filled(SourceComicPages.maxPages + 1, 'page.jpg'),
        base,
        cancel,
      ),
      throwsA(_failure(SourceErrorKind.unsupported)),
    );
    cancel.cancel();
    expect(
      () => SourceComicPages().add('page.jpg', base, cancel),
      throwsA(_failure(SourceErrorKind.cancelled)),
    );
  });
}

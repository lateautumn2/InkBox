import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_comic.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';

class _Transport implements SourceTransport {
  final requests = <String>[];

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    final path = request.uri.path;
    requests.add(path);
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
    'bookSourceType': 2,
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

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';

const _library = 'function catalogSite() { return "https://books.example"; }';

OnlineSource _source({String library = _library}) => OnlineSource(
  id: 37,
  name: 'Catalog',
  identity: 'catalog',
  sourceUrl: 'https://catalog.example',
  sourceGroup: '',
  engine: 'legado',
  revision: 3,
  enabled: true,
  searchable: true,
  discoverable: true,
  discoverEnabled: true,
  original: jsonEncode({
    'jsLib': library,
    'header': '@js:JSON.stringify({"Accept-Language":"zh"})',
    'searchUrl': '{{catalogSite()}}/search?q={{key}}&page={{page}}',
    'ruleSearch': {
      'bookList': '@js:makeRows(result)',
      'name': r'$.title',
      'bookUrl': r'$.url',
    },
  }),
);

class _Runtime implements SourceScriptRuntime {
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
    expect(scripts.last, _library);
    if (expression.contains('Accept-Language')) {
      return '{"Accept-Language":"zh"}';
    }
    if (expression.contains('catalogSite()')) return 'https://books.example';
    if (expression.contains('makeRows(result)')) {
      // Some Rhino rules return an ArrayList<String> containing JSON records.
      return [
        '{"title":"First","url":"/books/7"}',
        '{"title":"Next","url":"/books/8"}',
      ];
    }
    throw StateError(expression);
  }
}

class _Transport implements SourceTransport {
  final requests = <SourceRequest>[];
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    requests.add(request);
    return SourceResponse(request.uri, '{}');
  }
}

class _RuntimeProbe implements SourceScriptRuntime {
  _RuntimeProbe(this.probe);
  final Future<Object?> Function(SourceHandler, SearchCancellation) probe;

  @override
  bool get available => true;

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) => probe(bridge!, cancel);
}

class _PendingTransport implements SourceTransport {
  final started = Completer<void>();
  final stopped = Completer<void>();

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.listen(stopped.complete);
    started.complete();
    await stopped.future;
    cancel.check();
    return SourceResponse(request.uri, '[]');
  }
}

void main() {
  test('synchronous rule GET uses the normal public-address policy', () async {
    final runtime = _RuntimeProbe(
      (bridge, _) =>
          bridge('legado.get', ['https://catalog.example/books', {}]),
    );
    final transport = PublicSourceTransport(
      lookup: (_) async => [InternetAddress.loopbackIPv4],
    );
    final engine = LegadoEngine(transport, runtime);
    await expectLater(
      engine.search(_source(), 'book', 1, SearchCancellation()),
      throwsA(isA<NonPublicSourceAddress>()),
    );
  });

  for (final timeout in [false, true]) {
    test(
      'in-flight Legado GET stops on ${timeout ? 'renderer timeout' : 'caller cancellation'}',
      () async {
        final transport = _PendingTransport();
        final runtime = _RuntimeProbe((bridge, _) async {
          final get = bridge('legado.get', [
            'https://catalog.example/sections',
            {},
          ]);
          if (!timeout) return get;
          get.ignore();
          await transport.started.future;
          throw const SourceException(
            SourceErrorKind.timeout,
            'Source script timed out',
          );
        });
        final caller = SearchCancellation();
        final engine = LegadoEngine(transport, runtime);
        final checked = expectLater(
          engine.search(_source(), 'book', 1, caller),
          throwsA(
            isA<SourceException>().having(
              (e) => e.kind,
              'kind',
              timeout ? SourceErrorKind.timeout : SourceErrorKind.cancelled,
            ),
          ),
        );
        await transport.started.future;
        if (!timeout) caller.cancel();
        await checked;
        expect(transport.stopped.isCompleted, isTrue);
      },
    );
  }

  test('Legado expands JS URL and header and parses list rows returned as JSON strings', () async {
    final transport = _Transport();
    final engine = LegadoEngine(transport, _Runtime());
    final source = _source();
    final books = await engine.search(source, '书 & A', 2, SearchCancellation());
    final request = transport.requests.single;
    expect(request.source, source);
    expect(request.uri.host, 'books.example');
    expect(request.uri.queryParameters, {'q': '书 & A', 'page': '2'});
    expect(request.headers, {'accept-language': 'zh'});
    expect(books.map((book) => book.nativeId), [
      'https://books.example/books/7',
      'https://books.example/books/8',
    ]);
    expect(books.map((book) => book.title), ['First', 'Next']);
  });

  test(
    'remote JS dependencies are reported before executing a dependent rule',
    () async {
      final transport = _Transport();
      final engine = LegadoEngine(transport, _Runtime());
      final source = _source(
        library: '{"site":"https://cdn.example/script.js"}',
      );
      await expectLater(
        engine.search(source, '书', 1, SearchCancellation()),
        throwsA(
          isA<SourceException>().having(
            (e) => e.kind,
            'error kind',
            SourceErrorKind.unsupported,
          ),
        ),
      );
      expect(transport.requests, isEmpty);
    },
  );

  test(
    'Legado detail and toc expose mutable var book, preUpdateJs, and java.refreshTocUrl',
    () async {
      final transport = _TocTransport();
      final runtime = _BookScriptRuntime();
      final source = OnlineSource(
        id: 42,
        name: 'Alice',
        identity: 'alice',
        sourceUrl: 'https://books.example',
        sourceGroup: '',
        engine: 'legado',
        revision: 1,
        enabled: true,
        searchable: true,
        discoverable: true,
        discoverEnabled: true,
        original: jsonEncode({
          'bookSourceUrl': 'https://books.example',
          'ruleBookInfo': {
            'init': '@js:book.putVariable("ASWID", "99"); book.tocUrl = "/toc/from-init"; result',
            'name': r'$.title',
          },
          'ruleToc': {
            'preUpdateJs': '@js:book.tocUrl = "/toc/" + book.getVariable("ASWID")',
            'chapterList': r'$.chapters[*]',
            'chapterName': r'$.name',
            'chapterUrl': r'$.url',
          },
        }),
      );
      final engine = LegadoEngine(transport, runtime);
      final initial = SourceBook(
        42,
        'https://books.example/book/1',
        'Alice Book',
        author: 'Author',
      );
      final detailed = await engine.detail(source, initial, SearchCancellation());
      expect(detailed.tocUrl, 'https://books.example/toc/from-init');

      final chapters = await engine.toc(source, detailed, SearchCancellation());
      expect(transport.requestedUris.last, 'https://books.example/toc/99');
      expect(chapters.single.title, '第一章');
    },
  );

  test(
    'Legado content decodes HTML paragraphs returned from JS/JSON string rules',
    () async {
      final transport = _HtmlContentTransport();
      final runtime = _HtmlContentScriptRuntime();
      final source = OnlineSource(
        id: 43,
        name: 'Alice HTML Content',
        identity: 'alice-html',
        sourceUrl: 'https://books.example',
        sourceGroup: '',
        engine: 'legado',
        revision: 1,
        enabled: true,
        searchable: true,
        discoverable: false,
        discoverEnabled: false,
        original: jsonEncode({
          'bookSourceName': 'Alice HTML Content',
          'bookSourceUrl': 'https://books.example',
          'ruleContent': {'content': '@js:JSON.parse(result).content'},
        }),
      );
      final engine = LegadoEngine(transport, runtime);
      final text = await engine.content(
        source,
        SourceBook(43, 'https://books.example/book/1', 'Book'),
        SourceChapter('https://books.example/c/1', '第一章', 0),
        null,
        SearchCancellation(),
      );
      expect(text, '第一段正文。\n第二段正文。');
      expect(text, isNot(contains('<p>')));
    },
  );
}

class _HtmlContentTransport implements SourceTransport {
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async => SourceResponse(
    request.uri,
    jsonEncode({'content': '<p>第一段正文。</p><p>第二段正文。</p>'}),
  );
}

class _HtmlContentScriptRuntime implements SourceScriptRuntime {
  @override
  bool get available => true;

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async => {
    '__inkBoxScriptEnvelope': true,
    'value': '<p>第一段正文。</p><p>第二段正文。</p>',
    'mut': <String, Object?>{},
    'ui': <String, Object?>{},
  };
}

class _TocTransport implements SourceTransport {
  final requestedUris = <String>[];
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    requestedUris.add(request.uri.toString());
    if (request.uri.path.startsWith('/book/')) {
      return SourceResponse(request.uri, '{"title":"Alice Book"}');
    }
    return SourceResponse(
      request.uri,
      '{"chapters":[{"name":"第一章","url":"/c/1"}]}',
    );
  }
}

class _BookScriptRuntime implements SourceScriptRuntime {
  final Map<String, String> _bookVars = {};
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
    expect(scripts.first, contains('var book = {'));
    expect(scripts.first, contains('refreshTocUrl:'));
    expect(scripts.first, contains('function __inkJavaMap('));
    expect(scripts.first, contains('getLoginInfoMap: () => __inkJavaMap('));
    expect(scripts.first, contains('getLoginHeaderMap: () => __inkJavaMap('));
    expect(scripts.first, contains('cookieToMap: (c) => __inkJavaMap('));
    if (expression.contains('putVariable')) {
      _bookVars['ASWID'] = '99';
      return {
        '__inkBoxScriptEnvelope': true,
        'value': '{"title":"Alice Book"}',
        'mut': {
          'tocUrl': '/toc/from-init',
          'kv': {'aswid': '99'},
        },
        'ui': <String, Object?>{},
      };
    }
    if (expression.contains('getVariable')) {
      return {
        '__inkBoxScriptEnvelope': true,
        'value': '',
        'mut': {'tocUrl': '/toc/${_bookVars['ASWID']}'},
        'ui': <String, Object?>{},
      };
    }
    throw StateError('Unexpected expression: $expression');
  }
}

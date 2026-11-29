import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_session_store.dart';
import 'package:inkbox/features/online/source_site_session.dart';
import 'package:inkbox/features/online/source_transport.dart';

const _source = OnlineSource(
  id: 3,
  engine: 'legado',
  identity: 'https://books.example',
  name: 'Books',
  sourceUrl: 'https://books.example',
  sourceGroup: '',
  original: '{}',
  revision: 2,
  enabled: true,
  discoverEnabled: true,
  searchable: true,
  discoverable: true,
);

class _Transport implements SourceTransport {
  final seen = <SourceRequest>[];
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    seen.add(request);
    return SourceResponse(
      request.uri,
      'network',
      headers: const {
        'set-cookie': ['reading=renewed; Secure; HttpOnly'],
        'content-type': ['text/html'],
      },
    );
  }
}

class _Headers extends Fake implements HttpHeaders {
  _Headers([Map<String, List<String>> initial = const {}])
    : entries = Map.of(initial);
  final Map<String, List<String>> entries;
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      entries[name.toLowerCase()] = [value.toString()];
  @override
  List<String>? operator [](String name) => entries[name.toLowerCase()];
  @override
  String? value(String name) => this[name]?.single;
  @override
  void forEach(void Function(String, List<String>) f) => entries.forEach(f);
  @override
  ContentType? get contentType => null;
}

class _WireReply extends Stream<List<int>> implements HttpClientResponse {
  _WireReply(this.statusCode, Map<String, List<String>> fields)
    : headers = _Headers(fields);
  @override
  final int statusCode;
  @override
  final _Headers headers;
  @override
  String get reasonPhrase => 'fixture';
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream.value(<int>[65]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _WireRequest extends Fake implements HttpClientRequest {
  _WireRequest(this.uri, this.reply);
  @override
  final Uri uri;
  final _WireReply reply;
  @override
  final _Headers headers = _Headers();
  @override
  bool followRedirects = true;
  @override
  Future<HttpClientResponse> close() async => reply;
}

class _WireClient extends Fake implements HttpClient {
  _WireClient(this.route);
  final _WireReply Function(Uri) route;
  final requests = <_WireRequest>[];
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final request = _WireRequest(url, route(url));
    requests.add(request);
    return request;
  }

  @override
  void close({bool force = false}) {}
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      invocation.isSetter ? null : super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final url = Uri.parse('https://books.example/search?q=one');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(sourceSiteChannel, null));

  test('only the user retry for the matching edition and GET consumes the displayed page', () async {
    final network = _Transport();
    final transport = SourceSiteTransport(network);
    final cancel = SearchCancellation();
    final page = ManualSourcePage(_source, url, '<body>书目</body>');
    final request = SourceRequest(url, source: _source);
    expect((await transport.request(request, cancel)).text, 'network');
    await page.retry(() async {
      for (final other in [
        SourceRequest(url, source: _source.copyWith(id: 4)),
        SourceRequest(url, source: _source.copyWith(revision: 3)),
        SourceRequest(url, method: 'POST', source: _source),
        SourceRequest(url, binary: true, source: _source),
        SourceRequest(url.replace(query: 'q=two'), source: _source),
      ]) {
        expect((await transport.request(other, cancel)).text, 'network');
      }
      final response = await transport.request(request, cancel);
      expect(response.text, contains('书目'));
      expect(response.headers, isNot(contains('set-cookie')));
      expect((await transport.request(request, cancel)).text, 'network');
    });
  });

  test(
    'a second verified page can complete a multi-request operation',
    () async {
      final network = _Transport();
      final transport = SourceSiteTransport(network);
      final cancel = SearchCancellation();
      final catalog = url.resolve('/catalog');
      final finalCatalog = url.resolve('/reader/catalog');
      final first = ManualSourcePage(_source, url, '<body>详情</body>');
      final second = await first.retry(() async {
        expect(
          (await transport.request(
            SourceRequest(url, source: _source),
            cancel,
          )).text,
          contains('详情'),
        );
        return SourceVerificationRequired(catalog);
      });
      await ManualSourcePage(
        _source,
        finalCatalog,
        '<body>目录</body>',
        requestUri: catalog,
      ).retry(() async {
        expect(
          (await transport.request(
            SourceRequest(url, source: _source),
            cancel,
          )).text,
          contains('详情'),
        );
        final response = await transport.request(
          SourceRequest(catalog, source: _source),
          cancel,
        );
        expect(response.uri, finalCatalog);
        expect(response.text, contains('目录'));
        expect(
          (await transport.request(
            SourceRequest(catalog, source: _source),
            cancel,
          )).text,
          'network',
        );
      }, continuation: second);
    },
  );

  testWidgets(
    'account cookies are merged at transport, updated in the same profile, and hidden from rules',
    (tester) async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(sourceSiteChannel, (call) async {
        calls.add(call);
        if (call.method == 'accountCookies') return 'reading=current';
        return null;
      });
      final network = _Transport();
      final transport = SourceSiteTransport(network);
      final response = await transport.request(
        SourceRequest(
          url,
          source: _source,
          allowedOrigin: Uri.parse(url.origin),
          headers: const {'Cookie': 'theme=light; reading=stale'},
        ),
        SearchCancellation(),
      );
      expect(
        network.seen.single.headers['cookie'],
        'theme=light; reading=current',
      );
      expect(network.seen.single.allowedOrigin?.origin, url.origin);
      expect(calls.map((c) => c.method), ['accountCookies', 'updateAccount']);
      expect(calls.last.arguments['key'], sourceSiteKey(_source));
      expect(
        calls.last.arguments['key'],
        isNot(sourceSiteKey(_source.copyWith(id: 5))),
      );
      expect(response.headers.containsKey('set-cookie'), isFalse);
      expect(response.headers['content-type'], ['text/html']);
      calls.clear();
      await transport.request(SourceRequest(url), SearchCancellation());
      await transport.request(
        SourceRequest(url.replace(scheme: 'http'), source: _source),
        SearchCancellation(),
      );
      expect(calls, isEmpty);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'a redirected account request reads path cookies again after applying the 302 rotation',
    (tester) async {
      var sid = 'old';
      final events = <String>[];
      messenger.setMockMethodCallHandler(sourceSiteChannel, (call) async {
        final uri = Uri.parse(call.arguments['url'] as String);
        events.add('${call.method} ${uri.path}');
        if (call.method == 'accountCookies') {
          return uri.path.startsWith('/private/')
              ? 'sid=$sid; narrow=private'
              : 'sid=$sid';
        }
        sid = (call.arguments['values'] as List).single
            .toString()
            .split(';')
            .first
            .split('=')
            .last;
        return null;
      });
      final wire = _WireClient(
        (uri) => uri.path.startsWith('/private/')
            ? _WireReply(302, {
                'location': ['/library'],
                'set-cookie': ['sid=rotated; Path=/'],
              })
            : _WireReply(200, {
                'set-cookie': ['sid=latest; Path=/'],
              }),
      );
      final response = await HttpOverrides.runZoned(
        () => SourceSiteTransport(PublicSourceTransport()).request(
          SourceRequest(
            url.resolve('/private/start'),
            source: _source,
            headers: const {'Cookie': 'theme=light; narrow=stale; sid=stale'},
          ),
          SearchCancellation(),
        ),
        createHttpClient: (_) => wire,
      );
      expect(wire.requests.map((r) => r.headers.value('cookie')), [
        'theme=light; sid=old; narrow=private',
        'theme=light; sid=rotated',
      ]);
      expect(events, [
        'accountCookies /private/start',
        'updateAccount /private/start',
        'accountCookies /library',
        'updateAccount /library',
      ]);
      expect(sid, 'latest');
      expect(response.headers.containsKey('set-cookie'), isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'cross-origin redirects cannot carry account cookies or exceed allowedOrigin',
    (tester) async {
      final seenHosts = <String>[];
      messenger.setMockMethodCallHandler(sourceSiteChannel, (call) async {
        seenHosts.add(Uri.parse(call.arguments['url'] as String).host);
        return call.method == 'accountCookies' ? 'sid=private' : null;
      });
      final wire = _WireClient(
        (uri) => uri.host == url.host
            ? _WireReply(302, {
                'location': ['https://cdn.example/catalog'],
              })
            : _WireReply(200, {}),
      );
      final network = SourceSiteTransport(PublicSourceTransport());
      await HttpOverrides.runZoned(() async {
        await network.request(
          SourceRequest(
            url,
            source: _source,
            headers: const {'Authorization': 'test-value'},
          ),
          SearchCancellation(),
        );
        expect(wire.requests.last.uri.host, 'cdn.example');
        expect(wire.requests.last.headers.entries, isEmpty);
        await expectLater(
          network.request(
            SourceRequest(
              url,
              source: _source,
              allowedOrigin: Uri.parse(url.origin),
            ),
            SearchCancellation(),
          ),
          throwsA(
            isA<SourceException>().having(
              (e) => e.kind,
              'kind',
              SourceErrorKind.unsupported,
            ),
          ),
        );
        expect(wire.requests.length, 3);
        expect(seenHosts, [url.host, url.host]);
      }, createHttpClient: (_) => wire);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    'verified WebView clearance cookies and UA persist across mirrored category redirects',
    (tester) async {
      final db = AppDatabase.inMemory();
      final store = SourceSessionStore(db: db);
      final template = _source.copyWith(
        sourceUrl: 'https://www.banzhu11111111.net',
      );
      final mirrorSource = await tester.runAsync(() async {
        final inserted = await db
            .into(db.onlineSources)
            .insertReturning(
              template.toCompanion(false).copyWith(id: const Value.absent()),
            );
        await store.replaceCookie(
          inserted,
          Uri.parse('https://www.banzhu999999999.net/'),
          'cf_clearance=cf_ok_123',
        );
        await store.putKv(
          inserted,
          '_webview_ua',
          'Mozilla/5.0 VerifiedWebView/133',
        );
        return inserted;
      });
      messenger.setMockMethodCallHandler(
        sourceSiteChannel,
        (call) async => null,
      );
      final wire = _WireClient(
        (uri) => uri.host == 'www.banzhu11111111.net'
            ? _WireReply(302, {
                'location': ['https://www.banzhu999999999.net/fenlei/2/'],
              })
            : _WireReply(200, {}),
      );
      final network = SourceSiteTransport(
        PublicSourceTransport(),
        sessionStore: store,
      );
      await tester.runAsync(() async {
        await HttpOverrides.runZoned(() async {
          await network.request(
            SourceRequest(
              Uri.parse('https://www.banzhu11111111.net/fenlei/2/'),
              source: mirrorSource!,
              headers: const {'User-Agent': 'Chrome/131-default'},
            ),
            SearchCancellation(),
          );
          expect(wire.requests, hasLength(2));
          expect(
            wire.requests.last.uri.toString(),
            'https://www.banzhu999999999.net/fenlei/2/',
          );
          expect(
            wire.requests.last.headers.value('cookie'),
            contains('cf_clearance=cf_ok_123'),
          );
          expect(
            wire.requests.last.headers.value('user-agent'),
            'Mozilla/5.0 VerifiedWebView/133',
          );
        }, createHttpClient: (_) => wire);
        await db.close();
      });
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}

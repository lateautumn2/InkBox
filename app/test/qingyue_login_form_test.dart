import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/qingyue_login_form.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_login.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_session_store.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

const _site = 'https://books.example';
const _values = {'邮箱': 'reader@example.test', '密码': 'form-only-text'};
const _source = OnlineSource(
  id: 4,
  engine: 'qingyue',
  identity: _site,
  name: '示例',
  sourceUrl: _site,
  sourceGroup: '',
  original: '{"bookSourceUrl":"https://books.example","login":true}',
  sourceHtml: '<script>async function login(){}</script>',
  revision: 1,
  enabled: true,
  discoverEnabled: true,
  searchable: true,
  discoverable: true,
);

class _Runtime implements SourceScriptRuntime {
  _Runtime(this.onRun);
  final Future<Object?> Function(SourceHandler) onRun;
  int calls = 0;
  List<String> lastScripts = const [];
  @override
  bool get available => true;
  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) {
    calls++;
    lastScripts = scripts;
    return onRun(bridge!);
  }
}

class _Transport implements SourceTransport {
  _Transport({this.redirect = '/account'});
  final String redirect;
  final requests = <SourceRequest>[];
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    requests.add(request);
    if (request.uri.path == '/login') {
      return SourceResponse(
        request.uri,
        '',
        status: 302,
        headers: {
          'set-cookie': ['sid=signed-session; Path=/; Secure; HttpOnly'],
          'location': [redirect],
        },
      );
    }
    return SourceResponse(
      request.uri,
      '{"data":{"token":"site-returned-token"}}',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Qingyue #151 login uses the local declaration alongside a bundled DOM library', () async {
    final runtime = _Runtime((_) async => '$_site/login.php');
    final engine = QingyueEngine(runtime, QingyueBridge(_Transport()));
    final source = _source.copyWith(
      sourceHtml: const Value('''
      <script src="https://vc.jd.com/web/js/jquery-3.1.1.min.js"></script>
      <script>const baseurl = '$_site';</script>
      <script>async function getloginurl(){return baseurl + '/login.php';}</script>
      <script src="https://cdn.example/unknown.js"></script>
      <script type="module">throw Error('not executable in the source sandbox')</script>
    '''),
    );
    expect(
      await engine.loginDeclaration(source, SearchCancellation()),
      '$_site/login.php',
    );
    expect(runtime.lastScripts.length, 3);
    expect(runtime.lastScripts.first, contains('jQuery'));
    expect(runtime.lastScripts[1], contains('const baseurl'));
    expect(runtime.lastScripts[2], contains('getloginurl'));
    final needsMissing = QingyueEngine(
      _Runtime(
        (_) async => throw const SourceException(
          SourceErrorKind.invalid,
          'Source JavaScript: ReferenceError: library is not defined',
        ),
      ),
      QingyueBridge(_Transport()),
    );
    await expectLater(
      needsMissing.loginDeclaration(source, SearchCancellation()),
      throwsA(
        isA<SourceException>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.unsupported,
        ),
      ),
    );
    await expectLater(
      engine.search(source, 'test', 1, SearchCancellation()),
      throwsA(
        isA<SourceException>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.unsupported,
        ),
      ),
    );
  });

  test('a submitted form finishes same-origin redirects and only commits website-issued state', () async {
    final transport = _Transport();
    final bridge = QingyueBridge(transport);
    final runtime = _Runtime((call) async {
      await call('CookieJar', [true]);
      expect(
        jsonDecode(await call('cache.get', ['LoginInfo']) as String),
        _values,
      );
      await call('http', ['post', '$_site/login', 'request data', '{}', true]);
      await call('cache.set', ['token', 'site-returned-token']);
      await call('cache.set', ['other-key', 'form-only-text']);
      await call('cookie.setcookie', [_site, 'form', 'form-only-text']);
      return true;
    });
    final engine = QingyueEngine(runtime, bridge);
    expect(
      await engine.loginFormAction(_source, _values, SearchCancellation()),
      isTrue,
    );
    expect(transport.requests.map((r) => (r.uri.path, r.method)), [
      ('/login', 'POST'),
      ('/account', 'GET'),
    ]);
    expect(
      transport.requests.every(
        (r) => !r.followRedirects && r.allowedOrigin?.origin == _site,
      ),
      isTrue,
    );
    expect(transport.requests.last.body, isNull);
    expect(transport.requests.last.headers['cookie'], 'sid=signed-session');
    final read = bridge.handler(_source, SearchCancellation());
    expect(await read('cache.get', ['LoginInfo']), isNull);
    expect(await read('cache.get', ['other-key']), isNull);
    expect(await read('cache.get', ['token']), 'site-returned-token');
    expect(await read('cookie.get', [_site]), isEmpty);
    expect(await read('cookie.getCookie', [_site, 'sid']), isEmpty);
    await read('http', ['get', '$_site/books']);
    expect(transport.requests.last.headers['cookie'], 'sid=signed-session');
    await expectLater(
      read('http', ['get', 'https://other.example/']),
      throwsA(isA<SourceException>()),
    );
    engine.clearLogin(_source);
    final cleared = bridge.handler(_source, SearchCancellation());
    expect(await cleared('cache.get', ['token']), isNull);
    expect(await cleared('cookie.get', [_site]), isEmpty);
  });

  test('a redirect outside the declared origin never receives the form or commits a session', () async {
    final transport = _Transport(redirect: 'https://elsewhere.example/account');
    final bridge = QingyueBridge(transport);
    final engine = QingyueEngine(
      _Runtime((call) async {
        await call('CookieJar', [true]);
        await call('http', [
          'post',
          '$_site/login',
          'request data',
          '{}',
          true,
        ]);
        return true;
      }),
      bridge,
    );
    await expectLater(
      engine.loginFormAction(_source, _values, SearchCancellation()),
      throwsA(isA<SourceException>()),
    );
    expect(transport.requests.single.uri.origin, _site);
    expect(
      await bridge.handler(_source, SearchCancellation())('cookie.get', [
        _site,
      ]),
      isEmpty,
    );
  });

  test('standalone HTML and an HTTP or mismatched origin cannot accept credentials', () {
    expect(
      qingyueFormOrigin(_source.copyWith(original: '<script></script>')),
      isNull,
    );
    expect(
      qingyueFormOrigin(_source.copyWith(sourceUrl: 'https://other.example')),
      isNull,
    );
    expect(
      qingyueFormOrigin(
        _source.copyWith(
          sourceUrl: 'http://books.example',
          original: '{"bookSourceUrl":"http://books.example"}',
        ),
      ),
      isNull,
    );
  });

  testWidgets(
    'fixed actions keep drafts and show only confirmed login results',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 460);
      addTearDown(tester.view.reset);
      const result = <String, Object>{'data': 'raw server content'};
      var success = false;
      final runtime = _Runtime((call) async {
        expect(await call('cache.get', ['LoginInfo']), jsonEncode(_values));
        return success ? true : result;
      });
      final engine = QingyueEngine(runtime, QingyueBridge(_Transport()));
      final form = SourceLogin.fromQingyueResult(
        _source,
        jsonEncode([
          {'type': 'text', 'name': '邮箱'},
          {'type': 'password', 'name': '密码'},
          {'type': 'button', 'name': '账户操作', 'action': 'openAccount()'},
          for (var index = 1; index <= 8; index++)
            {
              'type': 'button',
              'name': '其他操作 $index',
              'action': 'openAccount()',
            },
        ]),
      );
      bool? accepted;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          theme: InkBoxTheme.light(uiStyle: InkBoxUiStyle.floatingCard),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  accepted = await showQingyueLogin(
                    context,
                    _source,
                    engine,
                    form,
                  );
                },
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final save = find.byWidgetPredicate(
        (widget) => widget is IconButton && widget.tooltip == '保存',
      );
      expect(tester.widget<IconButton>(save).onPressed, isNull);
      final savePosition = tester.getCenter(save);
      final close = find.byTooltip('关闭');
      final closePosition = tester.getCenter(close);
      final formScroll = find.byType(SingleChildScrollView);
      await tester.drag(formScroll, const Offset(0, -340));
      await tester.pumpAndSettle();
      expect(tester.getCenter(save), savePosition);
      expect(tester.getCenter(close), closePosition);
      await tester.drag(formScroll, const Offset(0, 440));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), _values['邮箱']!);
      await tester.enterText(find.byType(TextField).at(1), _values['密码']!);
      expect(
        tester.widget<TextField>(find.byType(TextField).at(1)).obscureText,
        isTrue,
      );
      expect(runtime.calls, 0);
      await tester.tap(find.text('账户操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(runtime.calls, 0);
      await tester.tap(find.text('账户操作'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(runtime.calls, 1);
      expect(find.text('操作已完成'), findsNothing);
      expect(find.text('raw server content'), findsNothing);
      success = true;
      await tester.tap(find.text('账户操作'));
      await tester.pumpAndSettle();
      expect(runtime.calls, 2);
      expect(find.text('操作已完成'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('操作已完成')).dy,
        lessThan(tester.getTopLeft(find.byType(TextField).first).dy),
      );
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(runtime.calls, 3);
      expect(accepted, isTrue);
    },
  );

  test(
    'Qingyue cookie.set and qttoken persist across a fresh QingyueBridge and support content bridge handlers',
    () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final persistedSource = await db.into(db.onlineSources).insertReturning(
        _source.toCompanion(false).copyWith(id: const Value.absent()),
      );
      final loginStore = SourceSessionStore(db: db);
      final transport = _Transport();
      final loginBridge = QingyueBridge(transport, sessionStore: loginStore);
      final loginEngine = QingyueEngine(
        _Runtime((call) async {
          await call('CookieJar', [true]);
          await call('cookie.set', [_site, 'qttoken=qt-secret-999']);
          await call('cache.set', ['qttoken', 'qt-secret-999']);
          await call('cache.set', ['gyks_config', '{"selected":"tomato"}']);
          return true;
        }),
        loginBridge,
      );
      expect(
        await loginEngine.loginFormAction(
          persistedSource,
          _values,
          SearchCancellation(),
        ),
        isTrue,
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Fresh bridge + fresh store (e.g. reader opening after login on Discover) restores SQLite session state.
      final readerStore = SourceSessionStore(db: db);
      final readerBridge = QingyueBridge(transport, sessionStore: readerStore);
      final readerEngine = QingyueEngine(
        _Runtime((call) async {
          expect(await call('getReadBook', []), isNull);
          expect(await call('getdurChapterIndex', ['$_site/b1']), 0);
          expect(await call('cache.allget', ['qttoken']), 'qt-secret-999');
          final ck = await call('cookie.get', [_site]);
          expect(ck, contains('qttoken=qt-secret-999'));
          expect(
            await call('cache.allget', ['gyks_config']),
            '{"selected":"tomato"}',
          );
          return '<p>第一段正文</p><p>第二段正文</p>';
        }),
        readerBridge,
      );
      final chapterText = await readerEngine.content(
        persistedSource,
        SourceBook(
          persistedSource.id,
          '$_site/b1',
          'Test',
          author: 'Author',
        ),
        const SourceChapter('$_site/c1', 'Ch 1', 0),
        null,
        SearchCancellation(),
      );
      expect(chapterText, '第一段正文\n第二段正文');
    },
  );

  testWidgets(
    'SourceLoginSheet preserves Qingyue form values across reopens',
    (tester) async {
      final store = SourceSessionStore();
      final engine = QingyueEngine(
        _Runtime((call) async {
          expect(await call('cache.get', ['LoginInfo']), jsonEncode(_values));
          return true;
        }),
        QingyueBridge(_Transport(), sessionStore: store),
      );
      final form = SourceLogin.fromQingyueResult(
        _source,
        jsonEncode([
          {'type': 'text', 'name': '邮箱'},
          {'type': 'password', 'name': '密码'},
        ]),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('zh'),
          theme: InkBoxTheme.light(uiStyle: InkBoxUiStyle.floatingCard),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showQingyueLogin(
                  context,
                  _source,
                  engine,
                  form,
                  sessionStore: store,
                ),
                child: const Text('打开'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).at(0), _values['邮箱']!);
      await tester.enterText(find.byType(TextField).at(1), _values['密码']!);
      await tester.tap(
        find.byWidgetPredicate((w) => w is IconButton && w.tooltip == '保存'),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('打开'));
      await tester.pumpAndSettle();
      final fields = tester
          .widgetList<TextField>(find.byType(TextField))
          .toList();
      expect(fields[0].controller?.text, _values['邮箱']);
      expect(fields[1].controller?.text, _values['密码']);
    },
  );

  test(
    'QingyueEngine.content surfaces SourceVerificationRequired on CF challenge',
    () async {
      final transport = _CfChallengeTransport();
      final engine = QingyueEngine(
        _Runtime((call) async {
          final res = await call('http', ['get', '$_site/c1', '', '{"Accept":"text/html"}']);
          expect((res as Map)['statusCode'], 403);
          return '';
        }),
        QingyueBridge(transport),
      );
      await expectLater(
        engine.content(
          _source,
          SourceBook(
            _source.id,
            '$_site/b1',
            'Test',
            author: 'Author',
          ),
          const SourceChapter('$_site/c1', 'Ch 1', 0),
          null,
          SearchCancellation(),
        ),
        throwsA(isA<SourceVerificationRequired>()),
      );
    },
  );
}

class _CfChallengeTransport implements SourceTransport {
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async => SourceResponse(
    request.uri,
    'Just a moment',
    status: 403,
    headers: const {
      'cf-mitigated': ['challenge'],
    },
  );
}

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_login.dart';
import 'package:inkbox/features/online/source_login_sheet.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_session_store.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/features/online/source_webview.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

OnlineSource _legadoSource(
  Map<String, Object?> json, {
  int id = 101,
  String url = 'https://books.example',
}) => OnlineSource(
  id: id,
  engine: 'legado',
  identity: url,
  name: '测试书源',
  sourceUrl: url,
  sourceGroup: '',
  original: jsonEncode(json),
  revision: 1,
  enabled: true,
  discoverEnabled: true,
  searchable: true,
  discoverable: true,
);

// The entire native channel is mocked below, so the host OS must not
// decide whether the test can exercise the Dart bridge.
class _MockChannelSourceScriptRuntime extends AndroidSourceScriptRuntime {
  @override
  bool get available => true;
}

class _FakeTransport implements SourceTransport {
  final List<SourceRequest> requests = <SourceRequest>[];
  String nextBody = '{"items":[]}';

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    requests.add(request);
    return SourceResponse(request.uri, nextBody);
  }
}

typedef _ScriptRunnerFn =
    Future<Object?> Function(
      List<String> scripts,
      String expression,
      SourceHandler? bridge,
    );
typedef _WebRunnerFn = Future<HeadlessWebViewResult> Function(HeadlessWebViewRequest req);

class _FakeWebRuntime implements SourceScriptRuntime, SourceHeadlessWebViewRunner {
  _FakeWebRuntime({this.onRun, this.onWebView});

  final _ScriptRunnerFn? onRun;
  final _WebRunnerFn? onWebView;
  final List<HeadlessWebViewRequest> webRequests = <HeadlessWebViewRequest>[];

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
    if (onRun != null) {
      return onRun!(scripts, expression, bridge);
    }
    return null;
  }

  @override
  Future<HeadlessWebViewResult> runHeadlessWebView(
    HeadlessWebViewRequest request,
    SearchCancellation cancel,
  ) async {
    webRequests.add(request);
    if (onWebView != null) {
      return onWebView!(request);
    }
    return const HeadlessWebViewResult(body: '');
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('SourceSessionStore persistence and isolation', () {
    test(
      'persists encrypted loginInfo, loginHeader, per-source cookies, kv, and TTL cache in Drift v8',
      () async {
        final db = AppDatabase.inMemory();
        addTearDown(db.close);

        final nowMs = DateTime(2026, 11, 29, 12, 0).millisecondsSinceEpoch;
        var clockMs = nowMs;
        final sourceAId = await db
            .into(db.onlineSources)
            .insert(
              OnlineSourcesCompanion.insert(
                identity: 'https://a.example',
                name: 'Source A',
                sourceUrl: 'https://a.example',
                sourceGroup: '',
                engine: 'legado',
                revision: const Value(1),
                enabled: true,
                discoverEnabled: true,
                searchable: true,
                discoverable: true,
                original: '{}',
              ),
            );
        final sourceBId = await db
            .into(db.onlineSources)
            .insert(
              OnlineSourcesCompanion.insert(
                identity: 'https://a.example#b',
                name: 'Source B',
                sourceUrl: 'https://a.example',
                sourceGroup: '',
                engine: 'legado',
                revision: const Value(2),
                enabled: true,
                discoverEnabled: true,
                searchable: true,
                discoverable: true,
                original: '{}',
              ),
            );
        final sourceA = (await db.select(db.onlineSources).get())
            .firstWhere((e) => e.id == sourceAId);
        final sourceB = (await db.select(db.onlineSources).get())
            .firstWhere((e) => e.id == sourceBId);

        final secretStore = MemorySourceSecretStore();
        final store1 = SourceSessionStore(
          db: db,
          secrets: secretStore,
          now: () => DateTime.fromMillisecondsSinceEpoch(clockMs),
        );

        await store1.putLoginInfo(sourceA, {'user': 'alice', 'pass': 'pw123'});
        await store1.putLoginHeader(sourceA, {
          'Authorization': 'Bearer tokA',
          'Cookie': 'sid=cookieA',
        });
        await store1.putKv(sourceA, 'tokenKey', 'kvA');
        await store1.setVariable(sourceA, '{"tier":"vip"}');
        await store1.putCache(sourceA, 'short', 'cached', saveTimeSeconds: 30);

        // Source B remains isolated even on the same domain.
        await store1.setCookie(
          sourceB,
          Uri.parse('https://a.example'),
          'sid=cookieB',
        );

        // Fresh SourceSessionStore simulating app relaunch reads persisted rows & secret.
        final store2 = SourceSessionStore(
          db: db,
          secrets: secretStore,
          now: () => DateTime.fromMillisecondsSinceEpoch(clockMs),
        );
        expect(await store2.loadLoginInfoMap(sourceA), {
          'user': 'alice',
          'pass': 'pw123',
        });
        expect(await store2.loadLoginInfoMap(sourceB), isEmpty);
        expect(await store2.loadLoginHeaderMap(sourceA), {
          'Authorization': 'Bearer tokA',
          'Cookie': 'sid=cookieA',
        });
        expect(
          await store2.getCookie(sourceA, Uri.parse('https://api.a.example/v1')),
          'sid=cookieA',
        );
        expect(
          await store2.getCookie(sourceB, Uri.parse('https://a.example/')),
          'sid=cookieB',
        );
        expect(await store2.getKv(sourceA, 'tokenKey'), 'kvA');
        expect(await store2.loadVariable(sourceA), '{"tier":"vip"}');
        expect(await store2.getCache(sourceA, 'short'), 'cached');

        // Advance clock past TTL.
        clockMs += 31 * 1000;
        expect(await store2.getCache(sourceA, 'short'), isNull);

        await store2.clearAuth(sourceA);
        expect(await store2.loadLoginInfoMap(sourceA), isEmpty);
        expect(await store2.loadLoginHeaderMap(sourceA), isEmpty);
        expect(
          await store2.getCookie(sourceA, Uri.parse('https://a.example/')),
          isEmpty,
        );
        // Source B cookies stay untouched.
        expect(
          await store2.getCookie(sourceB, Uri.parse('https://a.example/')),
          'sid=cookieB',
        );
      },
    );
  });

  group('Legado RowUi parsing and dynamic login', () {
    test(
      'parses all 5 RowUi types, chars, defaultValue, viewName, style, and dynamic @js loginUi',
      () {
        final staticSource = _legadoSource({
          'loginUrl': '@js:function login() {}',
          'loginUi': [
            {
              'name': '线路',
              'type': 'select',
              'chars': ['主站', '备用'],
              'default': '备用',
              'style': {
                'layout_flexBasisPercent': 0.5,
                'layout_wrapBefore': false,
              },
            },
            {
              'name': '自动签到',
              'type': 'toggle',
              'default': 'true',
              'viewName': '每日自动签到',
              'style': {'layout_flexBasisPercent': 0.5},
            },
            {
              'name': '签到',
              'type': 'button',
              'action': 'sign(isLongClick)',
              'style': {'layout_wrapBefore': true},
            },
          ],
        });
        final parsed = SourceLogin.fromSource(staticSource);
        expect(parsed.kind, SourceLoginKind.form);
        expect(parsed.dynamicUi, isFalse);
        expect(parsed.fields.length, 3);
        expect(parsed.fields[0].type, 'select');
        expect(parsed.fields[0].chars, ['主站', '备用']);
        expect(parsed.fields[0].defaultValue, '备用');
        expect(parsed.fields[0].style?.flexBasisPercent, 0.5);
        expect(parsed.fields[1].type, 'toggle');
        expect(parsed.fields[1].displayName, '每日自动签到');
        expect(parsed.fields[2].style?.wrapBefore, isTrue);

        final dynamicSource = _legadoSource({
          'loginUi': '@js:JSON.stringify([{"name":"账号","type":"text"}])',
          'loginUrl': 'https://books.example/signin',
        });
        final dynamicParsed = SourceLogin.fromSource(dynamicSource);
        expect(dynamicParsed.kind, SourceLoginKind.form);
        expect(dynamicParsed.dynamicUi, isTrue);
        expect(dynamicParsed.url, Uri.parse('https://books.example/signin'));
      },
    );

    test(
      'executes script login envelopes, persists headers/cookies, and merges loginHeader into searches',
      () async {
        final secretStore = MemorySourceSecretStore();
        final store = SourceSessionStore(secrets: secretStore);
        final transport = _FakeTransport();
        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, bridge) async {
            return {
              '__inkBoxScriptEnvelope': true,
              'value': true,
              'mut': {
                'loginInfo': {'账号': 'bob', '线路': '备用'},
                'loginHeader': {'Authorization': 'Bearer bob-token'},
                'cookies': [
                  {
                    'op': 'set',
                    'url': 'https://books.example',
                    'value': 'session=xyz123',
                  },
                ],
                'sourceVariable': 'vip',
                'kv': {'uid': '42'},
              },
              'ui': {
                'toasts': ['登录成功'],
                'copied': ['bob-token'],
                'updatedLoginData': {'账号': 'bob_normalized'},
                'reLoginView': true,
                'showBrowsers': [
                  {'url': 'https://books.example/profile', 'title': '资料'},
                ],
              },
            };
          },
        );
        final engine = LegadoEngine(transport, runtime, sessionStore: store);
        final source = _legadoSource({
          'loginUrl': '@js:function login() { return true; }',
          'searchUrl': '/search?q={{key}}',
          'ruleSearch': {'bookList': r'$.items[*]', 'name': r'$.name'},
        });

        final loginResult = await engine.executeLogin(
          source,
          {'账号': 'bob'},
          SearchCancellation(),
        );
        expect(loginResult.toastMessages, ['登录成功']);
        expect(loginResult.copiedTexts, ['bob-token']);
        expect(loginResult.updatedLoginData, {'账号': 'bob_normalized'});
        expect(loginResult.reLoginView, isTrue);
        expect(loginResult.showBrowsers.single.url, 'https://books.example/profile');
        expect(await store.loadLoginHeaderMap(source), {
          'Authorization': 'Bearer bob-token',
        });
        expect(
          await store.getCookie(source, Uri.parse('https://books.example/search')),
          'session=xyz123',
        );

        await engine.search(source, 'test', 1, SearchCancellation());
        expect(transport.requests.single.headers['authorization'], 'Bearer bob-token');
        expect(transport.requests.single.headers['cookie'], 'session=xyz123');
      },
    );
  });

  group('Legado WebView execution and Android/Windows channel', () {
    test(
      'Legado searchUrl webView option delegates to headless WebView and syncs captured cookies',
      () async {
        final store = SourceSessionStore(secrets: MemorySourceSecretStore());
        final transport = _FakeTransport();
        final runtime = _FakeWebRuntime(
          onWebView: (req) async {
            expect(req.url, 'https://books.example/search?q=test&page=1');
            expect(req.js, 'extract()');
            expect(req.delayMs, 350);
            expect(req.headers['authorization'], 'Bearer hdr');
            return const HeadlessWebViewResult(
              body: '{"items":[{"name":"WebView书目","url":"/b/1"}]}',
              finalUrl: 'https://books.example/search?q=test&page=1',
              cookies: 'cf_clearance=ok123; sid=web_sid',
            );
          },
        );
        final engine = LegadoEngine(transport, runtime, sessionStore: store);
        final source = _legadoSource({
          'searchUrl':
              '/search?q={{key}}&page={{page}},{"webView":true,"webJs":"extract()","webViewDelayTime":350}',
          'ruleSearch': {
            'bookList': r'$.items[*]',
            'name': r'$.name',
            'bookUrl': r'$.url',
          },
        });
        await store.putLoginHeader(source, {'Authorization': 'Bearer hdr'});

        final books = await engine.search(
          source,
          'test',
          1,
          SearchCancellation(),
        );
        expect(books.length, 1);
        expect(books.single.title, 'WebView书目');
        expect(transport.requests, isEmpty);
        expect(
          await store.getCookie(source, Uri.parse('https://books.example')),
          contains('sid=web_sid'),
        );
      },
    );

    test(
      'Legado JS bridge executes webView, webViewGetSource, and webViewGetOverrideUrl',
      () async {
        final store = SourceSessionStore(secrets: MemorySourceSecretStore());
        final transport = _FakeTransport();
        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, bridge) async {
            final html = await bridge!('legado.webView', [
              null,
              '/challenge',
              'document.title',
            ]);
            final media = await bridge('legado.webViewGetSource', [
              null,
              '/play',
              '',
              r'\.m3u8',
            ]);
            final redir = await bridge('legado.webViewGetOverrideUrl', [
              null,
              '/go',
              '',
              r'/target',
            ]);
            return [html, media, redir];
          },
          onWebView: (req) async {
            if (req.sourceRegex != null) {
              return const HeadlessWebViewResult(
                body: '',
                matchedUrl: 'https://cdn.books.example/video.m3u8',
              );
            }
            if (req.overrideUrlRegex != null) {
              return const HeadlessWebViewResult(
                body: '',
                matchedUrl: 'https://books.example/target/42',
              );
            }
            return const HeadlessWebViewResult(
              body: 'Challenge Title',
              finalUrl: 'https://books.example/challenge',
              cookies: 'wv_tok=hello',
            );
          },
        );
        final engine = LegadoEngine(transport, runtime, sessionStore: store);
        final source = _legadoSource({
          'loginUrl': '@js:check()',
        });
        final res = await engine.executeLogin(
          source,
          const <String, String>{},
          SearchCancellation(),
          actionScript: 'check()',
        );
        expect(res.value, [
          'Challenge Title',
          'https://cdn.books.example/video.m3u8',
          'https://books.example/target/42',
        ]);
        expect(
          await store.getCookie(source, Uri.parse('https://books.example')),
          'wv_tok=hello',
        );
      },
    );

    test(
      'AndroidSourceScriptRuntime.runHeadlessWebView sends payload on sourceScriptChannel',
      () async {
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        Map<Object?, Object?>? recordedArgs;
        messenger.setMockMethodCallHandler(sourceScriptChannel, (call) async {
          if (call.method == 'headlessWebView') {
            recordedArgs = call.arguments as Map<Object?, Object?>;
            return jsonEncode({
              'body': '<html>ok</html>',
              'finalUrl': 'https://books.example/done',
              'cookies': 'a=1',
            });
          }
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(sourceScriptChannel, null),
        );

        final runtime = AndroidSourceScriptRuntime();
        if (!runtime.available) return;
        final result = await runtime.runHeadlessWebView(
          const HeadlessWebViewRequest(
            sourceKey: '0123',
            url: 'https://books.example/page',
            js: 'document.title',
            delayMs: 200,
            sourceRegex: r'\.mp4',
            seedCookies: ['s=1'],
          ),
          SearchCancellation(),
        );
        expect(recordedArgs?['sourceKey'], '0123');
        expect(recordedArgs?['delayMs'], 200);
        expect(result.body, '<html>ok</html>');
        expect(result.cookies, 'a=1');
      },
    );
  });

  group('Unified SourceLoginSheet widget for Legado RowUi', () {
    testWidgets(
      'renders select, toggle, text, password, and button with long-press and loginHeader menu',
      (tester) async {
        final secretStore = MemorySourceSecretStore();
        final store = SourceSessionStore(secrets: secretStore);
        final transport = _FakeTransport();
        final capturedActions = <(String?, bool, Map<String, String>)>[];

        final source = _legadoSource({
          'loginUi': [
            {
              'name': '账号',
              'type': 'text',
              'style': {'layout_flexBasisPercent': 0.5},
            },
            {
              'name': '密码',
              'type': 'password',
              'style': {'layout_flexBasisPercent': 0.5},
            },
            {
              'name': '线路',
              'type': 'select',
              'chars': ['线路一', '线路二'],
              'default': '线路一',
            },
            {
              'name': '自动签到',
              'type': 'toggle',
              'default': 'false',
            },
            {
              'name': '测试按钮',
              'type': 'button',
              'action': 'checkBtn(isLongClick)',
            },
          ],
          'loginUrl': '@js:function login() {}',
        });

        await store.putLoginHeader(source, {'X-Auth': 'saved-hdr'});

        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, bridge) async {
            final joined = scripts.join('\n') + expression;
            final isLong = joined.contains('var isLongClick = true');
            final isCheck = expression.contains('checkBtn');
            capturedActions.add((
              isCheck ? 'checkBtn' : 'login',
              isLong,
              {},
            ));
            return {
              '__inkBoxScriptEnvelope': true,
              'value': true,
              'mut': {
                'loginInfo': {'账号': 'alice_updated'},
              },
              'ui': {
                'toasts': [isLong ? '长按触发' : '点击触发'],
                'updatedLoginData': {'账号': 'alice_updated'},
              },
            };
          },
        );
        final engine = LegadoEngine(transport, runtime, sessionStore: store);
        final spec = SourceLogin.fromSource(source);

        bool? accepted;
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            theme: InkBoxTheme.light(),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    accepted = await showSourceLoginSheet(
                      context,
                      source: source,
                      engine: engine,
                      spec: spec,
                      sessionStore: store,
                    );
                  },
                  child: const Text('打开登录'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开登录'));
        await tester.pumpAndSettle();

        expect(find.text('线路一'), findsOneWidget);
        expect(find.text('线路二'), findsOneWidget);
        expect(find.byType(Switch), findsOneWidget);

        // Select second line pill and toggle switch.
        await tester.tap(find.text('线路二'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(Switch));
        await tester.pumpAndSettle();

        // Long-press the button row -> triggers isLongClick: true and upLoginData.
        await tester.longPress(find.text('测试按钮'));
        await tester.pumpAndSettle();
        expect(capturedActions.last.$2, isTrue);
        expect(find.text('长按触发'), findsOneWidget);
        expect(find.text('alice_updated'), findsOneWidget);

        // Inspect loginHeader from overflow menu.
        await tester.tap(find.byTooltip('更多选项'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('查看登录请求头'));
        await tester.pumpAndSettle();
        expect(find.textContaining('saved-hdr'), findsOneWidget);
        await tester.tap(find.text('关闭'));
        await tester.pumpAndSettle();

        // Save button executes login() and closes returning true.
        await tester.tap(find.byTooltip('保存'));
        await tester.pumpAndSettle();
        expect(accepted, isTrue);
      },
    );

    test(
      'sanitizes annotated bookSourceUrl and resolves bare JS loginUi viewName',
      () async {
        final transport = _FakeTransport()
          ..nextBody = '<ul><li><a href="/b/1">书名</a></li></ul>';
        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, bridge) async {
            if (expression.contains('ASW_label(0)')) {
              return '线路: 主站';
            }
            return '';
          },
        );
        final source = _legadoSource(
          {
            'bookSourceName': '标注域名测试',
            'bookSourceUrl': 'https://books.example（自编+修复搜索）',
            'searchUrl': '/search?q={{key}}',
            'loginUi': [
              {
                'name': '站源1',
                'viewName': 'ASW_label(0)',
                'type': 'button',
                'action': 'switchLine()',
              },
            ],
            'loginUrl': 'function ASW_label(idx) { return "线路: 主站"; }',
            'ruleSearch': {
              'bookList': 'li',
              'name': 'a@text',
              'bookUrl': 'a@href',
            },
          },
          url: 'https://books.example（自编+修复搜索）',
        );
        final engine = LegadoEngine(transport, runtime);
        final evaluated = await engine.evaluateLoginUi(
          source,
          SearchCancellation(),
        );
        expect(evaluated.single.displayName, '线路: 主站');

        final loginSpec = SourceLogin.fromSource(source);
        expect(loginSpec.fields.single.viewName, 'ASW_label(0)');
        expect(loginSpec.dynamicUi, isFalse);

        await engine.search(source, 'test', 1, SearchCancellation());
        expect(transport.requests.single.uri.toString(), 'https://books.example/search?q=test');
      },
    );

    testWidgets(
      'showSourceLoginSheet evaluates bare JS button labels and handles captcha prompt',
      (tester) async {
        final transport = _FakeTransport();
        String? capturedCode;
        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, bridge) async {
            if (expression.contains('ASW_label(0)')) {
              return '切换节点：高速';
            }
            if (expression.contains('runCaptcha()')) {
              capturedCode = await bridge!(
                'legado.getVerificationCode',
                ['data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='],
              ) as String?;
              return {
                '__inkBoxScriptEnvelope': true,
                'value': true,
                'mut': <String, Object?>{},
                'ui': {
                  'toasts': <String>['验证码已提交'],
                },
              };
            }
            return {
              '__inkBoxScriptEnvelope': true,
              'value': true,
              'mut': <String, Object?>{},
              'ui': <String, Object?>{},
            };
          },
        );
        final source = _legadoSource({
          'bookSourceName': '验证码测试',
          'bookSourceUrl': 'https://books.example',
          'loginUi': [
            {'name': 'ASW_label(0)', 'type': 'button', 'action': 'runCaptcha()'},
          ],
          'loginUrl': 'function ASW_label(i) { return "切换节点：高速"; } function runCaptcha() {}',
        });
        final engine = LegadoEngine(transport, runtime);
        final spec = SourceLogin.fromSource(source);

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            theme: InkBoxTheme.light(),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showSourceLoginSheet(
                    context,
                    source: source,
                    engine: engine,
                    spec: spec,
                  ),
                  child: const Text('打开'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('打开'));
        await tester.pumpAndSettle();
        expect(find.text('切换节点：高速'), findsOneWidget);

        await tester.tap(find.text('切换节点：高速'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.enterText(find.byType(TextField).last, '4927');
        await tester.tap(find.text('确定'));
        await tester.pumpAndSettle();

        expect(capturedCode, '4927');
        expect(find.text('验证码已提交'), findsOneWidget);
      },
    );

    test(
      'QingyueBridge supports subdomains, cache loginInfo, version, toast, base64 startBrowser and analytics skip',
      () async {
        final transport = _FakeTransport()..nextBody = 'ok-subdomain';
        final bridge = QingyueBridge(transport);
        final toasts = <String>[];
        String? decodedBrowserHtml;
        String? browserTitle;

        final runtime = _FakeWebRuntime(
          onRun: (scripts, expression, handler) async {
            if (handler == null) return null;
            if (expression.contains('getfinds')) {
              return jsonEncode([
                {'title': '推荐', 'url': 'rec', 'type': 0},
              ]);
            }
            if (!expression.contains('openSettings()')) return null;
            expect(await handler('version', const []), '1.0.0');
            expect(await handler('buildNumber', const []), '1024');
            await handler('cache.putLoginInfo', [
              jsonEncode({'token': 'abc'}),
            ]);
            final cached = await handler('cache.getLoginInfo', const []);
            expect(jsonDecode('$cached'), {'token': 'abc'});
            await handler('cache.set', ['gyks_variable', '{"线路":"v1"}']);
            await handler('showToast', ['版本正常']);
            final htmlPayload = base64Encode(utf8.encode('<html><body>设置页</body></html>'));
            final out = await handler('startBrowser', [
              'data:text/html;base64,$htmlPayload',
              '书源设置',
            ]);
            expect(out, contains('设置页'));
            final sub = await handler('http', [
              'GET',
              'https://v1.books.example/ping',
            ]);
            expect((sub as Map)['data'], 'ok-subdomain');
            await expectLater(
              handler('http', ['GET', 'https://other.example/leak']),
              throwsA(isA<SourceException>()),
            );
            return true;
          },
        );
        final engine = QingyueEngine(runtime, bridge);
        final qySource = OnlineSource(
          id: 202,
          engine: 'qingyue',
          identity: 'https://vip.books.example',
          name: '清阅聚合',
          sourceUrl: 'https://vip.books.example#聚合',
          sourceGroup: '测试',
          original: jsonEncode({
            'bookSourceName': '清阅聚合',
            'bookSourceUrl': 'https://vip.books.example',
          }),
          sourceHtml: '''
            <html><body>
              <script type="module" src="https://static.cloudflareinsights.com/beacon.min.js/vcd15cba"></script>
              <script>function getfinds(){ return []; }</script>
            </body></html>
          ''',
          revision: 1,
          enabled: true,
          discoverEnabled: true,
          searchable: true,
          discoverable: true,
        );

        final discoveries = await engine.discoverEntries(
          qySource,
          SearchCancellation(),
        );
        expect(discoveries.single.title, '推荐');

        final result = await engine.loginFormAction(
          qySource,
          const {'user': ''},
          SearchCancellation(),
          action: 'openSettings()',
          onToast: toasts.add,
          onBrowser: (url, title, {html, header}) async {
            browserTitle = title;
            decodedBrowserHtml = html;
            return '<html><body><span>已保存：</span>$html</body></html>';
          },
        );
        expect(result, isTrue);
        expect(toasts, ['版本正常']);
        expect(browserTitle, '书源设置');
        expect(decodedBrowserHtml, contains('设置页'));
        expect(
          await bridge.handler(qySource, SearchCancellation())('cache.get', [
            'gyks_variable',
          ]),
          '{"线路":"v1"}',
        );
        expect(
          transport.requests.single.uri.toString(),
          'https://v1.books.example/ping',
        );
        // Non-login discover handler should allow showToast without throwing.
        final discoverHandler = bridge.handler(qySource, SearchCancellation());
        expect(await discoverHandler('showToast', ['加载中']), isFalse);
        expect(
          sameSourceSiteHttps(
            Uri.parse('https://vip.qingtian618.com'),
            Uri.parse('https://v1.qingtian618.com'),
          ),
          isTrue,
        );
        expect(
          sameSourceSiteHttps(
            Uri.parse('https://foo.com.cn'),
            Uri.parse('https://bar.com.cn'),
          ),
          isFalse,
        );
        expect(
          sameSourceSiteHttps(
            Uri.parse('http://v1.qingtian618.com'),
            Uri.parse('https://vip.qingtian618.com'),
          ),
          isFalse,
        );
      },
    );

    test(
      'AndroidSourceScriptRuntime wraps cache.get null->"" and lets JS fail over failed http mirror',
      () async {
        const scriptChannel = MethodChannel('inkbox/source_script');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        String? capturedProgram;
        messenger.setMockMethodCallHandler(scriptChannel, (call) async {
          if (call.method == 'run') {
            final args = Map<String, Object?>.from(call.arguments as Map);
            final id = args['id'] as String;
            capturedProgram = args['script'] as String?;
            // 1. Simulate JS calling http mirror #1 -> throws SourceException(network).
            final failReply = await messenger.handlePlatformMessage(
              scriptChannel.name,
              scriptChannel.codec.encodeMethodCall(
                MethodCall('dispatch', {
                  'id': id,
                  'payload': jsonEncode({
                    'name': 'http',
                    'args': ['GET', 'https://v1.books.example/cfg'],
                  }),
                }),
              ),
              (_) {},
            );
            final decodedFail = jsonDecode(
              scriptChannel.codec.decodeEnvelope(failReply!) as String,
            ) as Map;
            expect(decodedFail['error'], contains('Mirror down'));
            // 2. JS catches error and calls http mirror #2 -> succeeds.
            final okReply = await messenger.handlePlatformMessage(
              scriptChannel.name,
              scriptChannel.codec.encodeMethodCall(
                MethodCall('dispatch', {
                  'id': id,
                  'payload': jsonEncode({
                    'name': 'http',
                    'args': ['GET', 'https://v2.books.example/cfg'],
                  }),
                }),
              ),
              (_) {},
            );
            final decodedOk = jsonDecode(
              scriptChannel.codec.decodeEnvelope(okReply!) as String,
            ) as Map;
            expect(decodedOk['value'], 'ok-v2');
            return jsonEncode({'value': 'recovered'});
          }
          return null;
        });
        addTearDown(() => messenger.setMockMethodCallHandler(scriptChannel, null));

        final out = await _MockChannelSourceScriptRuntime().run(
          scripts: const <String>[],
          expression: '1',
          cancel: SearchCancellation(),
          bridge: (name, args) async {
            if (name == 'http' && '${args[1]}'.contains('v1.')) {
              throw const SourceException(SourceErrorKind.network, 'Mirror down');
            }
            return 'ok-v2';
          },
        );
        expect(out, 'recovered');
        expect(
          capturedProgram,
          contains("name === 'cache.get' && value == null ? '' : value"),
        );
      },
    );
  });
}

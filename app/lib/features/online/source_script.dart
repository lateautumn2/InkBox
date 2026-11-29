import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:charset/charset.dart' show gbk;
import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_login.dart';
import 'source_session_store.dart';
import 'source_transport.dart';
import 'source_webview.dart';

typedef SourceHandler = Future<Object?> Function(String, List<dynamic>);

abstract interface class SourceHeadlessWebViewRunner {
  Future<HeadlessWebViewResult> runHeadlessWebView(
    HeadlessWebViewRequest request,
    SearchCancellation cancel,
  );
}

abstract class SourceScriptRuntime {
  bool get available;
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  });
}

class AndroidSourceScriptRuntime
    implements SourceScriptRuntime, SourceHeadlessWebViewRunner {
  AndroidSourceScriptRuntime() {
    if (available) _channel.setMethodCallHandler(_dispatch);
  }

  static const _channel = sourceScriptChannel;
  static final _active = <String, SourceHandler>{};
  // SourceScriptHost owns a single pool for both engines and all operations.
  static const _maxWebViews = 5;
  static const _maxBridgeCalls = 200;
  static const _maxUtilityBridgeCalls = 20000;
  static const _localUtilityHandlers = <String>{
    'base64encode',
    'base64decode',
    'utf8ToGbkUrlEncoded',
    'htmlToText',
    'toTraditional',
    'toSimplified',
    'log',
    'text',
    'legado.md5',
    'legado.base64Encode',
    'legado.base64Decode',
  };
  static var _inUse = 0;
  static final _waiting = Queue<Completer<void>>();

  static Future<void> _acquire(SearchCancellation cancel) async {
    cancel.check();
    if (_inUse < _maxWebViews) {
      _inUse++;
      return;
    }
    final waiter = Completer<void>();
    _waiting.addLast(waiter);
    final detach = cancel.listen(() {
      if (_waiting.remove(waiter)) {
        waiter.completeError(
          const SourceException(SourceErrorKind.cancelled, 'Request cancelled'),
        );
      }
    });
    try {
      await waiter.future;
    } finally {
      detach();
    }
  }

  static void _release() {
    if (_waiting.isEmpty) {
      _inUse--;
    } else {
      _waiting.removeFirst().complete();
    }
  }

  @override
  bool get available => Platform.isAndroid || Platform.isWindows;

  @override
  Future<HeadlessWebViewResult> runHeadlessWebView(
    HeadlessWebViewRequest request,
    SearchCancellation cancel,
  ) async {
    if (!available) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Source WebView requires Android or Windows WebView runtime',
      );
    }
    await _acquire(cancel);
    try {
      cancel.check();
      final random = Random.secure();
      final id = List.generate(
        18,
        (_) => random.nextInt(256),
      ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
      final stop = cancel.listen(() {
        unawaited(
          _channel
              .invokeMethod<void>('cancel', {'id': id})
              .catchError((Object _) {}),
        );
      });
      try {
        final raw = await _channel.invokeMethod<String>('headlessWebView', {
          'id': id,
          'sourceKey': request.sourceKey,
          if (request.url != null) 'url': request.url,
          if (request.html != null) 'html': request.html,
          if (request.js != null) 'js': request.js,
          'delayMs': request.delayMs,
          if (request.sourceRegex != null) 'sourceRegex': request.sourceRegex,
          if (request.overrideUrlRegex != null)
            'overrideUrlRegex': request.overrideUrlRegex,
          if (request.headers.isNotEmpty) 'headers': request.headers,
          if (request.userAgent != null) 'userAgent': request.userAgent,
          if (request.seedCookies.isNotEmpty)
            'seedCookies': request.seedCookies,
          'timeoutMs': request.timeoutMs,
        });
        cancel.check();
        return HeadlessWebViewResult.fromJsonString(raw ?? '');
      } on MissingPluginException {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Source WebView bridge unavailable',
        );
      } on PlatformException catch (error) {
        final kind = SourceErrorKind.values
            .where((kind) => kind.name == error.code)
            .firstOrNull;
        throw SourceException(
          kind ?? SourceErrorKind.network,
          error.message ?? error.code,
        );
      } finally {
        stop();
      }
    } finally {
      _release();
    }
  }

  static Future<String> _dispatch(MethodCall call) async {
    final args = Map<String, dynamic>.from(call.arguments as Map);
    final handler = _active[args['id']];
    if (call.method != 'dispatch' || handler == null) {
      return jsonEncode({'error': 'Source bridge is closed'});
    }
    final payload = sourceMap(jsonDecode(args['payload'] as String));
    try {
      return jsonEncode({
        'value': await handler(
          sourceString(payload['name']),
          payload['args'] as List<dynamic>,
        ),
      });
    } catch (error) {
      return jsonEncode({'error': error.toString()});
    }
  }

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async {
    if (!available) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Source JavaScript requires Android WebView',
      );
    }
    await _acquire(cancel);
    try {
      cancel.check();
      return await _runInSlot(scripts, expression, body, bridge, cancel);
    } finally {
      _release();
    }
  }

  Future<Object?> _runInSlot(
    List<String> scripts,
    String expression,
    String body,
    SourceHandler? bridge,
    SearchCancellation cancel,
  ) async {
    final random = Random.secure();
    final id = List.generate(
      18,
      (_) => random.nextInt(256),
    ).map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
    final runCancel = SearchCancellation();
    final stop = cancel.listen(() {
      runCancel.cancel();
      unawaited(
        _channel
            .invokeMethod<void>('cancel', {'id': id})
            .catchError((Object _) {}),
      );
    });
    SourceException? bridgeFailure;
    SourceException? handledGetFailure;
    var calls = 0;
    var utilityCalls = 0;
    _active[id] = Zone.current.bindBinaryCallback((
      String name,
      List<dynamic> args,
    ) async {
      runCancel.check();
      try {
        final overBudget = _localUtilityHandlers.contains(name)
            ? ++utilityCalls > _maxUtilityBridgeCalls
            : ++calls > _maxBridgeCalls;
        if (bridge == null || overBudget) {
          throw SourceException(
            SourceErrorKind.unsupported,
            'Unavailable source bridge or budget exceeded: $name',
          );
        }
        return await bridge(name, args);
      } on SourceException catch (error) {
        final isRetryableFetch =
            const {'legado.get', 'legado.post', 'legado.ajax', 'http'}
                .contains(name) &&
            (error.kind == SourceErrorKind.network ||
                error.kind == SourceErrorKind.timeout ||
                error.kind == SourceErrorKind.verification);
        if (isRetryableFetch) {
          // Scripts can catch a failed backup-host/optional fetch and fail over
          // to another endpoint or static fallback.
          handledGetFailure = error;
        } else {
          bridgeFailure ??= error;
        }
        rethrow;
      } catch (_) {
        final error = SourceException(
          SourceErrorKind.invalid,
          'Invalid source bridge call: $name',
        );
        bridgeFailure ??= error;
        throw error;
      }
    });
    try {
      final data = await _channel.invokeMethod<String>('run', {
        'id': id,
        'script': _program(scripts, expression, body),
        'hasBridge': bridge != null,
      });
      cancel.check();
      if (bridgeFailure != null) throw bridgeFailure!;
      final message = sourceMap(jsonDecode(data ?? '{}'));
      final error = message['error'];
      if (error != null) {
        if (handledGetFailure != null &&
            error.toString().contains(handledGetFailure!.message)) {
          throw handledGetFailure!;
        }
        throw SourceException(
          SourceErrorKind.invalid,
          'Source JavaScript: $error',
        );
      }
      return message['value'];
    } on MissingPluginException {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Android WebView bridge unavailable',
      );
    } on PlatformException catch (error) {
      final kind = SourceErrorKind.values
          .where((kind) => kind.name == error.code)
          .firstOrNull;
      throw SourceException(
        kind ?? SourceErrorKind.invalid,
        error.message ?? error.code,
      );
    } finally {
      _active.remove(id);
      stop();
      runCancel.cancel();
    }
  }

  static String _program(
    List<String> scripts,
    String expression,
    String body,
  ) =>
      '''
(async () => {
  const send = window.__InkBoxHost.send.bind(window.__InkBoxHost);
  const pending = new Map();
  const initial = [];
  let seq = 0;
  window.__inkReply = (id, output) => {
    const handler = pending.get(id);
    pending.delete(id);
    if (!handler) return;
    const reply = JSON.parse(output);
    if (reply.error) handler[1](new Error(reply.error)); else handler[0](reply.value);
  };
  window.flutter_inappwebview = {callHandler: (name, ...args) => {
    const id = ++seq;
    const result = new Promise((resolve, reject) => pending.set(id, [
      (value) => resolve(name === 'cache.get' && value == null ? '' : value),
      reject,
    ]));
    if (name === 'CookieJar') initial.push(result);
    send(JSON.stringify({type:'bridge', seq:id, name, args}));
    return result;
  }};
  try {
    if (!document.body?.hasAttribute('data-inkbox-source')) throw Error('Source document initialization failed');
    for (const name of ['RTCPeerConnection', 'webkitRTCPeerConnection', 'WebTransport']) {
      Object.defineProperty(window, name, {value:undefined, writable:false, configurable:false});
    }
    document.body.innerHTML = ${jsonEncode(body)};
    let scriptError;
    window.addEventListener('error', event => { scriptError = event.message; });
    for (const code of ${jsonEncode(scripts)}) {
      const script = document.createElement('script');
      script.textContent = code;
      document.head.appendChild(script);
      script.remove();
      if (scriptError) throw new Error(scriptError);
    }
    window.dispatchEvent(new Event('flutterInAppWebViewPlatformReady'));
    await Promise.all(initial);
    const value = await (0, eval)(${jsonEncode(expression)});
    send(JSON.stringify({type:'done', value}));
  } catch (error) {
    send(JSON.stringify({type:'done', error: String(error).slice(0, 500)}));
  }
})();
''';
}

String htmlReadingText(String markup) {
  final fragment = html.parseFragment(markup);
  for (final tag in fragment.querySelectorAll(
    'script,style,iframe,noscript,template,img',
  )) {
    tag.remove();
  }
  for (final tag in fragment.querySelectorAll(
    'br,p,div,section,li,blockquote,h1,h2,h3',
  )) {
    tag.append(html.parseFragment('\n'));
    if (tag.localName == 'br') tag.replaceWith(html.parseFragment('\n'));
  }
  return (fragment.text ?? '').replaceAll('\u00a0', ' ').trim();
}

final _htmlTagPattern = RegExp(
  r'<(?:p|br|div|section|li|span|h[1-6]|blockquote)\b',
  caseSensitive: false,
);

/// Decodes markup into plain reading text only when block/inline HTML tags exist.
String htmlReadingTextIfTagged(String text) =>
    _htmlTagPattern.hasMatch(text) ? htmlReadingText(text) : text;

class QingyueBridge {
  QingyueBridge(this.transport, {this.sessionStore, this.runtime});
  final SourceTransport transport;
  final SourceSessionStore? sessionStore;
  final SourceScriptRuntime? runtime;
  final _state = <(int, int), _QingyueState>{};

  static bool _sameSiteHttps(Uri a, Uri b) => sameSourceSiteHttps(a, b);

  void clearLogin(OnlineSource source) {
    _state.remove((source.id, source.revision));
    final store = sessionStore;
    if (store != null) {
      unawaited(store.clearAuth(source));
    }
  }

  Future<void> ensureRestored(OnlineSource source) async {
    final store = sessionStore;
    if (store == null) return;
    await store.ensureLoaded(source);
    final stored = _sourceState(source);
    if (stored.restoredFromStore) return;
    stored.restoredFromStore = true;
    final cookiesByHost = store.allCookiesByHostSync(source);
    final baseUri = qingyueFormOrigin(source);
    var restoredAnyCookie = false;
    for (final entry in cookiesByHost.entries) {
      final hostUri = Uri.tryParse('https://${entry.key}/');
      if (hostUri == null || entry.value.isEmpty) continue;
      for (final cookieEntry in entry.value.entries) {
        stored.setCookie(hostUri, '${cookieEntry.key}=${cookieEntry.value}');
        restoredAnyCookie = true;
      }
      if (baseUri != null && sameSourceSiteHttps(hostUri, baseUri)) {
        stored.accountOrigin ??= baseUri;
      }
    }
    if (restoredAnyCookie) {
      stored.cookieJar = true;
      if (baseUri != null) stored.accountOrigin ??= baseUri;
    }
    for (final entry in store.allKvSync(source).entries) {
      if (!entry.key.startsWith('qy_')) continue;
      final cacheKey = entry.key.substring(3);
      if (cacheKey == 'LoginInfo') continue;
      stored.cache[cacheKey] = entry.value;
      if (baseUri != null &&
          _LoginSessionValues.tokenKeys.contains(cacheKey) &&
          entry.value.isNotEmpty) {
        stored.accountOrigin ??= baseUri;
      }
    }
  }

  _QingyueState _sourceState(OnlineSource source) {
    _state.removeWhere(
      (key, _) => key.$1 == source.id && key.$2 != source.revision,
    );
    return _state.putIfAbsent((source.id, source.revision), _QingyueState.new);
  }

  bool consumeRefreshExplore(OnlineSource source) {
    final state = _sourceState(source);
    final requested = state.refreshExploreRequested;
    state.refreshExploreRequested = false;
    return requested;
  }

  SourceHandler handler(
    OnlineSource source,
    SearchCancellation cancel, {
    void Function(SourceVerificationRequired)? onVerification,
    void Function(String)? onToast,
    bool quiet = false,
  }) => _handler(
    source,
    cancel,
    _sourceState(source),
    onVerification: onVerification,
    onToast: onToast,
    quiet: quiet,
  );

  ({SourceHandler handler, void Function() commit}) beginLogin(
    OnlineSource source,
    SearchCancellation cancel,
    Map<String, String> fields, {
    bool isAction = false,
    void Function(String)? onToast,
    Future<String?> Function(String url, String title, {String? html, String? header})?
        onBrowser,
  }) {
    final origin = qingyueFormOrigin(source);
    if (!source.enabled || origin == null) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'No declared HTTPS login origin',
      );
    }
    final stored = _sourceState(source);
    final temporary = _QingyueState()
      ..accountOrigin = origin
      ..cookieJar = stored.cookieJar
      ..cache.addAll(stored.cache)
      ..cache['LoginInfo'] = jsonEncode(fields);
    for (final entry in stored.cookies.entries) {
      temporary.cookies[entry.key] = Map.of(entry.value);
    }
    final issued = _LoginSessionValues();
    return (
      handler: _handler(
        source,
        cancel,
        temporary,
        login: issued,
        quiet: true,
        onToast: onToast,
        onBrowser: onBrowser,
      ),
      commit: () {
        cancel.check();
        if (!identical(_state[(source.id, source.revision)], stored)) return;
        // Persist website-issued cookies (including script cookie.set/setcookie)
        // and safe session tokens/settings without leaking LoginInfo credentials.
        final persistActionSettings =
            isAction && fields.values.every((value) => value.isEmpty);
        for (final entry in temporary.cache.entries) {
          if (entry.key == 'LoginInfo') continue;
          final isTokenKey = _LoginSessionValues.tokenKeys.contains(entry.key) &&
              entry.value is String &&
              (entry.value as String).isNotEmpty &&
              !fields.values.contains(entry.value);
          final isSafeSettingKey =
              persistActionSettings || _LoginSessionValues.settingKeys.contains(entry.key);
          if (isTokenKey || isSafeSettingKey) {
            if (isTokenKey) issued.tokens.add(entry.value as String);
            stored.cache[entry.key] = entry.value;
            final store = sessionStore;
            if (store != null && entry.value is String) {
              unawaited(
                store.putKv(source, 'qy_${entry.key}', entry.value as String),
              );
            }
          }
        }
        for (final key in issued.removedKeys) {
          if (key == 'LoginInfo' || temporary.cache.containsKey(key)) continue;
          stored.cache.remove(key);
          final store = sessionStore;
          if (store != null) {
            unawaited(store.putKv(source, 'qy_$key', null));
          }
        }
        for (final originKey in issued.removedCookieOrigins) {
          stored.cookies.remove(originKey);
          final uri = Uri.tryParse(originKey);
          final store = sessionStore;
          if (uri != null && store != null) {
            unawaited(store.removeCookie(source, uri));
          }
        }
        final submitted = fields.values.where((v) => v.isNotEmpty).toSet();
        final allIssuedCookies = <(Uri, String)>[
          ...issued.cookies,
          for (final entry in issued.scriptCookies)
            if (!_leaksSubmittedCookie(entry.$2, submitted)) entry,
        ];
        for (final (uri, cookie) in allIssuedCookies) {
          stored.setCookie(uri, cookie);
          final store = sessionStore;
          if (store != null) {
            unawaited(store.replaceCookie(source, uri, cookie));
          }
        }
        final hasTokens = stored.cache.keys.any(_LoginSessionValues.tokenKeys.contains);
        if (allIssuedCookies.isNotEmpty || hasTokens) {
          stored.accountOrigin = origin;
          stored.cookieJar = temporary.cookieJar || allIssuedCookies.isNotEmpty;
        }
      },
    );
  }

  SourceHandler _handler(
    OnlineSource source,
    SearchCancellation cancel,
    _QingyueState state, {
    void Function(SourceVerificationRequired)? onVerification,
    _LoginSessionValues? login,
    bool quiet = false,
    void Function(String)? onToast,
    Future<String?> Function(String url, String title, {String? html, String? header})?
        onBrowser,
  }) {
    bool isDeclaredExternalHost(Uri uri) {
      if (login != null) return false;
      final host = uri.host.toLowerCase();
      if (host.isEmpty) return false;
      final pattern = RegExp(
        '(?:^|[^a-z0-9.\\-])${RegExp.escape(host)}(?:\$|[^a-z0-9.\\-])',
        caseSensitive: false,
      );
      return pattern.hasMatch(source.sourceHtml ?? '') ||
          pattern.hasMatch(source.original);
    }

    Uri checkedUri(String input, {bool allowDeclaredBareHost = false}) {
      final raw = input.trim();
      final candidate = allowDeclaredBareHost && !raw.contains('://') && raw.contains('.')
          ? 'https://$raw'
          : raw;
      final uri = publicSourceUri(candidate);
      if (state.accountOrigin != null &&
          !_sameSiteHttps(uri, state.accountOrigin!) &&
          !isDeclaredExternalHost(uri)) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Login is restricted to the source HTTPS origin',
        );
      }
      return uri;
    }

    Uri? cookieLookupUri(String input) {
      final raw = input.trim();
      final candidate = !raw.contains('://') && raw.contains('.')
          ? 'https://$raw'
          : raw;
      final uri = Uri.tryParse(candidate);
      if (uri == null ||
          !const {'http', 'https'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        return null;
      }
      if (state.accountOrigin != null &&
          !_sameSiteHttps(uri, state.accountOrigin!) &&
          !isDeclaredExternalHost(uri)) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Login is restricted to the source HTTPS origin',
        );
      }
      return uri;
    }

    return (name, args) async {
      String arg(int i) => i < args.length ? sourceString(args[i]) : '';
      Object? at(int i) => i < args.length ? args[i] : null;
      final str = arg(0);
      cancel.check();
      switch (name) {
        case 'CookieJar':
          state.cookieJar = at(0) == true;
          return true;
        case 'getsourceurl':
          return source.sourceUrl;
        case 'device':
          return Platform.operatingSystem;
        case 'version':
          return '1.0.0';
        case 'buildNumber':
          return '1024';
        case 'id':
          return computeSourceSiteKey(source).substring(0, 16);
        case 'getWebViewUA':
          final storedUa = sessionStore?.getKvSync(source, '_webview_ua');
          if (storedUa != null && storedUa.isNotEmpty) return storedUa;
          return 'Mozilla/5.0 (Linux; Android 15) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36';
        case 'getWidth':
          return 390;
        case 'getHeight':
          return 844;
        case 'getLoginUser':
          return '';
        case 'getsearch':
          return -1;
        case 'getReadBook':
          return null;
        case 'getdurChapterIndex':
          return 0;
        case 'addbook':
        case 'searchbook':
        case 'showvideoplay':
          return false;
        case 'voice':
        case 'getVerificationCode':
          return '';
        case 'log':
        case 'text':
        case 'refreshContent':
        case 'back':
          return null;
        case 'refreshExplore':
          state.refreshExploreRequested = true;
          return null;
        case 'showsvg':
        case 'getsvg':
        case 'addsvg':
        case 'setHtml':
          return '';
        case 'openurl':
          checkedUri(str);
          return false;
        case 'toTraditional':
        case 'toSimplified':
          return str;
        case 'showToast':
        case 'showLongToast':
          if (onToast != null && str.trim().isNotEmpty) {
            onToast(str.trim());
            return true;
          }
          return quiet ? null : false;
        case 'base64encode':
          return base64Encode(utf8.encode(str));
        case 'base64decode':
          return utf8.decode(base64Decode(str));
        case 'utf8ToGbkUrlEncoded':
          return Uri.encodeQueryComponent(
            str,
            encoding: gbk,
          ).replaceAll('+', '%20');
        case 'htmlToText':
          return htmlReadingText(str);
        case 'cache.get':
        case 'cache.allget':
          if (login == null && str == 'LoginInfo') return null;
          return state.cache[str];
        case 'cache.getLoginInfo':
          if (login == null) return '{}';
          return state.cache['LoginInfo'] ?? '{}';
        case 'cache.putLoginInfo':
          if (login == null) return false;
          final rawInfo = at(0) is Map ? jsonEncode(at(0)) : str;
          state.cache['LoginInfo'] = rawInfo;
          return true;
        case 'cache.remove':
        case 'cache.allremove':
          state.cache.remove(str);
          login?.removedKeys.add(str);
          if (login == null) {
            unawaited(sessionStore?.putKv(source, 'qy_$str', null));
          }
          return null;
        case 'cache.set':
        case 'cache.allset':
          if (login == null && str == 'LoginInfo') return false;
          if (state.cache.length >= 128 && !state.cache.containsKey(str) ||
              jsonEncode(at(1)).length > 16384 ||
              str.length > 512) {
            throw const SourceException(
              SourceErrorKind.unsupported,
              'Source cache budget exceeded',
            );
          }
          state.cache[str] = at(1);
          login?.removedKeys.remove(str);
          if (login == null && str != 'LoginInfo') {
            final persisted = at(1) is String
                ? at(1) as String
                : jsonEncode(at(1));
            unawaited(sessionStore?.putKv(source, 'qy_$str', persisted));
          }
          return true;
        case 'cookie.get':
          final lookupUri = cookieLookupUri(str);
          if (lookupUri == null) return '';
          return state.cookieHeader(
            lookupUri,
            includeHttpOnly: state.accountOrigin == null,
          );
        case 'cookie.remove':
          final rawTarget = str.trim();
          final candidate = !rawTarget.contains('://') && rawTarget.contains('.')
              ? 'https://$rawTarget'
              : rawTarget;
          final parsed = Uri.tryParse(candidate);
          if (parsed != null && parsed.hasScheme) {
            state.cookies.remove(parsed.origin);
            login?.removedCookieOrigins.add(parsed.origin);
          }
          return true;
        case 'cookie.getCookie':
          final lookupUri = cookieLookupUri(str);
          if (lookupUri == null) return '';
          final cookie = state.cookies[lookupUri.origin]?[arg(1)];
          if (state.accountOrigin != null && cookie?.httpOnly == true) {
            return '';
          }
          return cookie?.value ?? '';
        case 'cookie.set':
          final uri = checkedUri(str, allowDeclaredBareHost: true);
          for (final cookie in arg(1).split(';')) {
            final cleanCookie = cookie.trim();
            if (cleanCookie.contains('=')) {
              state.setCookie(uri, cleanCookie);
              login?.scriptCookies.add((uri, cleanCookie));
            }
          }
          return true;
        case 'cookie.setcookie':
          final uri = checkedUri(str, allowDeclaredBareHost: true);
          final cookieLine = '${arg(1)}=${arg(2)}';
          state.setCookie(uri, cookieLine);
          login?.scriptCookies.add((uri, cookieLine));
          return true;
        case 'startBrowser':
        case 'startBrowserDp':
        case 'startBrowserDpwithHtml':
        case 'startBrowserWithShouldOverrideUrlLoading':
          final browserFn = onBrowser;
          if (browserFn == null) {
            if (quiet) return '';
            throw SourceException(
              SourceErrorKind.unsupported,
              'Qingyue bridge handler: $name',
            );
          }
          String targetUrl = str;
          String? inlineHtml;
          String title = arg(1);
          String? headerJson;
          if (name == 'startBrowserDpwithHtml') {
            targetUrl = str;
            inlineHtml = arg(1);
            title = arg(2);
          } else {
            headerJson = args.length > 2 ? arg(2) : null;
            if (targetUrl.startsWith('data:text/html;base64,')) {
              final b64 = targetUrl.substring('data:text/html;base64,'.length);
              inlineHtml = utf8.decode(base64Decode(b64), allowMalformed: true);
              targetUrl = '';
            }
          }
          return (await browserFn(
                targetUrl,
                title,
                html: inlineHtml,
                header: headerJson,
              )) ??
              '';
        case 'webview':
        case 'webviewajax':
          final candidate = runtime;
          final SourceHeadlessWebViewRunner? webRunner =
              candidate is SourceHeadlessWebViewRunner
              ? candidate as SourceHeadlessWebViewRunner
              : null;
          if (webRunner == null) {
            throw SourceException(
              SourceErrorKind.unsupported,
              'Qingyue bridge handler: $name',
            );
          }
          final targetUrl = str.trim().isNotEmpty
              ? checkedUri(str).toString()
              : null;
          final jsArg = name == 'webview' ? arg(1) : null;
          final htmlArg = name == 'webview' ? arg(2) : arg(1);
          final res = await webRunner.runHeadlessWebView(
            HeadlessWebViewRequest(
              sourceKey: computeSourceSiteKey(source),
              url: targetUrl,
              html: htmlArg.isNotEmpty ? htmlArg : null,
              js: jsArg?.isNotEmpty == true ? jsArg : null,
              sourceRegex: name == 'webviewajax'
                  ? arg(4)
                  : (args.length > 6 ? arg(6) : null),
              overrideUrlRegex: name == 'webview' && args.length > 5
                  ? arg(5)
                  : null,
            ),
            cancel,
          );
          return res.matchedUrl ?? res.body;
        case 'http':
          final uri = checkedUri(arg(1));
          final rawHeaders = at(3);
          final headers = <String, String>{
            for (final entry in sourceMap(
              rawHeaders is String && rawHeaders.isNotEmpty
                  ? jsonDecode(rawHeaders)
                  : rawHeaders,
            ).entries)
              entry.key.toLowerCase(): sourceString(entry.value),
          };
          if (arg(5).isNotEmpty) {
            headers.putIfAbsent('content-type', () => arg(5));
          }
          final cookies = state.cookieJar ? state.cookieHeader(uri) : '';
          if (cookies.isNotEmpty) headers.putIfAbsent('cookie', () => cookies);
          final allowedOrigin =
              state.accountOrigin != null && _sameSiteHttps(uri, state.accountOrigin!)
              ? state.accountOrigin
              : null;
          final request = SourceRequest(
            uri,
            source: source,
            allowedOrigin: allowedOrigin,
            method: str,
            headers: headers,
            body: arg(2).isEmpty ? null : arg(2),
            followRedirects: at(4) != false,
            allowHttpErrors: true,
          );
          final response = login == null
              ? await transport.request(request, cancel)
              : await _loginRequest(request, cancel, state, login);
          cancel.check();
          if (state.accountOrigin != null) checkedUri(response.uri.toString());
          final isCfChallenge =
              response.headers['cf-mitigated']?.contains('challenge') == true ||
              ((response.status == 403 || response.status == 503) &&
                  (response.text.contains('__cf_chl_') ||
                      response.text.contains('cf-browser-verification') ||
                      response.text.contains('Just a moment')));
          if (isCfChallenge) {
            final verification = SourceVerificationRequired(
              response.uri,
              method: str.toUpperCase(),
              requestUri: uri,
              headers: headers,
            );
            if (onVerification == null) throw verification;
            onVerification(verification);
          }
          if (login == null && state.cookieJar) {
            for (final cookie
                in response.headers['set-cookie'] ?? const <String>[]) {
              state.setCookie(response.uri, cookie);
            }
          }
          return {
            'method': str.toLowerCase(),
            'body': base64Encode(response.bytes),
            'headers': state.accountOrigin == null
                ? response.headers
                : (Map.of(response.headers)..remove('set-cookie')),
            'statusCode': response.status,
            'statusMessage': response.message,
            'data': response.text,
          };
        default:
          throw SourceException(
            SourceErrorKind.unsupported,
            'Qingyue bridge handler: $name',
          );
      }
    };
  }

  Future<SourceResponse> _loginRequest(
    SourceRequest original,
    SearchCancellation cancel,
    _QingyueState state,
    _LoginSessionValues issued,
  ) async {
    var uri = original.uri;
    var method = original.method.toUpperCase();
    var body = original.body;
    for (var hops = 0; hops <= 5; hops++) {
      cancel.check();
      if (!_sameSiteHttps(uri, original.allowedOrigin!)) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Cross-origin login redirect',
        );
      }
      final headers = Map.of(original.headers);
      if (hops > 0 && state.cookieJar) {
        // Recompute path-scoped cookies before visiting the next page.
        headers.remove('cookie');
        final value = state.cookieHeader(uri);
        if (value.isNotEmpty) headers['cookie'] = value;
      }
      final response = await transport.request(
        SourceRequest(
          uri,
          method: method,
          body: body,
          headers: headers,
          source: original.source,
          allowedOrigin: original.allowedOrigin,
          followRedirects: false,
          allowHttpErrors: true,
        ),
        cancel,
      );
      cancel.check();
      if (response.uri.origin != uri.origin) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Unexpected login response origin',
        );
      }
      issued.record(response, useCookies: state.cookieJar);
      if (state.cookieJar) {
        for (final line in response.headers['set-cookie'] ?? const <String>[]) {
          state.setCookie(response.uri, line);
        }
      }
      final location = response.headers['location']?.firstOrNull;
      if (!original.followRedirects ||
          location == null ||
          !const {301, 302, 303, 307, 308}.contains(response.status)) {
        return response;
      }
      uri = publicSourceUri(response.uri.resolve(location).toString());
      if ((response.status == 303 && method != 'HEAD') ||
          (method == 'POST' &&
              (response.status == 301 || response.status == 302))) {
        method = 'GET';
        body = null;
      }
    }
    throw const SourceException(
      SourceErrorKind.network,
      'Too many login redirects',
    );
  }
}

class _LoginSessionValues {
  static const tokenKeys = {
    'token',
    'access_token',
    'refresh_token',
    'accessToken',
    'refreshToken',
    'qttoken',
    'jwt',
    'sessionid',
    'ssionid',
  };
  static const settingKeys = {
    'gyks_variable',
    'gyks_config',
    'server',
    'selectedServer',
    'variable',
    'tone_id',
    'tab',
    'source_type',
    'explore_source',
  };
  final cookies = <(Uri, String)>[];
  final scriptCookies = <(Uri, String)>[];
  final tokens = <String>{};
  final removedKeys = <String>{};
  final removedCookieOrigins = <String>{};

  void record(SourceResponse response, {required bool useCookies}) {
    if (useCookies) {
      final incoming = response.headers['set-cookie'] ?? const <String>[];
      cookies.addAll(
        incoming
            .where((line) => line.length <= 4096)
            .take(64 - cookies.length)
            .map((line) => (response.uri, line)),
      );
    }
    if (response.text.length > 65536 ||
        !response.text.trimLeft().startsWith('{')) {
      return;
    }
    try {
      final payload = sourceMap(jsonDecode(response.text));
      for (final record in [payload, sourceMap(payload['data'])]) {
        for (final key in tokenKeys) {
          final token = record[key];
          if (token is String &&
              token.length >= 8 &&
              token.length <= 4096 &&
              tokens.length < 32) {
            tokens.add(token);
          }
        }
      }
    } on FormatException {
      // HTML and other response bodies can still establish a cookie session.
    }
  }
}

bool _leaksSubmittedCookie(String cookieLine, Set<String> submitted) {
  if (submitted.isEmpty) return false;
  final eq = cookieLine.indexOf('=');
  if (eq <= 0) return true;
  final value = cookieLine.substring(eq + 1).split(';').first.trim();
  if (value.isEmpty) return false;
  return submitted.contains(value) ||
      submitted.any((secret) => secret.length >= 4 && value.contains(secret));
}

class _QingyueState {
  bool restoredFromStore = false;
  bool refreshExploreRequested = false;
  bool cookieJar = false;
  Uri? accountOrigin;
  final cache = <String, Object?>{};
  final cookies = <String, Map<String, Cookie>>{};

  void setCookie(Uri uri, String value) {
    if (value.length > 4096 ||
        (cookies.length >= 32 && !cookies.containsKey(uri.origin))) {
      return;
    }
    final cookie = Cookie.fromSetCookieValue(value);
    final jar = cookies.putIfAbsent(uri.origin, () => {});
    if (cookie.maxAge != null && cookie.maxAge! <= 0 ||
        cookie.expires?.isBefore(DateTime.now()) == true) {
      jar.remove(cookie.name);
    } else if (jar.length < 64 || jar.containsKey(cookie.name)) {
      cookie.path ??= uri.path.contains('/')
          ? uri.path.substring(0, uri.path.lastIndexOf('/') + 1)
          : '/';
      jar[cookie.name] = cookie;
    }
  }

  String cookieHeader(Uri uri, {bool includeHttpOnly = true}) =>
      (cookies[uri.origin]?.values ?? const <Cookie>[])
          .where(
            (cookie) =>
                (includeHttpOnly || !cookie.httpOnly) &&
                (!cookie.secure || uri.scheme == 'https') &&
                (cookie.expires == null ||
                    cookie.expires!.isAfter(DateTime.now())) &&
                (uri.path.isEmpty ? '/' : uri.path).startsWith(
                  cookie.path ?? '/',
                ),
          )
          .map((cookie) => '${cookie.name}=${cookie.value}')
          .join('; ');
}

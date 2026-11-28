import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/services.dart';
import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_transport.dart';

typedef SourceHandler = Future<Object?> Function(String, List<dynamic>);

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

class AndroidSourceScriptRuntime implements SourceScriptRuntime {
  AndroidSourceScriptRuntime() {
    if (available) _channel.setMethodCallHandler(_dispatch);
  }

  static const _channel = MethodChannel('inkbox/source_script');
  final _active = <String, SourceHandler>{};

  @override
  bool get available => Platform.isAndroid;

  Future<String> _dispatch(MethodCall call) async {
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
    cancel.check();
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
    var calls = 0;
    _active[id] = (name, args) async {
      runCancel.check();
      try {
        if (bridge == null || ++calls > 90) {
          throw SourceException(
            SourceErrorKind.unsupported,
            'Unavailable source bridge or budget exceeded: $name',
          );
        }
        return await bridge(name, args);
      } on SourceException catch (error) {
        bridgeFailure ??= error;
        rethrow;
      } catch (_) {
        final error = SourceException(
          SourceErrorKind.invalid,
          'Invalid source bridge call: $name',
        );
        bridgeFailure ??= error;
        throw error;
      }
    };
    try {
      final data = await _channel.invokeMethod<String>('run', {
        'id': id,
        'script': _program(scripts, expression, body),
      });
      cancel.check();
      if (bridgeFailure != null) throw bridgeFailure!;
      final message = sourceMap(jsonDecode(data ?? '{}'));
      final error = message['error'];
      if (error != null) {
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
    const result = new Promise((resolve, reject) => pending.set(id, [resolve, reject]));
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

class QingyueBridge {
  QingyueBridge(this.transport);
  final SourceTransport transport;
  final _state = <(int, int), _QingyueState>{};

  SourceHandler handler(OnlineSource source, SearchCancellation cancel) {
    _state.removeWhere(
      (key, _) => key.$1 == source.id && key.$2 != source.revision,
    );
    final state = _state.putIfAbsent((
      source.id,
      source.revision,
    ), _QingyueState.new);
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
        case 'getsearch':
          return -1;
        case 'log':
        case 'text':
          return null;
        case 'base64encode':
          return base64Encode(utf8.encode(str));
        case 'base64decode':
          return utf8.decode(base64Decode(str));
        case 'htmlToText':
          return htmlReadingText(str);
        case 'cache.get':
          return state.cache[str];
        case 'cache.remove':
          return state.cache.remove(str);
        case 'cache.set':
          if (state.cache.length >= 128 && !state.cache.containsKey(str) ||
              jsonEncode(at(1)).length > 16384 ||
              str.length > 512) {
            throw const SourceException(
              SourceErrorKind.unsupported,
              'Source cache budget exceeded',
            );
          }
          state.cache[str] = at(1);
          return true;
        case 'cookie.get':
          return state.cookieHeader(publicSourceUri(str));
        case 'cookie.remove':
          state.cookies.remove(publicSourceUri(str).origin);
          return true;
        case 'cookie.getCookie':
          final uri = publicSourceUri(str);
          return state.cookies[uri.origin]?[arg(1)]?.value ?? '';
        case 'cookie.set':
          final uri = publicSourceUri(str);
          for (final cookie in arg(1).split(';')) {
            if (cookie.contains('=')) state.setCookie(uri, cookie.trim());
          }
          return true;
        case 'cookie.setcookie':
          state.setCookie(publicSourceUri(str), '${arg(1)}=${arg(2)}');
          return true;
        case 'http':
          final uri = publicSourceUri(arg(1));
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
          final response = await transport.request(
            SourceRequest(
              uri,
              method: str,
              headers: headers,
              body: arg(2).isEmpty ? null : arg(2),
              followRedirects: at(4) != false,
              allowHttpErrors: true,
            ),
            cancel,
          );
          if (state.cookieJar) {
            for (final cookie
                in response.headers['set-cookie'] ?? const <String>[]) {
              state.setCookie(response.uri, cookie);
            }
          }
          return {
            'method': str.toLowerCase(),
            'body': base64Encode(response.bytes),
            'headers': response.headers,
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
}

class _QingyueState {
  bool cookieJar = false;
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

  String cookieHeader(Uri uri) =>
      (cookies[uri.origin]?.values ?? const <Cookie>[])
          .where(
            (cookie) =>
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

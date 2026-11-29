import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_session_store.dart';
import 'source_transport.dart';
import 'source_webview.dart' as webview;

const sourceSiteChannel = webview.sourceSiteChannel;

String sourceSiteKey(OnlineSource source) => computeSourceSiteKey(source);

/// A manually accepted page can be read once per retry of its source operation.
/// Follow-up verification can carry those pages for the same operation.
class ManualSourcePage {
  ManualSourcePage(this.source, this.uri, this.html, {Uri? requestUri})
    : _requestUri = requestUri ?? uri;
  final OnlineSource source;
  final Uri uri;
  final Uri _requestUri;
  final String html;
  bool _used = false;

  T retry<T>(T Function() action, {SourceVerificationRequired? continuation}) {
    final previous = continuation?.pageReplay;
    final pages = [
      this,
      if (previous is List<ManualSourcePage>)
        for (final page
            in previous
                .where(
                  (page) =>
                      page.source.id == source.id &&
                      page.source.revision == source.revision &&
                      page._requestUri != _requestUri,
                )
                .take(3))
          ManualSourcePage(
            page.source,
            page.uri,
            page.html,
            requestUri: page._requestUri,
          ),
    ];
    return runZoned(action, zoneValues: {sourcePageReplayContext: pages});
  }

  SourceResponse? take(SourceRequest request) {
    if (_used ||
        request.source?.id != source.id ||
        request.source?.revision != source.revision ||
        request.method.toUpperCase() != 'GET' ||
        request.body != null ||
        request.binary ||
        (request.allowedOrigin != null &&
            request.allowedOrigin!.origin != uri.origin) ||
        request.uri.removeFragment() != _requestUri.removeFragment()) {
      return null;
    }
    _used = true;
    return SourceResponse(
      uri,
      html,
      bytes: utf8.encode(html),
      headers: const {
        'content-type': ['text/html; charset=utf-8'],
      },
    );
  }
}

class SourceSiteTransport implements SourceTransport {
  SourceSiteTransport(this.transport, {this.sessionStore});
  final SourceTransport transport;
  final SourceSessionStore? sessionStore;

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    final pages =
        Zone.current[sourcePageReplayContext] as List<ManualSourcePage>?;
    if (pages != null) {
      for (final page in pages) {
        final displayed = page.take(request);
        if (displayed != null) return displayed;
      }
    }
    final source = request.source;
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.android &&
            defaultTargetPlatform != TargetPlatform.windows) ||
        source == null ||
        !request.uri.isScheme('https')) {
      return transport.request(request, cancel);
    }
    var effectiveRequest = request;
    final store = sessionStore;
    if (store != null &&
        (request.allowedOrigin == null ||
            sameSourceSiteHttps(request.uri, request.allowedOrigin!))) {
      await store.ensureLoaded(source);
      cancel.check();
      final loginHeaders = store.getLoginHeaderMapSync(source);
      final storedCookies = store.getCookieMapSync(source, request.uri);
      final webViewUa = store.getKvSync(source, '_webview_ua') ?? '';
      if (loginHeaders.isNotEmpty ||
          storedCookies.isNotEmpty ||
          webViewUa.isNotEmpty) {
        final merged = <String, String>{};
        // Login headers apply first so explicit request/source headers win if needed.
        for (final entry in loginHeaders.entries) {
          if (entry.key.toLowerCase() != 'cookie') {
            merged[entry.key] = entry.value;
          }
        }
        merged.addAll(request.headers);
        final cookiePairs = <String>[
          ...storedCookies.entries.map((e) => '${e.key}=${e.value}'),
          if ((loginHeaders['Cookie'] ?? loginHeaders['cookie'] ?? '').trim().isNotEmpty)
            (loginHeaders['Cookie'] ?? loginHeaders['cookie']!).trim(),
          for (final entry in merged.entries)
            if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty)
              entry.value.trim(),
        ];
        if (cookiePairs.isNotEmpty) {
          merged.removeWhere((k, _) => k.toLowerCase() == 'cookie');
          merged['Cookie'] = _mergeCookieStrings(cookiePairs);
        }
        if (webViewUa.isNotEmpty) {
          if (storedCookies.isNotEmpty) {
            // Clearance and WebView session cookies are bound to the WebView UA.
            merged.removeWhere((k, _) => k.toLowerCase() == 'user-agent');
            merged['User-Agent'] = webViewUa;
          } else if (!merged.keys.any((k) => k.toLowerCase() == 'user-agent')) {
            merged['User-Agent'] = webViewUa;
          }
        }
        effectiveRequest = SourceRequest(
          request.uri,
          source: request.source,
          allowedOrigin: request.allowedOrigin,
          method: request.method,
          body: request.body,
          charset: request.charset,
          headers: merged,
          followRedirects: request.followRedirects,
          allowHttpErrors: request.allowHttpErrors,
          binary: request.binary,
        );
      }
    }
    final jar = _CompositeCookieSession(
      _WebsiteAccount(sourceSiteKey(source), effectiveRequest.uri.origin),
      sessionStore: store,
      source: source,
      allowedOrigin: request.allowedOrigin,
      initialUri: effectiveRequest.uri,
    );
    final network = transport;
    if (network is PublicSourceTransport) {
      return network.request(effectiveRequest, cancel, cookieSession: jar);
    }
    final headers = await jar.headersFor(
      effectiveRequest.uri,
      effectiveRequest.headers,
    );
    cancel.check();
    if (headers == null) return network.request(effectiveRequest, cancel);
    final response = await network.request(
      SourceRequest(
        effectiveRequest.uri,
        source: source,
        allowedOrigin: effectiveRequest.allowedOrigin,
        method: effectiveRequest.method,
        body: effectiveRequest.body,
        charset: effectiveRequest.charset,
        headers: headers,
        followRedirects: effectiveRequest.followRedirects,
        allowHttpErrors: effectiveRequest.allowHttpErrors,
        binary: effectiveRequest.binary,
      ),
      cancel,
    );
    cancel.check();
    final values = response.headers['set-cookie'];
    if (values == null) return response;
    if (response.uri.origin == effectiveRequest.uri.origin) {
      await jar.store(response.uri, values);
      if (store != null) {
        await store.mergeSetCookies(source, response.uri, values, skipHttpOnly: true);
      }
      cancel.check();
    }
    // The account jar is owned by the browser profile, including its HttpOnly
    // cookies. Untrusted rule scripts should only see the page response.
    return SourceResponse(
      response.uri,
      response.text,
      bytes: response.bytes,
      status: response.status,
      message: response.message,
      headers: Map.of(response.headers)..remove('set-cookie'),
    );
  }
}

class _WebsiteAccount implements SourceCookieSession {
  _WebsiteAccount(this.key, this.origin);

  final String key;
  final String origin;
  final _accountNames = <String>{};
  bool _missing = false;

  @override
  Future<Map<String, String>?> headersFor(
    Uri uri,
    Map<String, String> supplied,
  ) async {
    if (_missing || uri.origin != origin) return null;
    final String? cookies;
    try {
      cookies = await sourceSiteChannel.invokeMethod<String>('accountCookies', {
        'key': key,
        'url': uri.toString(),
      });
    } on MissingPluginException {
      _missing = true;
      return null;
    }
    if (cookies == null) return null;
    final current = cookies
        .split(';')
        .map((c) => c.trim())
        .where((c) => c.contains('='))
        .toList();
    _accountNames.addAll(current.map((c) => c.split('=').first.trim()));
    if (_accountNames.isEmpty) return supplied;
    final headers = Map.of(supplied);
    final existing = <String>[];
    headers.removeWhere((name, value) {
      if (name.toLowerCase() != 'cookie') return false;
      existing.addAll(
        value
            .split(';')
            .map((c) => c.trim())
            .where(
              (c) =>
                  c.contains('=') &&
                  !_accountNames.contains(c.split('=').first.trim()),
            ),
      );
      return true;
    });
    final merged = [...existing, ...current];
    if (merged.isNotEmpty) headers['cookie'] = merged.join('; ');
    return headers;
  }

  @override
  Future<void> store(Uri uri, List<String> values) =>
      sourceSiteChannel.invokeMethod<void>('updateAccount', {
        'key': key,
        'url': uri.toString(),
        'values': values,
      });
}

String _mergeCookieStrings(Iterable<String> sources) {
  final map = <String, String>{};
  for (final raw in sources) {
    for (final part in raw.split(';')) {
      final trimmed = part.trim();
      final eq = trimmed.indexOf('=');
      if (eq <= 0) continue;
      final name = trimmed.substring(0, eq).trim();
      final val = trimmed.substring(eq + 1).trim();
      if (name.isNotEmpty) map[name] = val;
    }
  }
  return map.entries.map((e) => '${e.key}=${e.value}').join('; ');
}

class _CompositeCookieSession implements SourceCookieSession {
  _CompositeCookieSession(
    this._primary, {
    required this.sessionStore,
    required this.source,
    required this.allowedOrigin,
    required this.initialUri,
  });

  final _WebsiteAccount _primary;
  final SourceSessionStore? sessionStore;
  final OnlineSource source;
  final Uri? allowedOrigin;
  final Uri initialUri;

  @override
  Future<Map<String, String>?> headersFor(
    Uri uri,
    Map<String, String> supplied,
  ) async {
    final primary = await _primary.headersFor(uri, supplied);
    final s = sessionStore;
    if (s == null) return primary;
    final canShareSiteCookies =
        allowedOrigin == null || sameSourceSiteHttps(uri, allowedOrigin!);
    if (!canShareSiteCookies) return primary;

    final storedMap = s.getCookieMapSync(source, uri);
    final isPrimaryOrigin = uri.origin == _primary.origin;
    String? verifiedMirrorAccountCookies;
    if (!isPrimaryOrigin && !_primary._missing && storedMap.isNotEmpty) {
      try {
        verifiedMirrorAccountCookies = await sourceSiteChannel.invokeMethod<String>(
          'accountCookies',
          {'key': _primary.key, 'url': uri.toString()},
        );
      } on MissingPluginException {
        _primary._missing = true;
      }
    }
    final webViewUa = s.getKvSync(source, '_webview_ua') ?? '';
    final canApplyUa = webViewUa.isNotEmpty &&
        (isPrimaryOrigin ||
            storedMap.isNotEmpty ||
            sameSourceSiteHttps(uri, initialUri));
    if (primary == null &&
        storedMap.isEmpty &&
        (verifiedMirrorAccountCookies == null ||
            verifiedMirrorAccountCookies.isEmpty) &&
        !canApplyUa) {
      return null;
    }
    final out = Map<String, String>.of(primary ?? supplied);
    final cookieParts = <String>[
      if (storedMap.isNotEmpty)
        storedMap.entries.map((e) => '${e.key}=${e.value}').join('; '),
      if (verifiedMirrorAccountCookies != null &&
          verifiedMirrorAccountCookies.trim().isNotEmpty)
        verifiedMirrorAccountCookies.trim(),
      for (final entry in out.entries)
        if (entry.key.toLowerCase() == 'cookie' && entry.value.trim().isNotEmpty)
          entry.value.trim(),
    ];
    if (cookieParts.isNotEmpty) {
      out.removeWhere((k, _) => k.toLowerCase() == 'cookie');
      out['cookie'] = _mergeCookieStrings(cookieParts);
    }
    if (canApplyUa) {
      final hasStoredSessionCookies =
          storedMap.isNotEmpty ||
          (verifiedMirrorAccountCookies != null &&
              verifiedMirrorAccountCookies.trim().isNotEmpty);
      if (hasStoredSessionCookies) {
        out.removeWhere((k, _) => k.toLowerCase() == 'user-agent');
        out['user-agent'] = webViewUa;
      } else if (!out.keys.any((k) => k.toLowerCase() == 'user-agent')) {
        out['user-agent'] = webViewUa;
      }
    }
    return out;
  }

  @override
  Future<void> store(Uri uri, List<String> values) async {
    await _primary.store(uri, values);
    final s = sessionStore;
    if (s != null) {
      await s.mergeSetCookies(
        source,
        uri,
        values,
        skipHttpOnly: true,
      );
    }
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'source_session_store.dart';

const sourceSiteChannel = MethodChannel('inkbox/source_site');
const sourceScriptChannel = MethodChannel('inkbox/source_script');

/// Modes supported by interactive source browser sessions.
enum SourceBrowserMode { login, verification, browse }

class HeadlessWebViewRequest {
  const HeadlessWebViewRequest({
    required this.sourceKey,
    this.url,
    this.html,
    this.js,
    this.delayMs = 0,
    this.sourceRegex,
    this.overrideUrlRegex,
    this.headers = const <String, String>{},
    this.userAgent,
    this.seedCookies = const <String>[],
    this.timeoutMs = 25000,
  });

  final String sourceKey;
  final String? url;
  final String? html;
  final String? js;
  final int delayMs;
  final String? sourceRegex;
  final String? overrideUrlRegex;
  final Map<String, String> headers;
  final String? userAgent;
  final List<String> seedCookies;
  final int timeoutMs;
}

class HeadlessWebViewResult {
  const HeadlessWebViewResult({
    required this.body,
    this.finalUrl = '',
    this.matchedUrl,
    this.cookies = '',
  });

  final String body;
  final String finalUrl;
  final String? matchedUrl;
  final String cookies;

  factory HeadlessWebViewResult.fromJsonString(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const HeadlessWebViewResult(body: '');
    }
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map) {
        return HeadlessWebViewResult(
          body: '${decoded['body'] ?? ''}',
          finalUrl: '${decoded['finalUrl'] ?? ''}',
          matchedUrl: decoded['matchedUrl'] as String?,
          cookies: '${decoded['cookies'] ?? ''}',
        );
      }
    } catch (_) {
      // Plain HTML/string payload fallback.
    }
    return HeadlessWebViewResult(body: raw);
  }
}

class SourceBrowserRequest {
  const SourceBrowserRequest({
    required this.sourceKey,
    required this.title,
    this.siteUrl = '',
    this.url = '',
    this.requestUrl,
    this.html,
    this.preloadJs,
    this.headers = const <String, String>{},
    this.userAgent,
    this.seedCookies = const <String>[],
    this.mode = SourceBrowserMode.browse,
    this.readPage = false,
    this.refetchAfterSuccess = false,
    this.autoFinish = false,
    this.returnHtml = false,
  });

  final String sourceKey;
  final String title;
  final String siteUrl;
  final String url;
  final String? requestUrl;
  final String? html;
  final String? preloadJs;
  final Map<String, String> headers;
  final String? userAgent;
  final List<String> seedCookies;
  final SourceBrowserMode mode;
  final bool readPage;
  final bool refetchAfterSuccess;
  final bool autoFinish;
  final bool returnHtml;
}

class SourceBrowserOutcome {
  const SourceBrowserOutcome({
    this.saved = false,
    this.retry = false,
    this.error = false,
    this.html,
    this.responseUrl,
    this.finalUrl,
    this.cookies = '',
    this.urlCookies = '',
    this.userAgent,
  });

  final bool saved;
  final bool retry;
  final bool error;
  final String? html;
  final String? responseUrl;
  final String? finalUrl;
  final String cookies;
  final String urlCookies;
  final String? userAgent;

  bool get hasSessionData =>
      cookies.isNotEmpty ||
      urlCookies.isNotEmpty ||
      (userAgent?.isNotEmpty ?? false);

  factory SourceBrowserOutcome.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return const SourceBrowserOutcome();
    return SourceBrowserOutcome(
      saved: map['saved'] == true,
      retry: map['retry'] == true,
      error: map['error'] == true,
      html: map['html'] as String?,
      responseUrl: map['responseUrl'] as String?,
      finalUrl: map['finalUrl'] as String?,
      cookies: '${map['cookies'] ?? ''}',
      urlCookies: '${map['urlCookies'] ?? ''}',
      userAgent: map['userAgent'] as String?,
    );
  }
}

/// Syncs cookies captured from an interactive or headless WebView back into
/// the persistent [SourceSessionStore] when available.
Future<void> syncCapturedWebViewCookies(
  SourceSessionStore? store,
  dynamic source,
  String? targetUrl,
  String cookies, {
  String? fallbackUrl,
  String? fallbackCookies,
  String? userAgent,
}) async {
  if (store == null || source == null) return;
  Future<void> syncOne(String? urlText, String cookieText) async {
    if (cookieText.trim().isEmpty) return;
    final uri = Uri.tryParse((urlText ?? '').trim());
    if (uri == null || uri.host.isEmpty) return;
    await store.replaceCookie(source, uri, cookieText);
  }

  await syncOne(targetUrl, cookies);
  if (fallbackUrl != null &&
      fallbackCookies != null &&
      fallbackCookies.trim().isNotEmpty) {
    await syncOne(fallbackUrl, fallbackCookies);
  }
  final ua = userAgent?.trim();
  if (ua != null && ua.isNotEmpty) {
    await store.putKv(source, '_webview_ua', ua);
  }
}

/// Returns seed `Cookie` pairs (`name=value`) for [url] from [store].
Future<List<String>> collectSeedCookies(
  SourceSessionStore? store,
  dynamic source,
  String? url,
) async {
  if (store == null || source == null || url == null || url.trim().isEmpty) {
    return const <String>[];
  }
  final uri = Uri.tryParse(url.trim());
  if (uri == null || uri.host.isEmpty) return const <String>[];
  await store.ensureLoaded(source);
  final map = store.getCookieMapSync(source, uri);
  if (map.isEmpty) return const <String>[];
  return [for (final entry in map.entries) '${entry.key}=${entry.value}'];
}

/// Host hook used by JS dialogs and interactive login sheets.
abstract class SourceBrowserPresenter {
  Future<SourceBrowserOutcome> openBrowser(
    BuildContext? context,
    SourceBrowserRequest request,
  );
}

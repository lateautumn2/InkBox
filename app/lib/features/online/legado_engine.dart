import 'dart:async';
import 'dart:convert';

import 'package:charset/charset.dart';
import 'package:crypto/crypto.dart';
import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:json_path/json_path.dart';
import 'package:xpath_selector_html_parser/xpath_selector_html_parser.dart';

import '../../data/db/app_database.dart';
import 'source_comic.dart';
import 'source_engine.dart';
import 'source_playback.dart';
import 'source_login.dart';
import 'source_script.dart';
import 'source_session_store.dart';
import 'source_transport.dart';
import 'source_webview.dart';

typedef LegadoBrowserDelegate =
    Future<SourceBrowserOutcome> Function(SourceBrowserRequest request);

typedef LegadoCaptchaDelegate = Future<String?> Function(String imageSource);

class LegadoEngine implements SourceEngine, SourceComicEngine, SourcePlaybackEngine {
  LegadoEngine(
    this.transport,
    this.runtime, {
    SourceSessionStore? sessionStore,
    this.browserDelegate,
    this.captchaDelegate,
  }) : sessionStore = sessionStore ?? SourceSessionStore();

  final SourceTransport transport;
  final SourceScriptRuntime runtime;
  final SourceSessionStore sessionStore;
  final LegadoBrowserDelegate? browserDelegate;
  final LegadoCaptchaDelegate? captchaDelegate;

  Uri _sourceBaseUri(OnlineSource source) {
    final raw = source.sourceUrl.trim();
    final direct = Uri.tryParse(raw);
    if (direct != null &&
        direct.hasScheme &&
        direct.host.isNotEmpty &&
        !raw.contains(RegExp(r'[\u4e00-\u9fff（）【】\s]')) &&
        RegExp(r'^[A-Za-z0-9.\-:]+$').hasMatch(direct.host)) {
      return direct;
    }
    final cleaned = RegExp(
      r'https?://[A-Za-z0-9.\-]+(?::\d+)?(?:/[^\s\u4e00-\u9fff（）【】]*)?',
      caseSensitive: false,
    ).firstMatch(raw)?.group(0);
    return (cleaned != null ? Uri.tryParse(cleaned) : null) ??
        Uri.parse('https://example.invalid');
  }

  SourceMap _config(OnlineSource source) =>
      sourceMap(jsonDecode(source.original));

  _LegadoScript _script(
    OnlineSource source, {
    SourceBook? book,
    LegadoBrowserDelegate? browserOverride,
    LegadoCaptchaDelegate? captchaOverride,
  }) => _LegadoScript(
    source,
    _config(source),
    transport,
    runtime,
    sessionStore,
    browserOverride ?? browserDelegate,
    captchaDelegate: captchaOverride ?? captchaDelegate,
    bookState: book == null ? null : _MutableBookState(book),
  );

  bool hasLoginScript(OnlineSource source) {
    final cfg = _config(source);
    final url = cfg['loginUrl'];
    final ui = cfg['loginUi'];
    return (url is String && SourceLogin.isScriptText(url)) ||
        (ui is String && SourceLogin.isScriptText(ui));
  }

  /// Evaluates static or dynamic (`@js:` / `<js>`) `loginUi` declarations into
  /// typed [SourceLoginField] rows, evaluating `viewName` JS expressions when set.
  Future<List<SourceLoginField>> evaluateLoginUi(
    OnlineSource source,
    SearchCancellation cancel,
  ) async {
    final cfg = _config(source);
    final rawUi = cfg['loginUi'];
    if (rawUi == null) return const <SourceLoginField>[];
    final script = _script(source);
    final base = _sourceBaseUri(source);
    final rawLoginUrl = sourceString(cfg['loginUrl']).trim();
    final loginDefs = SourceLogin.isScriptText(rawLoginUrl)
        ? _extractJsBody(rawLoginUrl)
        : '';
    Object? evaluated = rawUi;
    if (rawUi is String && SourceLogin.isScriptText(rawUi)) {
      final code = _extractJsBody(rawUi);
      evaluated = await script.evaluate(
        loginDefs.isNotEmpty ? '$loginDefs\n$code' : code,
        base,
        cancel,
      );
    }
    final parsed =
        SourceLogin.parseRowUiList(evaluated) ?? const <SourceLoginField>[];
    final needsViewNameEval = parsed.any(
      (f) =>
          (f.viewName != null && _looksLikeViewNameScript(f.viewName!)) ||
          _looksLikeViewNameScript(f.name),
    );
    if (!needsViewNameEval) {
      return parsed;
    }
    final out = <SourceLoginField>[];
    for (final field in parsed) {
      var label = field.viewName;
      final exprSource =
          (label != null && _looksLikeViewNameScript(label))
              ? label
              : (_looksLikeViewNameScript(field.name) ? field.name : null);
      if (exprSource != null) {
        try {
          final expr = SourceLogin.isScriptText(exprSource)
              ? _extractJsBody(exprSource)
              : exprSource.trim();
          final code = loginDefs.isNotEmpty ? '$loginDefs\n$expr' : expr;
          final v = await script.evaluate(code, base, cancel);
          final resolved = sourceString(v).trim();
          if (resolved.isNotEmpty) label = resolved;
        } catch (_) {
          // Keep literal label if JS evaluation is unavailable.
        }
      }
      out.add(
        SourceLoginField(
          field.name,
          field.type,
          field.action,
          chars: field.chars,
          defaultValue: field.defaultValue,
          viewName: label,
          style: field.style,
        ),
      );
    }
    return out;
  }

  static bool _looksLikeViewNameScript(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return false;
    return SourceLogin.isScriptText(trimmed) ||
        RegExp(r'^[A-Za-z_$][A-Za-z0-9_$.]*\([^)]*\)\s*;?$').hasMatch(trimmed);
  }

  /// Executes Legado login (`login()` in `loginUrl`, button/input `action`, or
  /// inline script `loginUrl`), persisting `loginInfo`, `loginHeader`, cookies,
  /// and returning UI directives (`upLoginData`, `reLoginView`, `showBrowser`, `toast`).
  Future<SourceLoginScriptResult> executeLogin(
    OnlineSource source,
    Map<String, String> values,
    SearchCancellation cancel, {
    String? actionScript,
    bool isLongClick = false,
    LegadoBrowserDelegate? browserOverride,
    LegadoCaptchaDelegate? captchaOverride,
  }) async {
    await sessionStore.ensureLoaded(source);
    if (values.isNotEmpty) {
      await sessionStore.putLoginInfo(source, values);
    }
    final cfg = _config(source);
    final rawLoginUrl = sourceString(cfg['loginUrl']).trim();
    final loginDefs = SourceLogin.isScriptText(rawLoginUrl)
        ? _extractJsBody(rawLoginUrl)
        : '';
    final script = _script(
      source,
      browserOverride: browserOverride,
      captchaOverride: captchaOverride,
    );
    final base = _sourceBaseUri(source);

    String codeToRun;
    final trimmedAction = actionScript?.trim() ?? '';
    if (trimmedAction.isNotEmpty) {
      final actionJs = SourceLogin.isScriptText(trimmedAction)
          ? _extractJsBody(trimmedAction)
          : (trimmedAction.contains('(') || trimmedAction.contains(';')
                ? trimmedAction
                : '$trimmedAction(isLongClick)');
      codeToRun =
          '''
var isLongClick = ${isLongClick ? 'true' : 'false'};
$loginDefs
$actionJs
''';
    } else if (loginDefs.isNotEmpty) {
      codeToRun =
          '''
$loginDefs
(typeof login === 'function' ? login(${isLongClick ? 'true' : ''}) : undefined)
''';
    } else {
      return const SourceLoginScriptResult();
    }
    final res = await script.evaluateWithMeta(
      codeToRun,
      base,
      cancel,
      result: values,
    );
    return SourceLoginScriptResult(
      value: res.value,
      toastMessages: res.meta?.toastMessages ?? const <String>[],
      copiedTexts: res.meta?.copiedTexts ?? const <String>[],
      updatedLoginData: res.meta?.updatedLoginData,
      reLoginView: res.meta?.reLoginView ?? false,
      showBrowsers: res.meta?.showBrowsers ?? const <SourceShowBrowserDirective>[],
      refreshTargets: res.meta?.refreshTargets ?? const <String>[],
    );
  }

  static String _extractJsBody(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('@js:')) return trimmed.substring(4);
    final open = RegExp(r'<js>', caseSensitive: false).firstMatch(trimmed);
    final close = RegExp(r'</js>', caseSensitive: false).firstMatch(trimmed);
    if (open != null && close != null && close.start > open.end) {
      return trimmed.substring(open.end, close.start);
    }
    return trimmed;
  }

  Future<SourceResponse> cover(
    OnlineSource source,
    String address,
    SearchCancellation cancel,
  ) => _fetch(
    source,
    address,
    _sourceBaseUri(source),
    cancel,
    binary: true,
  );

  Future<SourceResponse> _fetch(
    OnlineSource source,
    String template,
    Uri base,
    SearchCancellation cancel, {
    String key = '',
    int page = 1,
    bool binary = false,
    int depth = 0,
  }) async {
    if (depth > 3) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Nested Legado URL template exceeded limit',
      );
    }
    final trimmedTemplate = template.trimLeft();
    if (trimmedTemplate.startsWith('@js:') || trimmedTemplate.contains('<js>')) {
      final evaluated = await _script(source).evaluate(
        _extractJsBody(trimmedTemplate),
        base,
        cancel,
        key: key,
        page: page,
      );
      final resolvedTemplate = sourceString(evaluated).trim();
      if (resolvedTemplate.isEmpty) {
        throw const SourceException(
          SourceErrorKind.invalid,
          'Empty Legado dynamic URL result',
        );
      }
      return _fetch(
        source,
        resolvedTemplate,
        base,
        cancel,
        key: key,
        page: page,
        binary: binary,
        depth: depth + 1,
      );
    }
    await sessionStore.ensureLoaded(source);
    final split = RegExp(r',\s*\{(?!\{)').firstMatch(template);
    final path = split == null ? template : template.substring(0, split.start);
    final extra = split == null
        ? <String, dynamic>{}
        : _options(
            template
                .substring(split.end - 1)
                .replaceAll(RegExp(r'\{\{\s*page\s*\}\}'), '$page'),
          );
    final useWebView = extra['webView'] == true || extra['webJs'] != null;
    if (useWebView && runtime is! SourceHeadlessWebViewRunner) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado WebView request requires runtime',
      );
    }
    final charset = sourceString(extra['charset']).trim();
    final encoding = charset.isEmpty
        ? utf8
        : Charset.getByName(charset.toLowerCase());
    if (encoding == null) {
      throw SourceException(
        SourceErrorKind.unsupported,
        'Unsupported encoding $charset',
      );
    }
    final encodedKey = Uri.encodeQueryComponent(key, encoding: encoding);
    final script = _script(source);
    Future<String> expand(String text, String keyword) async {
      final buffer = StringBuffer();
      var offset = 0;
      for (final match in RegExp(
        r'\{\{\s*(.*?)\s*\}\}',
        dotAll: true,
      ).allMatches(text)) {
        final code = match[1]!.trim();
        buffer.write(text.substring(offset, match.start));
        final value = switch (code) {
          'page' => '$page',
          'key' => keyword,
          'baseUrl' => base.toString(),
          'source.bookSourceUrl' => source.sourceUrl,
          'java.encodeURI(key)' => Uri.encodeQueryComponent(key),
          'encodeURIComponent(key)' => Uri.encodeComponent(key),
          _ => sourceString(
            await script.evaluate(code, base, cancel, key: key, page: page),
          ),
        };
        buffer.write(value);
        offset = match.end;
      }
      return (buffer..write(text.substring(offset))).toString();
    }

    final sharedHeaders = _config(source)['header'];
    final persistedLoginHeaders = sessionStore.getLoginHeaderMapSync(source);
    final headers = <String, String>{};
    for (final entry in persistedLoginHeaders.entries) {
      headers[entry.key.toLowerCase()] = entry.value;
    }
    for (var value in [sharedHeaders, extra['headers']]) {
      if (value is String) {
        final code = _legadoJs(value.trim());
        if (code != null) {
          value = await script.evaluate(
            code,
            base,
            cancel,
            key: key,
            page: page,
          );
        }
      }
      final data = value is String && value.trim().isNotEmpty
          ? _options(value)
          : sourceMap(value);
      for (final entry in data.entries) {
        headers[entry.key.toLowerCase()] = await expand(
          sourceString(entry.value),
          key,
        );
      }
    }
    final rawBody = extra['body'];
    String? body;
    if (rawBody != null) {
      final text = rawBody is String ? rawBody : jsonEncode(rawBody);
      final trimmed = text.trimLeft();
      final type = headers
          .putIfAbsent(
            'content-type',
            () => trimmed.startsWith('{') || trimmed.startsWith('[')
                ? 'application/json'
                : 'application/x-www-form-urlencoded',
          )
          .toLowerCase();
      if (type.contains('json')) {
        final quoted = jsonEncode(key);
        body = await expand(text, quoted.substring(1, quoted.length - 1));
      } else {
        body = await expand(
          text,
          type.contains('x-www-form-urlencoded') ? encodedKey : key,
        );
      }
    }
    final queryStart = path.indexOf('?');
    final pathKey = encodedKey.replaceAll('+', '%20');
    final address = queryStart < 0
        ? await expand(path, pathKey)
        : await expand(path.substring(0, queryStart), pathKey) +
              await expand(path.substring(queryStart), encodedKey);
    final method = sourceString(extra['method']).trim();
    final requestUri = publicSourceUri(base.resolve(address.trim()).toString());
    if (binary) {
      if (requestUri.origin != base.origin) {
        headers.removeWhere(
          (key, _) => !const {
            'accept',
            'accept-language',
            'user-agent',
            'referer',
          }.contains(key),
        );
      }
      headers.putIfAbsent('accept', () => 'image/*');
      headers.putIfAbsent('referer', () => '${base.origin}/');
    }
    if (useWebView) {
      final webRunner = runtime as SourceHeadlessWebViewRunner;
      final webJs = extra['webJs'] is String ? extra['webJs'] as String : null;
      final delayMs = (extra['webViewDelayTime'] as num?)?.toInt() ?? 0;
      final sourceRegex = extra['sourceRegex'] is String
          ? extra['sourceRegex'] as String
          : null;
      final overrideUrlRegex = extra['overrideUrlRegex'] is String
          ? extra['overrideUrlRegex'] as String
          : null;
      final seedCookies = await collectSeedCookies(
        sessionStore,
        source,
        requestUri.toString(),
      );
      final webResult = await webRunner.runHeadlessWebView(
        HeadlessWebViewRequest(
          sourceKey: computeSourceSiteKey(source),
          url: requestUri.toString(),
          js: webJs,
          delayMs: delayMs,
          sourceRegex: sourceRegex,
          overrideUrlRegex: overrideUrlRegex,
          headers: headers,
          userAgent: headers['user-agent'],
          seedCookies: seedCookies,
        ),
        cancel,
      );
      final resolvedUri =
          Uri.tryParse(webResult.finalUrl.trim()) ?? requestUri;
      await syncCapturedWebViewCookies(
        sessionStore,
        source,
        resolvedUri.toString(),
        webResult.cookies,
      );
      var text = webResult.body;
      final extraJs = extra['js'];
      if (extraJs is String && extraJs.trim().isNotEmpty) {
        text = sourceString(
          await script.evaluate(extraJs, resolvedUri, cancel, result: text),
        );
      }
      return SourceResponse(resolvedUri, text, bytes: utf8.encode(text));
    }
    if (!headers.containsKey('cookie')) {
      final storedCookie = sessionStore.getCookieSync(source, requestUri);
      if (storedCookie.isNotEmpty) {
        headers['cookie'] = storedCookie;
      }
    }
    var response = await transport.request(
      SourceRequest(
        requestUri,
        source: source,
        method: method.isEmpty ? 'GET' : method,
        charset: charset.isEmpty ? null : charset,
        body: body,
        headers: headers,
        binary: binary,
      ),
      cancel,
    );
    final setCookies = response.headers['set-cookie'];
    if (setCookies != null && response.uri.origin == requestUri.origin) {
      await sessionStore.mergeSetCookies(
        source,
        response.uri,
        setCookies,
        skipHttpOnly: true,
      );
    }
    if (response.text.contains('GOEDGE_WAF_CAPTCHA_ID') &&
        html
                .parse(response.text)
                .querySelector(
                  'form#captcha-form input[name="GOEDGE_WAF_CAPTCHA_ID"]',
                ) !=
            null) {
      throw SourceVerificationRequired(
        response.uri,
        requestUri: requestUri,
        method: method.isEmpty ? 'GET' : method.toUpperCase(),
      );
    }
    if ((response.status == 403 || response.status == 503) &&
        (response.text.contains('_cf_chl_opt') ||
            response.text.contains('challenge-running') ||
            response.text.contains('challenges.cloudflare.com'))) {
      throw SourceVerificationRequired(
        response.uri,
        requestUri: requestUri,
        method: method.isEmpty ? 'GET' : method.toUpperCase(),
      );
    }
    final postJs = extra['js'];
    if (postJs is String && postJs.trim().isNotEmpty) {
      final transformed = sourceString(
        await script.evaluate(postJs, response.uri, cancel, result: response.text),
      );
      response = SourceResponse(
        response.uri,
        transformed,
        bytes: utf8.encode(transformed),
        status: response.status,
        message: response.message,
        headers: response.headers,
      );
    }
    return response;
  }

  SourceMap _options(String text) {
    try {
      return sourceMap(jsonDecode(text));
    } on FormatException {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado request options require JSON',
      );
    }
  }

  @override
  Future<List<SourceBook>> search(
    OnlineSource source,
    String key,
    int page,
    SearchCancellation cancel,
  ) {
    final config = _config(source);
    return _books(
      source,
      sourceString(config['searchUrl']),
      sourceMap(config['ruleSearch']),
      cancel,
      key: key,
      page: page,
    );
  }

  @override
  Future<List<SourceBook>> discoverBooks(
    OnlineSource source,
    SourceDiscovery entry,
    int page,
    SearchCancellation cancel,
  ) {
    final config = _config(source);
    final rules = sourceMap(config['ruleExplore']);
    // Legado uses the entire search rule when the explore list selector is blank.
    return _books(
      source,
      entry.url,
      sourceString(rules['bookList']).trim().isEmpty
          ? sourceMap(config['ruleSearch'])
          : rules,
      cancel,
      page: page,
    );
  }

  Future<List<SourceBook>> _books(
    OnlineSource source,
    String request,
    SourceMap rules,
    SearchCancellation cancel, {
    String key = '',
    int page = 1,
  }) async {
    if (request.isEmpty || sourceString(rules['bookList']).isEmpty) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado list rules are missing',
      );
    }
    final response = await _fetch(
      source,
      request,
      _sourceBaseUri(source),
      cancel,
      page: page,
      key: key,
    );
    final parser = _LegadoRules(response, _script(source), cancel);
    final selected = await parser.values(sourceString(rules['bookList']));
    final rows = selected.expand<Object?>((row) => row is List ? row : [row]);
    final mediaKind = SourceMediaKind.legado(_config(source)['bookSourceType']);
    final books = <SourceBook>[];
    final seen = <String>{};
    for (final row in rows) {
      final fields = await _bookFields(parser, rules, row);
      final book = SourceBook.fromJson(source.id, fields, mediaKind: mediaKind);
      if (book.nativeId.isNotEmpty &&
          book.title.isNotEmpty &&
          seen.add(book.nativeId)) {
        books.add(book);
      }
    }
    if (rows.isNotEmpty && books.isEmpty) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Legado list matched rows without a title or book URL',
      );
    }
    return books;
  }

  Future<SourceMap> _bookFields(
    _LegadoRules parser,
    SourceMap rules, [
    Object? context,
  ]) async {
    final fields = <String, dynamic>{};
    for (final key in const [
      'name',
      'author',
      'bookUrl',
      'tocUrl',
      'coverUrl',
      'intro',
      'lastChapter',
      'kind',
    ]) {
      var value = await parser.text(sourceString(rules[key]), context: context);
      if (value.isNotEmpty &&
          const {'bookUrl', 'tocUrl', 'coverUrl'}.contains(key)) {
        value = _resolve(parser.response.uri, value);
      }
      fields[key == 'lastChapter' ? 'latestChapterTitle' : key] = value;
    }
    return fields;
  }

  @override
  Future<SourceBook> detail(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async {
    final rules = sourceMap(_config(source)['ruleBookInfo']);
    final response = await _fetch(
      source,
      book.nativeId,
      _sourceBaseUri(source),
      cancel,
    );
    final bookScript = _script(source, book: book);
    final parser = _LegadoRules(response, bookScript, cancel);
    final init = sourceString(rules['init']);
    final rows = init.isEmpty ? const <Object?>[] : await parser.values(init);
    final fields = await _bookFields(parser, rules, rows.firstOrNull);
    final merged = book.toJson();
    for (final entry in fields.entries) {
      if (sourceString(entry.value).isNotEmpty) merged[entry.key] = entry.value;
    }
    merged['bookUrl'] = book.nativeId;
    if (sourceString(merged['tocUrl']).isEmpty) {
      final scriptToc = bookScript.bookState?.tocUrl ?? '';
      merged['tocUrl'] = scriptToc.isNotEmpty
          ? _resolve(response.uri, scriptToc)
          : response.uri.toString();
    }
    return SourceBook.fromJson(source.id, merged);
  }

  @override
  Future<List<SourceChapter>> toc(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async {
    final rules = sourceMap(_config(source)['ruleToc']);
    var listRule = sourceString(rules['chapterList']);
    if (listRule.isEmpty) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Missing Legado directory rule',
      );
    }
    final reverse = listRule.startsWith('-');
    if (reverse || listRule.startsWith('+')) listRule = listRule.substring(1);
    final preUpdateJs = sourceString(rules['preUpdateJs']).trim();
    final tocScript = _script(source, book: book);
    var first = book.tocUrl.isEmpty ? book.nativeId : book.tocUrl;
    if (preUpdateJs.isNotEmpty) {
      final outcome = await tocScript.evaluateWithMeta(
        _extractJsBody(preUpdateJs),
        _sourceBaseUri(source),
        cancel,
      );
      final updatedToc = tocScript.bookState?.tocUrl ?? '';
      if (updatedToc.isNotEmpty && updatedToc != book.tocUrl) {
        first = _resolve(_sourceBaseUri(source), updatedToc);
      } else if ((outcome.meta?.refreshTargets ?? const <String>[])
          .contains('toc')) {
        final refreshed = await detail(source, book, cancel);
        if (refreshed.tocUrl.isNotEmpty) {
          first = refreshed.tocUrl;
        }
      }
    }
    final seen = <String>{};
    final chapters = <SourceChapter>[];
    await _pages(
      source,
      first,
      cancel,
      book: book,
      nextRule: sourceString(rules['nextTocUrl']),
      read: (parser) async {
        for (final row in await parser.values(listRule)) {
          final title = await parser.text(
            sourceString(rules['chapterName']),
            context: row,
          );
          final href = await parser.text(
            sourceString(rules['chapterUrl']),
            context: row,
          );
          final volume =
              (await parser.text(
                sourceString(rules['isVolume']),
                context: row,
              )).toLowerCase() ==
              'true';
          final lock =
              (await parser.text(
                sourceString(rules['isVip']),
                context: row,
              )).toLowerCase() ==
              'true';
          final id = href.isEmpty ? '' : _resolve(parser.response.uri, href);
          if (title.isNotEmpty && (volume || id.isNotEmpty && seen.add(id))) {
            chapters.add(
              SourceChapter(
                id,
                title,
                chapters.length,
                volume: volume,
                locked: lock,
              ),
            );
          }
        }
      },
    );
    return [
      for (final (index, chapter)
          in (reverse ? chapters.reversed : chapters).indexed)
        SourceChapter(
          chapter.id,
          chapter.title,
          index,
          volume: chapter.volume,
          locked: chapter.locked,
        ),
    ];
  }

  @override
  Future<SourcePlaybackResource> playbackChapter(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SearchCancellation cancel,
  ) async {
    requirePlaybackChapter(book, chapter);
    cancel.check();
    final base = _sourceBaseUri(source);
    final rules = sourceMap(_config(source)['ruleContent']);
    final rule = sourceString(rules['content']).trim();
    if (rule.isEmpty) {
      return SourcePlaybackResource.parse(chapter.id, base: base, kind: book.mediaKind);
    }
    final response = await _fetch(source, chapter.id, base, cancel);
    final parser = _LegadoRules(response, _script(source, book: book), cancel);
    final content = await parser.text(rule, separator: '\n');
    cancel.check();
    return SourcePlaybackResource.parse(content, base: response.uri, kind: book.mediaKind);
  }

  @override
  Future<SourceComicChapter> comicChapter(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  ) async {
    requireComicChapter(book, chapter);
    final rules = sourceMap(_config(source)['ruleContent']);
    final rule = sourceString(rules['content']).trim();
    if (rule.isEmpty) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Missing Legado comic chapter rule',
      );
    }
    final pages = SourceComicPages();
    await _pages(
      source,
      chapter.id,
      cancel,
      book: book,
      nextRule: sourceString(rules['nextContentUrl']),
      stopAt: next?.id,
      read: (parser) async {
        final values = await parser.values(rule);
        pages.add(values, parser.response.uri, cancel);
      },
    );
    return pages.finish();
  }

  @override
  Future<String> content(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  ) async {
    if (chapter.locked) {
      throw const SourceException(
        SourceErrorKind.locked,
        'This chapter requires purchase',
      );
    }
    final rules = sourceMap(_config(source)['ruleContent']);
    final rule = sourceString(rules['content']);
    if (rule.isEmpty) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Missing Legado chapter rule',
      );
    }
    final parts = <String>[];
    await _pages(
      source,
      chapter.id,
      cancel,
      book: book,
      nextRule: sourceString(rules['nextContentUrl']),
      stopAt: next?.id,
      read: (parser) async {
        var text = await parser.text(rule, separator: '\n', readable: true);
        final replacement = sourceString(rules['replaceRegex']);
        if (replacement.isNotEmpty) {
          text = await parser.text(
            replacement.startsWith('##') ? replacement : '##$replacement',
            context: text,
          );
        }
        if (text.trim().isEmpty) {
          throw const SourceException(
            SourceErrorKind.invalid,
            'Legado content rule produced an empty page',
          );
        }
        if (!parts.contains(text)) parts.add(text);
        if (parts.fold<int>(0, (size, part) => size + part.length) >
            6 * 1024 * 1024) {
          throw const SourceException(
            SourceErrorKind.unsupported,
            'Chapter exceeds text budget',
          );
        }
      },
    );
    return parts.join('\n\n');
  }

  Future<void> _pages(
    OnlineSource source,
    String first,
    SearchCancellation cancel, {
    required String nextRule,
    required Future<void> Function(_LegadoRules) read,
    SourceBook? book,
    String? stopAt,
  }) async {
    final pending = <String>[first];
    final seen = <String>{};
    while (pending.isNotEmpty) {
      cancel.check();
      final target = pending.removeAt(0);
      if (target == stopAt || !seen.add(target)) continue;
      if (seen.length > 24) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Legado pagination exceeded 24 pages',
        );
      }
      final response = await _fetch(
        source,
        target,
        _sourceBaseUri(source),
        cancel,
      );
      if (response.uri.toString() == stopAt) continue;
      if (response.uri.toString() != target &&
          !seen.add(response.uri.toString())) {
        continue;
      }
      final parser = _LegadoRules(response, _script(source, book: book), cancel);
      await read(parser);
      for (final value in await parser.values(nextRule)) {
        if (value != null && value.toString().trim().isNotEmpty) {
          final link = _resolve(response.uri, value.toString());
          if (!seen.contains(link) &&
              link != stopAt &&
              !pending.contains(link)) {
            pending.add(link);
          }
        }
      }
    }
  }

  @override
  Future<List<SourceDiscovery>> discoverEntries(
    OnlineSource source,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    final rule = sourceString(_config(source)['exploreUrl']).trim();
    Object? categories = rule;
    if (rule.startsWith('@js:') || rule.startsWith('<js>')) {
      final parser = _LegadoRules(
        SourceResponse(_sourceBaseUri(source), ''),
        _script(source),
        cancel,
      );
      final values = await parser.values(rule);
      categories = values.length == 1 && values.first is String
          ? values.first
          : values;
    }
    if (categories is String && categories.trimLeft().startsWith('[')) {
      try {
        // Native category arrays can end with a comma after the last object.
        categories = jsonDecode(
          categories.replaceFirst(RegExp(r',\s*\]\s*$'), ']'),
        );
      } on FormatException {
        throw const SourceException(
          SourceErrorKind.invalid,
          'Invalid Legado discovery category JSON',
        );
      }
    }
    if (categories is List) {
      return [
        for (final row in categories.map(sourceMap))
          if (sourceString(row['title']).trim() case final title
              when title.isNotEmpty)
            SourceDiscovery(title, sourceString(row['url']).trim(), raw: row),
      ];
    }
    return [
      for (final line in sourceString(categories).split(RegExp(r'\r?\n|&&')))
        if (line.indexOf('::') case final split when split > 0)
          SourceDiscovery(
            line.substring(0, split).trim(),
            line.substring(split + 2).trim(),
          ),
    ];
  }
}

String _resolve(Uri base, String link) {
  final split = RegExp(r',\s*\{').firstMatch(link);
  if (split == null) return base.resolve(link.trim()).toString();
  return '${base.resolve(link.substring(0, split.start).trim())}${link.substring(split.start)}';
}

String? _legadoJs(String value) {
  if (value.startsWith('@js:')) return value.substring(4);
  if (value.startsWith('<js>') && value.endsWith('</js>')) {
    return value.substring(4, value.length - 5);
  }
  return null;
}

class _MutableBookState {
  _MutableBookState(this.book)
      : bookUrl = book.nativeId,
        tocUrl = book.tocUrl;
  final SourceBook book;
  String bookUrl;
  String tocUrl;
}

class _LegadoScript {
  const _LegadoScript(
    this.source,
    this.config,
    this.transport,
    this.runtime,
    this.sessionStore,
    this.browserDelegate, {
    this.captchaDelegate,
    this.bookState,
  });
  final OnlineSource source;
  final SourceMap config;
  final SourceTransport transport;
  final SourceScriptRuntime runtime;
  final SourceSessionStore sessionStore;
  final LegadoBrowserDelegate? browserDelegate;
  final LegadoCaptchaDelegate? captchaDelegate;
  final _MutableBookState? bookState;

  Future<Object?> evaluate(
    String code,
    Uri base,
    SearchCancellation cancel, {
    Object? result = '',
    String key = '',
    int page = 1,
  }) async {
    final outcome = await evaluateWithMeta(
      code,
      base,
      cancel,
      result: result,
      key: key,
      page: page,
    );
    return outcome.value;
  }

  Future<({Object? value, SourceLoginScriptResult? meta})> evaluateWithMeta(
    String code,
    Uri base,
    SearchCancellation cancel, {
    Object? result = '',
    String key = '',
    int page = 1,
  }) async {
    final library = config['jsLib'];
    if (library != null &&
        (library is! String ||
            library.trimLeft().startsWith('{') ||
            library.trimLeft().startsWith('https://') ||
            library.trimLeft().startsWith('http://'))) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'External Legado JS libraries',
      );
    }
    final snapshot = await sessionStore.beginScriptSession(source);
    final rawConfigVariable = config['variable'];
    final fallbackVar = rawConfigVariable is Map
        ? jsonEncode(rawConfigVariable)
        : sourceString(rawConfigVariable);
    final initialVariable = snapshot.sourceVariable.isNotEmpty
        ? snapshot.sourceVariable
        : fallbackVar;
    final cachedMap = <String, String>{
      for (final e in snapshot.cache.entries)
        if (!e.value.isExpired(DateTime.now().millisecondsSinceEpoch))
          e.key: e.value.value,
    };
    final cookiesInit = <String, String>{
      for (final e in snapshot.cookiesByHost.entries)
        e.key: SourceSessionStore.formatCookieMap(e.value),
    };
    final activeBookState = bookState;
    final bookVarPrefix = activeBookState == null
        ? ''
        : 'bk_${md5.convert(utf8.encode(activeBookState.book.nativeId)).toString().substring(0, 12)}_';
    final bookVars = <String, String>{
      if (bookVarPrefix.isNotEmpty)
        for (final entry in snapshot.kv.entries)
          if (entry.key.startsWith(bookVarPrefix))
            entry.key.substring(bookVarPrefix.length): entry.value,
    };
    final bookInit = {
      'name': activeBookState?.book.title ?? '',
      'author': activeBookState?.book.author ?? '',
      'origin': source.sourceUrl,
      'bookUrl': activeBookState?.bookUrl ?? '',
      'tocUrl': activeBookState?.tocUrl ?? '',
      'vars': bookVars,
    };
    // Definitions run in the existing per-call isolated document.
    final bindings =
        '''
var key = ${jsonEncode(key)}, page = ${jsonEncode(page)}, baseUrl = ${jsonEncode(base.toString())};
var __inkLoginInfo = ${jsonEncode(snapshot.loginInfo)};
var __inkLoginHeader = ${jsonEncode(snapshot.loginHeader)};
var __inkSourceVar = ${jsonEncode(initialVariable)};
var __inkKv = ${jsonEncode(snapshot.kv)};
var __inkCache = ${jsonEncode(cachedMap)};
var __inkMemory = ${jsonEncode(snapshot.memoryCache)};
var __inkCookies = ${jsonEncode(cookiesInit)};
var __inkBook = ${jsonEncode(bookInit)};
var __inkBookVarPrefix = ${jsonEncode(bookVarPrefix)};
var __inkMut = { kv: {}, cache: {}, memoryCache: {}, cookies: [] };
var __inkUi = { toasts: [], copied: [], showBrowsers: [], refresh: [], reLoginView: false, updatedLoginData: null };
var book = {
  get name() { return __inkBook.name; },
  get author() { return __inkBook.author; },
  get origin() { return __inkBook.origin; },
  get bookUrl() { return __inkBook.bookUrl; },
  set bookUrl(v) { __inkBook.bookUrl = v == null ? '' : String(v); __inkMut.bookUrl = __inkBook.bookUrl; },
  get tocUrl() { return __inkBook.tocUrl; },
  set tocUrl(v) { __inkBook.tocUrl = v == null ? '' : String(v); __inkMut.tocUrl = __inkBook.tocUrl; },
  getVariable: (k) => {
    const key = String(k == null ? '' : k);
    if (key === '') return JSON.stringify(__inkBook.vars);
    const v = __inkBook.vars[key];
    return v === undefined ? '' : v;
  },
  putVariable: (k, v) => {
    const key = String(k == null ? '' : k);
    const s = v == null ? '' : String(v);
    if (key === '') return s;
    __inkBook.vars[key] = s;
    if (__inkBookVarPrefix) {
      const full = __inkBookVarPrefix + key;
      __inkKv[full] = s;
      __inkMut.kv[full] = s;
    }
    return s;
  },
  getCustomVariable: (k) => book.getVariable(k),
  putCustomVariable: (k, v) => book.putVariable(k, v)
};
function __inkCallBridge(name, args) {
  const reply = JSON.parse(window.__InkBoxHost.call(JSON.stringify({
    name, args: args || []
  })));
  if (reply.error) throw new Error(reply.error);
  return reply.value;
}
function legadoGet(url, headers) {
  return __inkCallBridge('legado.get', [String(url), headers || {}]);
}
function __inkParseCookieMap(raw) {
  const out = {};
  if (!raw) return out;
  for (const part of String(raw).split(';')) {
    const t = part.trim();
    const eq = t.indexOf('=');
    if (eq > 0) {
      const k = t.slice(0, eq).trim();
      if (!['path','domain','expires','max-age','secure','httponly','samesite','priority'].includes(k.toLowerCase())) {
        out[k] = t.slice(eq + 1).trim();
      }
    }
  }
  return out;
}
function __inkCookieHost(url) {
  try {
    return new URL(String(url), baseUrl).hostname.toLowerCase();
  } catch (_) {
    return String(url).trim().toLowerCase().split('/')[0].split(':')[0];
  }
}
function __inkMatchCookieDomains(url) {
  const host = __inkCookieHost(url);
  if (!host) return [];
  const parts = host.split('.');
  const out = [host];
  for (let i = 1; i <= parts.length - 2; i++) out.push(parts.slice(i).join('.'));
  return out.reverse();
}
function __inkJavaMap(src) {
  const m = Object.assign({}, src || {});
  const keysOf = () => Object.keys(m);
  Object.defineProperties(m, {
    get: { value: (k) => (Object.prototype.hasOwnProperty.call(m, String(k)) ? m[String(k)] : null) },
    put: { value: (k, v) => { const prev = Object.prototype.hasOwnProperty.call(m, String(k)) ? m[String(k)] : null; m[String(k)] = v == null ? '' : String(v); return prev; } },
    containsKey: { value: (k) => Object.prototype.hasOwnProperty.call(m, String(k)) },
    size: { value: () => keysOf().length },
    isEmpty: { value: () => keysOf().length === 0 },
    keySet: { value: () => {
      const ks = keysOf();
      return {
        iterator: () => { let i = 0; return { hasNext: () => i < ks.length, next: () => ks[i++] }; },
        toArray: () => ks.slice(),
        size: () => ks.length,
        contains: (k) => ks.includes(String(k))
      };
    }},
    entrySet: { value: () => {
      const es = Object.entries(m).map(([k, v]) => ({ getKey: () => k, getValue: () => v }));
      return {
        iterator: () => { let i = 0; return { hasNext: () => i < es.length, next: () => es[i++] }; },
        size: () => es.length
      };
    }}
  });
  return m;
}
var cookie = Object.freeze({
  cookieToMap: (c) => __inkJavaMap(__inkParseCookieMap(c)),
  mapToCookie: (m) => {
    if (!m || typeof m !== 'object') return '';
    return Object.entries(m).filter(([,v]) => v != null).map(([k,v]) => k + '=' + v).join('; ');
  },
  setCookie: (url, val) => {
    const u = String(url), v = String(val || ''), h = __inkCookieHost(u);
    if (h) { __inkCookies[h] = cookie.mapToCookie(__inkParseCookieMap(v)); }
    __inkMut.cookies.push({op:'set', url:u, value:v});
  },
  replaceCookie: (url, val) => {
    const u = String(url), v = String(val || ''), h = __inkCookieHost(u);
    if (h) {
      const merged = Object.assign(__inkParseCookieMap(__inkCookies[h]), __inkParseCookieMap(v));
      __inkCookies[h] = cookie.mapToCookie(merged);
    }
    __inkMut.cookies.push({op:'replace', url:u, value:v});
  },
  removeCookie: (url) => {
    const u = String(url);
    for (const d of __inkMatchCookieDomains(u)) delete __inkCookies[d];
    __inkMut.cookies.push({op:'remove', url:u});
  },
  getCookie: (url) => {
    const merged = {};
    for (const d of __inkMatchCookieDomains(url)) {
      Object.assign(merged, __inkParseCookieMap(__inkCookies[d]));
    }
    return cookie.mapToCookie(merged);
  },
  getKey: (url, k) => {
    const map = __inkParseCookieMap(cookie.getCookie(url));
    return map[String(k)] || '';
  }
});
var cache = Object.freeze({
  put: (k, v, saveTime) => {
    const keyStr = String(k), valStr = v == null ? '' : (typeof v === 'string' ? v : JSON.stringify(v));
    __inkCache[keyStr] = valStr;
    __inkMut.cache[keyStr] = { value: valStr, ttlSeconds: Number(saveTime) || 0 };
  },
  get: (k) => { const v = __inkCache[String(k)]; return v === undefined ? null : v; },
  getInt: (k) => { const n = parseInt(__inkCache[String(k)], 10); return Number.isNaN(n) ? null : n; },
  getLong: (k) => { const n = parseInt(__inkCache[String(k)], 10); return Number.isNaN(n) ? null : n; },
  getFloat: (k) => { const n = parseFloat(__inkCache[String(k)]); return Number.isNaN(n) ? null : n; },
  getDouble: (k) => { const n = parseFloat(__inkCache[String(k)]); return Number.isNaN(n) ? null : n; },
  delete: (k) => { const keyStr = String(k); delete __inkCache[keyStr]; __inkMut.cache[keyStr] = null; },
  putMemory: (k, v) => { const keyStr = String(k); __inkMemory[keyStr] = v; __inkMut.memoryCache[keyStr] = v; },
  getFromMemory: (k) => { const v = __inkMemory[String(k)]; return v === undefined ? null : v; }
});
var source = Object.freeze({
  bookSourceUrl: ${jsonEncode(source.sourceUrl)},
  bookSourceName: ${jsonEncode(source.name)},
  bookSourceGroup: ${jsonEncode(source.sourceGroup)},
  variableComment: ${jsonEncode(sourceString(config['variableComment']))},
  getVariable: () => __inkSourceVar,
  setVariable: (v) => { __inkSourceVar = v == null ? '' : String(v); __inkMut.sourceVariable = __inkSourceVar; },
  getLoginInfo: () => Object.keys(__inkLoginInfo).length ? JSON.stringify(__inkLoginInfo) : null,
  getLoginInfoMap: () => __inkJavaMap(__inkLoginInfo),
  putLoginInfo: (info) => {
    const parsed = typeof info === 'string' ? JSON.parse(info || '{}') : (info || {});
    __inkLoginInfo = {};
    for (const [k, v] of Object.entries(parsed)) { if (v != null) __inkLoginInfo[String(k)] = String(v); }
    __inkMut.loginInfo = Object.assign({}, __inkLoginInfo);
    __inkMut.loginInfoRemoved = false;
    return true;
  },
  removeLoginInfo: () => { __inkLoginInfo = {}; delete __inkMut.loginInfo; __inkMut.loginInfoRemoved = true; },
  getLoginHeader: () => Object.keys(__inkLoginHeader).length ? JSON.stringify(__inkLoginHeader) : null,
  getLoginHeaderMap: () => __inkJavaMap(__inkLoginHeader),
  putLoginHeader: (header) => {
    const parsed = typeof header === 'string' ? JSON.parse(header || '{}') : (header || {});
    __inkLoginHeader = {};
    for (const [k, v] of Object.entries(parsed)) { if (v != null) __inkLoginHeader[String(k)] = String(v); }
    __inkMut.loginHeader = Object.assign({}, __inkLoginHeader);
    __inkMut.loginHeaderRemoved = false;
    const ck = __inkLoginHeader['Cookie'] || __inkLoginHeader['cookie'];
    if (ck) cookie.setCookie(${jsonEncode(base.toString())}, ck);
  },
  removeLoginHeader: () => { __inkLoginHeader = {}; delete __inkMut.loginHeader; __inkMut.loginHeaderRemoved = true; },
  put: (k, v) => { const s = v == null ? '' : String(v); __inkKv[String(k)] = s; __inkMut.kv[String(k)] = s; return s; },
  get: (k) => { const v = __inkKv[String(k)]; return v === undefined ? '' : v; }
});
class LegadoList extends Array {
  add(value) { this.push(value); return true; }
  get(index) { return this[index]; }
  size() { return this.length; }
}
var Packages = Object.freeze({java: {util: {ArrayList: LegadoList}}});
var java = Object.freeze({
  ajax: (url) => legadoGet(url),
  get: (url, headers) => { const text = legadoGet(url, headers); return {body: () => text, toString: () => text}; },
  post: (url, body, headers) => {
    const res = __inkCallBridge('legado.connect', [String(url), headers || {}, 'POST', body == null ? null : String(body)]);
    return {body: () => res.body || '', code: () => res.code || 200, url: () => res.url || String(url), header: (k) => (res.headers||{})[String(k).toLowerCase()] || '', toString: () => res.body || ''};
  },
  head: (url, headers) => {
    const res = __inkCallBridge('legado.connect', [String(url), headers || {}, 'HEAD', null]);
    return {body: () => '', code: () => res.code || 200, url: () => res.url || String(url), header: (k) => (res.headers||{})[String(k).toLowerCase()] || ''};
  },
  connect: (url, headers) => {
    const res = __inkCallBridge('legado.connect', [String(url), headers || {}, 'GET', null]);
    return {body: () => res.body || '', code: () => res.code || 200, url: () => res.url || String(url), header: (k) => (res.headers||{})[String(k).toLowerCase()] || '', toString: () => res.body || ''};
  },
  webView: (htmlArg, urlArg, jsArg) => __inkCallBridge('legado.webView', [htmlArg == null ? null : String(htmlArg), urlArg == null ? null : String(urlArg), jsArg == null ? null : String(jsArg)]),
  webViewGetSource: (htmlArg, urlArg, jsArg, regexArg) => __inkCallBridge('legado.webViewGetSource', [htmlArg == null ? null : String(htmlArg), urlArg == null ? null : String(urlArg), jsArg == null ? null : String(jsArg), regexArg == null ? null : String(regexArg)]),
  webViewGetOverrideUrl: (htmlArg, urlArg, jsArg, regexArg) => __inkCallBridge('legado.webViewGetOverrideUrl', [htmlArg == null ? null : String(htmlArg), urlArg == null ? null : String(urlArg), jsArg == null ? null : String(jsArg), regexArg == null ? null : String(regexArg)]),
  startBrowser: (url, title) => { __inkUi.showBrowsers.push({url: String(url || ''), title: String(title || '')}); },
  startBrowserAwait: (url, title, refetch) => __inkCallBridge('legado.startBrowserAwait', [String(url || ''), String(title || ''), !!refetch]),
  getVerificationCode: (img) => __inkCallBridge('legado.getVerificationCode', [String(img || '')]),
  showBrowser: (url, htmlArg, preloadJs) => { __inkUi.showBrowsers.push({url: String(url || ''), html: htmlArg == null ? null : String(htmlArg), preloadJs: preloadJs == null ? null : String(preloadJs)}); },
  getWebViewUA: () => typeof navigator !== 'undefined' && navigator.userAgent ? navigator.userAgent : 'Mozilla/5.0',
  getCookie: (tag, k) => k ? cookie.getKey(tag, k) : cookie.getCookie(tag),
  put: (k, v) => source.put(k, v),
  get: (k) => source.get(k),
  encodeURI: (text) => encodeURIComponent(String(text)),
  base64Encode: (text) => __inkCallBridge('legado.base64Encode', [String(text || '')]),
  base64Decode: (text) => __inkCallBridge('legado.base64Decode', [String(text || '')]),
  md5Encode: (text) => __inkCallBridge('legado.md5', [String(text || ''), false]),
  md5Encode16: (text) => __inkCallBridge('legado.md5', [String(text || ''), true]),
  toast: (msg) => { if (msg != null) __inkUi.toasts.push(String(msg)); },
  longToast: (msg) => { if (msg != null) __inkUi.toasts.push(String(msg)); },
  copyText: (text) => { if (text != null) __inkUi.copied.push(String(text)); },
  upLoginData: (data) => {
    const map = {};
    if (data && typeof data === 'object') {
      for (const [k, v] of Object.entries(data)) { if (v != null) map[String(k)] = String(v); }
    }
    __inkLoginInfo = map;
    __inkMut.loginInfo = Object.assign({}, map);
    __inkMut.loginInfoRemoved = false;
    __inkUi.updatedLoginData = map;
  },
  reLoginView: () => { __inkUi.reLoginView = true; },
  refreshExplore: () => { __inkUi.refresh.push('explore'); },
  refreshBookInfo: () => { __inkUi.refresh.push('bookInfo'); },
  refreshToc: () => { __inkUi.refresh.push('toc'); },
  refreshTocUrl: () => { __inkUi.refresh.push('toc'); },
  refreshContent: () => { __inkUi.refresh.push('content'); },
  log: () => {}
});
''';
    final operation = SearchCancellation();
    final detach = cancel.listen(operation.cancel);
    try {
      final raw = await runtime.run(
        scripts: [
          bindings,
          if (library is String && library.trim().isNotEmpty) library,
        ],
        expression:
            '''
(() => {
  var result = ${jsonEncode(result)};
  const value = eval(${jsonEncode(code)});
  return {
    __inkBoxScriptEnvelope: true,
    value: value === undefined ? result : value,
    mut: __inkMut,
    ui: __inkUi
  };
})()
''',
        cancel: operation,
        bridge: (name, args) async {
          operation.check();
          return _dispatchBridge(name, args, base, snapshot, operation);
        },
      );
      if (raw is Map && raw['__inkBoxScriptEnvelope'] == true) {
        final mut = raw['mut'];
        if (activeBookState != null && mut is Map) {
          final updatedBookUrl = mut['bookUrl'];
          if (updatedBookUrl is String && updatedBookUrl.isNotEmpty) {
            activeBookState.bookUrl = updatedBookUrl;
          }
          final updatedTocUrl = mut['tocUrl'];
          if (updatedTocUrl is String && updatedTocUrl.isNotEmpty) {
            activeBookState.tocUrl = updatedTocUrl;
          }
        }
        sessionStore.applyScriptMutations(
          snapshot,
          mut is Map ? Map<String, Object?>.from(mut) : null,
          defaultBaseUri: base,
        );
        await sessionStore.commitScriptSession(source, snapshot);
        final ui = raw['ui'];
        return (
          value: raw['value'],
          meta: ui is Map ? _parseUiResult(raw['value'], ui) : null,
        );
      }
      return (value: raw, meta: null);
    } finally {
      detach();
      operation.cancel();
    }
  }

  Future<Object?> _dispatchBridge(
    String name,
    List<dynamic> args,
    Uri base,
    SourceScriptStateSnapshot snapshot,
    SearchCancellation operation,
  ) async {
    switch (name) {
      case 'legado.md5':
        final text = args.isNotEmpty ? sourceString(args[0]) : '';
        final digest = md5.convert(utf8.encode(text)).toString();
        final is16 = args.length > 1 && args[1] == true;
        return is16 ? digest.substring(8, 24) : digest;
      case 'legado.base64Encode':
        final text = args.isNotEmpty ? sourceString(args[0]) : '';
        return base64Encode(utf8.encode(text));
      case 'legado.base64Decode':
        final text = args.isNotEmpty ? sourceString(args[0]) : '';
        return utf8.decode(base64Decode(text));
      case 'legado.get':
      case 'legado.connect':
        if (args.isEmpty || args.first is! String) {
          throw const SourceException(
            SourceErrorKind.unsupported,
            'Unknown Legado HTTP operation',
          );
        }
        final uri = publicSourceUri(base.resolve(args.first as String).toString());
        final rawHeaders = args.length > 1
            ? sourceMap(args[1])
            : const <String, dynamic>{};
        final method =
            name == 'legado.connect' && args.length > 2 && args[2] != null
                ? sourceString(args[2]).toUpperCase()
                : 'GET';
        final body = name == 'legado.connect' && args.length > 3 && args[3] != null
            ? sourceString(args[3])
            : null;
        final mergedHeaders = <String, String>{
          for (final entry in snapshot.loginHeader.entries)
            entry.key.toLowerCase(): entry.value,
          for (final entry in rawHeaders.entries)
            entry.key.toLowerCase(): sourceString(entry.value),
        };
        final response = await transport.request(
          SourceRequest(
            uri,
            source: source,
            method: method,
            body: body,
            headers: mergedHeaders,
          ),
          operation,
        );
        if (name == 'legado.get') {
          return response.text;
        }
        return {
          'body': response.text,
          'code': response.status,
          'url': response.uri.toString(),
          'headers': response.headers,
        };
      case 'legado.webView':
      case 'legado.webViewGetSource':
      case 'legado.webViewGetOverrideUrl':
        if (runtime is! SourceHeadlessWebViewRunner) {
          throw const SourceException(
            SourceErrorKind.unsupported,
            'Headless WebView requires WebView runtime',
          );
        }
        final runner = runtime as SourceHeadlessWebViewRunner;
        final htmlArg = args.isNotEmpty && args[0] is String ? args[0] as String : null;
        final urlArg = args.length > 1 && args[1] is String && (args[1] as String).trim().isNotEmpty
            ? publicSourceUri(base.resolve((args[1] as String).trim()).toString()).toString()
            : null;
        final jsArg = args.length > 2 && args[2] is String ? args[2] as String : null;
        final regexArg = args.length > 3 && args[3] is String ? args[3] as String : null;
        final seedCookies = await collectSeedCookies(sessionStore, source, urlArg);
        final res = await runner.runHeadlessWebView(
          HeadlessWebViewRequest(
            sourceKey: computeSourceSiteKey(source),
            url: urlArg,
            html: htmlArg,
            js: jsArg,
            sourceRegex: name == 'legado.webViewGetSource' ? regexArg : null,
            overrideUrlRegex: name == 'legado.webViewGetOverrideUrl' ? regexArg : null,
            seedCookies: seedCookies,
          ),
          operation,
        );
        final cookieTargetUrl = res.finalUrl.isNotEmpty ? res.finalUrl : urlArg;
        if (res.cookies.isNotEmpty && cookieTargetUrl != null) {
          sessionStore.applyScriptMutations(
            snapshot,
            {
              'cookies': [
                {'op': 'replace', 'url': cookieTargetUrl, 'value': res.cookies},
              ],
            },
            defaultBaseUri: base,
          );
          await syncCapturedWebViewCookies(
            sessionStore,
            source,
            cookieTargetUrl,
            res.cookies,
          );
        }
        if (name == 'legado.webView') return res.body;
        return res.matchedUrl ?? (res.body.isNotEmpty ? res.body : res.finalUrl);
      case 'legado.startBrowserAwait':
        final delegate = browserDelegate;
        if (delegate == null) {
          throw const SourceException(
            SourceErrorKind.unsupported,
            'Interactive browser unavailable during background script execution',
          );
        }
        final url = args.isNotEmpty ? sourceString(args[0]).trim() : '';
        final target = url.isEmpty
            ? ''
            : publicSourceUri(base.resolve(url).toString()).toString();
        final title = args.length > 1 ? sourceString(args[1]) : source.name;
        final refetch = args.length > 2 ? args[2] == true : true;
        final seedCookies = await collectSeedCookies(sessionStore, source, target);
        final outcome = await delegate(
          SourceBrowserRequest(
            sourceKey: computeSourceSiteKey(source),
            title: title.isEmpty ? source.name : title,
            siteUrl: base.toString(),
            url: target,
            mode: SourceBrowserMode.verification,
            readPage: refetch,
            refetchAfterSuccess: refetch,
            seedCookies: seedCookies,
          ),
        );
        await syncCapturedWebViewCookies(
          sessionStore,
          source,
          outcome.finalUrl ?? target,
          outcome.cookies,
        );
        return outcome.html ?? '';
      case 'legado.getVerificationCode':
        final delegate = captchaDelegate;
        if (delegate == null) {
          return '';
        }
        final imgSrc = args.isNotEmpty ? sourceString(args[0]).trim() : '';
        if (imgSrc.isEmpty) return '';
        return (await delegate(imgSrc)) ?? '';
      default:
        throw SourceException(
          SourceErrorKind.unsupported,
          'Unknown Legado bridge operation: $name',
        );
    }
  }

  static SourceLoginScriptResult _parseUiResult(
    Object? value,
    Map<dynamic, dynamic> ui,
  ) {
    final toasts = <String>[
      if (ui['toasts'] is List)
        for (final t in ui['toasts'] as List)
          if (t != null && '$t'.isNotEmpty) '$t',
    ];
    final copied = <String>[
      if (ui['copied'] is List)
        for (final c in ui['copied'] as List)
          if (c != null) '$c',
    ];
    final showBrowsers = <SourceShowBrowserDirective>[
      if (ui['showBrowsers'] is List)
        for (final item in (ui['showBrowsers'] as List).whereType<Map>())
          SourceShowBrowserDirective(
            url: sourceString(item['url']),
            html: item['html'] as String?,
            preloadJs: item['preloadJs'] as String?,
            title: sourceString(item['title']),
          ),
    ];
    final refresh = <String>[
      if (ui['refresh'] is List)
        for (final r in ui['refresh'] as List)
          if (r != null) '$r',
    ];
    Map<String, String>? updatedLoginData;
    final rawUpdated = ui['updatedLoginData'];
    if (rawUpdated is Map) {
      updatedLoginData = {
        for (final e in rawUpdated.entries)
          if (e.value != null) '${e.key}': '${e.value}',
      };
    }
    return SourceLoginScriptResult(
      value: value,
      toastMessages: toasts,
      copiedTexts: copied,
      updatedLoginData: updatedLoginData,
      reLoginView: ui['reLoginView'] == true,
      showBrowsers: showBrowsers,
      refreshTargets: refresh,
    );
  }
}

class _LegadoRules {
  _LegadoRules(this.response, this.script, this.cancel);
  final SourceResponse response;
  final _LegadoScript script;
  final SearchCancellation cancel;
  late final Document _dom = html.parse(response.text);

  Future<String> text(
    String rule, {
    Object? context,
    String separator = ' ',
    bool readable = false,
  }) async => (await values(rule, context: context, readable: readable))
      .map((node) => _string(node, readable: readable))
      .where((value) => value.isNotEmpty)
      .join(separator)
      .trim();

  Future<List<Object?>> values(
    String rule, {
    Object? context,
    bool readable = false,
  }) async {
    if (rule.trim().isEmpty) return const [];
    cancel.check();
    try {
      return await _run(rule.trim(), context, readable);
    } on SourceException {
      rethrow;
    } catch (_) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Invalid Legado rule or response',
      );
    }
  }

  Future<List<Object?>> _run(
    String rule,
    Object? context,
    bool readable,
  ) async {
    final jsStart = RegExp(r'<js>|@js:', caseSensitive: false).firstMatch(rule);
    var plain = jsStart == null ? rule : rule.substring(0, jsStart.start);
    if (plain.contains('@webview:')) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado rule construct @webview:',
      );
    }
    if (plain.contains('{{') && !plain.contains('@put:') && !plain.contains('@get:')) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado rule construct {{',
      );
    }
    // Resolve @get:{key} and evaluate @put:{k:subRule} against SourceSessionStore KV.
    final putMatch = RegExp(r'@put:\{([^}]*)\}', caseSensitive: false).firstMatch(plain);
    if (putMatch != null) {
      plain = (plain.substring(0, putMatch.start) + plain.substring(putMatch.end)).trim();
      final body = putMatch.group(1) ?? '';
      try {
        final decoded = jsonDecode('{$body}') as Map;
        for (final entry in decoded.entries) {
          final extracted = await text('${entry.value}', context: context, readable: readable);
          await script.sessionStore.putKv(script.source, '${entry.key}', extracted);
        }
      } catch (_) {
        for (final pair in body.split(',')) {
          final colon = pair.indexOf(':');
          if (colon > 0) {
            final k = pair.substring(0, colon).trim().replaceAll('"', '').replaceAll("'", '');
            final r = pair.substring(colon + 1).trim().replaceAll('"', '').replaceAll("'", '');
            final extracted = await text(r, context: context, readable: readable);
            await script.sessionStore.putKv(script.source, k, extracted);
          }
        }
      }
    }
    final getPattern = RegExp(
      r'\{\{@get:\{([^}]+)\}\}\}|@get:\{([^}]+)\}',
      caseSensitive: false,
    );
    final getMatches = getPattern.allMatches(plain).toList();
    if (getMatches.isNotEmpty) {
      await script.sessionStore.ensureLoaded(script.source);
      for (final match in getMatches.reversed) {
        final k = (match.group(1) ?? match.group(2) ?? '').trim();
        final v = await script.sessionStore.getKv(script.source, k) ?? '';
        plain = plain.replaceRange(match.start, match.end, v);
      }
    }
    final segments = plain.split('##');
    final selector = segments.first.trim();
    var results = selector.isEmpty
        ? <Object?>[context ?? response.text]
        : _combine(selector, context, readable);
    for (var i = 1; i < segments.length; i += 2) {
      final pattern = segments[i];
      if (pattern.isEmpty) continue;
      final replacement = i + 1 < segments.length ? segments[i + 1] : '';
      final re = RegExp(pattern);
      results = [
        for (final value in results)
          _string(value).replaceAllMapped(
            re,
            (match) => replacement.replaceAllMapped(RegExp(r'\$(\d+)'), (ref) {
              final group = int.parse(ref[1]!);
              return group <= match.groupCount ? (match[group] ?? '') : '';
            }),
          ),
      ];
    }
    if (jsStart == null) return results;
    final codeStart = jsStart.end;
    final end = jsStart.group(0)!.startsWith('<')
        ? rule.toLowerCase().indexOf('</js>', codeStart)
        : rule.length;
    if (end < 0 ||
        (end != rule.length && rule.substring(end + 5).trim().isNotEmpty)) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado stacked script rules',
      );
    }
    final code = rule.substring(codeStart, end);
    final values = results.map(_string).toList();
    final result = values.length > 1 ? values : values.firstOrNull ?? '';
    final value = await script.evaluate(
      code,
      response.uri,
      cancel,
      result: result,
    );
    return value is List ? value.cast<Object?>() : [value];
  }

  List<Object?> _combine(String rule, Object? context, bool readable) {
    final fallback = rule.split('||');
    if (fallback.length > 1) {
      for (final branch in fallback) {
        final result = _combine(branch.trim(), context, readable);
        if (result.any((value) => _string(value).trim().isNotEmpty)) {
          return result;
        }
      }
      return const [];
    }
    final append = rule.split('&&');
    if (append.length > 1) {
      return [
        for (final branch in append)
          ..._combine(branch.trim(), context, readable),
      ];
    }
    final zip = rule.split('%%');
    if (zip.length > 1) {
      final lists = zip
          .map((branch) => _combine(branch.trim(), context, readable))
          .toList();
      final max = lists.fold<int>(
        0,
        (max, list) => list.length > max ? list.length : max,
      );
      return [
        for (var i = 0; i < max; i++)
          for (final list in lists)
            if (i < list.length) list[i],
      ];
    }
    return _select(rule, context, readable);
  }

  List<Object?> _select(String rule, Object? context, bool readable) {
    final lower = rule.toLowerCase();
    if (lower.startsWith('@json:') ||
        rule.startsWith(r'$') ||
        context is Map ||
        context is List) {
      var path = lower.startsWith('@json:') ? rule.substring(6) : rule;
      final input = context is String
          ? jsonDecode(context)
          : context ?? jsonDecode(response.text);
      if (path.startsWith(r'$.') || path.startsWith(r'$[') || path == r'$') {
        return JsonPath(path).read(input).map((match) => match.value).toList();
      }
      if (input is Map && input.containsKey(path)) return [input[path]];
      if (!path.startsWith('.')) path = '.$path';
      return JsonPath(r'$' + path)
          .read(input)
          .map((match) => match.value)
          .toList();
    }
    final root = context is Node ? context : _dom;
    if (root is Element && root.attributes.containsKey(rule)) {
      return [root.attributes[rule]];
    }
    if (lower.startsWith('@xpath:') ||
        rule.startsWith('/') ||
        rule.startsWith('./')) {
      final path = lower.startsWith('@xpath:') ? rule.substring(7) : rule;
      final xpathRoot = root is Document ? root.documentElement! : root;
      final result = HtmlXPath.node(xpathRoot).query(path);
      if (path.endsWith('text()')) {
        return result.nodes.map((node) => node.text).toList();
      }
      return result.attrs.any((value) => value != null)
          ? result.attrs
          : result.nodes.map((node) => node.node).toList();
    }
    if (lower.startsWith('@css:')) {
      final terms = rule.substring(5).split('@');
      final nodes = terms.first.isEmpty
          ? <Node>[root]
          : _query(root, terms.first);
      return terms.length == 1
          ? nodes
          : _attributes(nodes, terms.last, readable);
    }
    final parts = (lower.startsWith('@@') ? rule.substring(2) : rule).split(
      '@',
    );
    List<Node> nodes = [root];
    for (final (i, part) in parts.indexed) {
      if (part.isEmpty) continue;
      final selector = RegExp(r'^(class|id|tag|text)\.(.*)$').firstMatch(part);
      if (part == 'children') {
        nodes = nodes.expand((node) => node.children).toList();
      } else if (selector != null) {
        var token = selector[2]!;
        int? index;
        final suffix = RegExp(r'\.(-?\d+)$').firstMatch(token);
        if (suffix != null) {
          index = int.parse(suffix[1]!);
          token = token.substring(0, suffix.start);
        }
        final found = <Element>[];
        for (final node in nodes) {
          final candidates = [if (node is Element) node, ..._query(node, '*')];
          final choices = candidates
              .where(
                (element) => switch (selector[1]) {
                  'tag' => element.localName == token,
                  'class' => token.split('.').every(element.classes.contains),
                  'id' => element.id == token,
                  _ => element.text.contains(token),
                },
              )
              .toList();
          if (index == null) {
            found.addAll(choices);
          } else {
            final at = index < 0 ? choices.length + index : index;
            if (at >= 0 && at < choices.length) found.add(choices[at]);
          }
        }
        nodes = found;
      } else if (part == 'text' ||
          part == 'textNodes' ||
          part == 'ownText' ||
          part == 'html' ||
          part == 'all' ||
          i == parts.length - 1 && parts.length > 1) {
        return _attributes(nodes, part, readable);
      } else {
        final numbered = RegExp(r'^(.+)\.(-?\d+)$').firstMatch(part);
        if (numbered == null) {
          nodes = nodes.expand((node) => _query(node, part)).toList();
        } else {
          final index = int.parse(numbered[2]!);
          final selected = <Element>[];
          for (final node in nodes) {
            final matches = _query(node, numbered[1]!);
            final at = index < 0 ? matches.length + index : index;
            if (at >= 0 && at < matches.length) selected.add(matches[at]);
          }
          nodes = selected;
        }
      }
    }
    return nodes;
  }

  List<Element> _query(Node node, String selector) => switch (node) {
    Document document => document.querySelectorAll(selector),
    Element element => element.querySelectorAll(selector),
    _ => const [],
  };

  List<Object?> _attributes(List<Node> nodes, String rule, bool readable) => [
    for (final node in nodes)
      switch (rule) {
        'text' => _string(node, readable: readable),
        'textNodes' || 'ownText' =>
          node.nodes.whereType<Text>().map((child) => child.text).join(' '),
        'html' =>
          node is Element
              ? (readable ? htmlReadingText(node.innerHtml) : node.innerHtml)
              : '',
        'all' =>
          node is Element
              ? (readable ? htmlReadingText(node.outerHtml) : node.outerHtml)
              : '',
        _ => node.attributes[rule],
      },
  ];

  String _string(Object? value, {bool readable = false}) {
    if (value is Element && readable) return htmlReadingText(value.innerHtml);
    if (value is Node) return value.text?.trim() ?? '';
    final raw = value?.toString() ?? '';
    return readable ? htmlReadingTextIfTagged(raw) : raw;
  }
}

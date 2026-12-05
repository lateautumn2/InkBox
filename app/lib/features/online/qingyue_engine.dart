import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_bundled_script.dart';
import 'source_comic.dart';
import 'source_engine.dart';
import 'source_playback.dart';
import 'source_script.dart';
import 'source_transport.dart';

class QingyueEngine implements SourceEngine, SourceComicEngine, SourcePlaybackEngine {
  QingyueEngine(this.runtime, this.bridge);
  final SourceScriptRuntime runtime;
  final QingyueBridge bridge;

  Future<String> _call(
    OnlineSource source,
    String fn,
    List<Object> args,
    SearchCancellation cancel,
  ) async {
    final output = await _evaluate(
      source,
      'typeof $fn === "function" ? $fn(...${jsonEncode(args)}) : null',
      cancel,
      bookList: fn == 'search' || fn == 'find',
      inlineLogin: fn == 'getloginurl',
    );
    if (output == null) {
      throw SourceException(
        SourceErrorKind.unsupported,
        'Qingyue function unavailable: $fn',
      );
    }
    if (output is! String) {
      throw SourceException(
        SourceErrorKind.invalid,
        'Qingyue $fn must return a string',
      );
    }
    return output;
  }

  Future<Object?> _evaluate(
    OnlineSource source,
    String expression,
    SearchCancellation cancel, {
    bool bookList = false,
    SourceHandler? loginHandler,
    bool inlineLogin = false,
    void Function(String)? onToast,
  }) async {
    await bridge.ensureRestored(source);
    final doc = html.parse(source.sourceHtml ?? '');
    final scripts = <String>[];
    var omittedScript = false;
    for (final tag in doc.querySelectorAll('script')) {
      final type = tag.attributes['type']?.toLowerCase();
      if (type != null &&
          !const {
            'text/javascript',
            'application/javascript',
            'module',
          }.contains(type)) {
        continue;
      }
      final src = tag.attributes['src'];
      if (type == 'module' || src != null) {
        final bundled = type == 'module'
            ? null
            : await bundledSourceScript(src!);
        if (bundled != null) {
          scripts.add(bundled);
          tag.remove();
          continue;
        }
        final harmless = src != null && _isHarmlessAnalyticsScript(src);
        if (inlineLogin || harmless) {
          // Some sources include analytics beacons or remote DOM libraries;
          // login and core evaluation stay local without fetching them.
          if (!harmless) {
            omittedScript = true;
          }
          tag.remove();
          continue;
        }
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Qingyue source requires external or module scripts',
        );
      }
      scripts.add(tag.text);
      tag.remove();
    }
    for (final tag in doc.querySelectorAll(
      'iframe,base,meta,object,embed,link,form',
    )) {
      tag.remove();
    }
    final operation = SearchCancellation();
    final remove = cancel.listen(operation.cancel);
    SourceVerificationRequired? verification;
    try {
      final result = await runtime.run(
        scripts: scripts,
        body: doc.body?.innerHtml ?? '',
        expression: expression,
        cancel: operation,
        bridge:
            loginHandler ??
            bridge.handler(
              source,
              operation,
              onVerification: (error) => verification = error,
              onToast: onToast,
              quiet: inlineLogin,
            ),
      );
      // Some sources turn a challenge document into an empty string, array, or object.
      // Let scripts that recovered using another request keep their results.
      if (verification != null &&
          (result == null ||
              (result is String &&
                  RegExp(r'^\s*(\[\s*\]|\{\s*\})?\s*$').hasMatch(result)))) {
        throw verification!;
      }
      return result;
    } on SourceException catch (error) {
      cancel.check();
      if (verification != null) throw verification!;
      if (omittedScript &&
          error.kind == SourceErrorKind.invalid &&
          error.message.contains('ReferenceError')) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Qingyue login requires an unavailable script',
        );
      }
      rethrow;
    } finally {
      remove();
      operation.cancel();
    }
  }

  static String _asyncActionProgram(String code) => '''
    (async () => {
      const code = ${jsonEncode(code)};
      const AsyncFunction = Object.getPrototypeOf(async function(){}).constructor;
      let run;
      try {
        const trimmed = code.trim();
        const expression = trimmed.endsWith(';') ? trimmed.slice(0, -1) : trimmed;
        run = new AsyncFunction('return (\\n' + expression + '\\n)');
      } catch (error) {
        if (!(error instanceof SyntaxError)) throw error;
        run = new AsyncFunction(code);
      }
      return await run();
    })()
  ''';

  Future<bool> applyDiscoveryControl(
    OnlineSource source,
    SourceDiscovery control,
    Map<String, String> values,
    SearchCancellation cancel, {
    void Function(String)? onToast,
  }) async {
    await bridge.ensureRestored(source);
    final write = bridge.handler(source, cancel, onToast: onToast);
    for (final entry in values.entries) {
      await write('cache.set', [entry.key, entry.value]);
    }
    final action = sourceString(
      control.raw[control.type == 0 ? 'js' : 'action'],
    );
    if (action.trim().isEmpty) {
      return control.type >= 2;
    }
    await _evaluate(
      source,
      _asyncActionProgram(action),
      cancel,
      onToast: onToast,
    );
    return bridge.consumeRefreshExplore(source) || control.type >= 2;
  }

  Future<Object?> loginDeclaration(
    OnlineSource source,
    SearchCancellation cancel,
  ) => _call(source, 'getloginurl', const [], cancel);

  void clearLogin(OnlineSource source) => bridge.clearLogin(source);

  static bool _isHarmlessAnalyticsScript(String src) {
    final host = Uri.tryParse(src)?.host.toLowerCase() ?? '';
    return host == 'static.cloudflareinsights.com' ||
        host.endsWith('.cloudflareinsights.com') ||
        host == 'www.google-analytics.com' ||
        host == 'www.googletagmanager.com' ||
        host == 'hm.baidu.com';
  }

  Future<bool?> loginFormAction(
    OnlineSource source,
    Map<String, String> fields,
    SearchCancellation cancel, {
    String? action,
    void Function(String)? onToast,
    Future<String?> Function(String url, String title, {String? html, String? header})?
        onBrowser,
  }) async {
    await bridge.ensureRestored(source);
    final operation = SearchCancellation();
    final stop = cancel.listen(operation.cancel);
    try {
      final login = bridge.beginLogin(
        source,
        operation,
        fields,
        isAction: action != null,
        onToast: onToast,
        onBrowser: onBrowser,
      );
      final program = action == null
          ? '''
            (async () => {
              if (typeof login !== 'function') throw Error('Missing login');
              return await login();
            })()
            '''
          : _asyncActionProgram(action);
      final result = await _evaluate(
        source,
        '''
        (async () => {
          let value = await $program;
          if (typeof value === 'boolean') return value;
          if (typeof value === 'string' && value.length <= 4096) {
            try { value = JSON.parse(value); } catch (_) { return null; }
          }
          if (typeof value === 'boolean') return value;
          if (!value || typeof value !== 'object' || Array.isArray(value)) return null;
          const success = Object.getOwnPropertyDescriptor(value, 'success')?.value;
          const ok = Object.getOwnPropertyDescriptor(value, 'ok')?.value;
          if (typeof success === 'boolean' && typeof ok === 'boolean' && success !== ok) return null;
          if (typeof success === 'boolean') return success;
          return typeof ok === 'boolean' ? ok : null;
        })()
        ''',
        operation,
        loginHandler: login.handler,
        inlineLogin: true,
      );
      operation.check();
      if (result == true || (action != null && result == null)) login.commit();
      return result is bool ? result : null;
    } on SourceException catch (error) {
      if (kDebugMode) {
        debugPrint(
          'Qingyue action#${source.id} [${error.kind.name}]: ${error.message}',
        );
      }
      // A website or script can echo the submitted form in error messages.
      throw SourceException(error.kind, 'Source login action failed');
    } finally {
      stop();
      operation.cancel();
    }
  }

  Future<Object?> _json(
    OnlineSource source,
    String fn,
    List<Object> args,
    SearchCancellation cancel,
  ) async {
    try {
      return jsonDecode(await _call(source, fn, args, cancel));
    } on FormatException {
      throw SourceException(
        SourceErrorKind.invalid,
        'Invalid Qingyue $fn JSON',
      );
    }
  }

  List<dynamic> _list(Object? json, String fn) {
    if (json is List) return json;
    throw SourceException(
      SourceErrorKind.invalid,
      'Qingyue $fn must return a JSON array',
    );
  }

  SourceBook _book(
    int id,
    SourceMap row, {
    SourceMediaKind? mediaKind,
  }) {
    final data = Map<String, dynamic>.of(row);
    final intro = sourceString(data['intro']);
    if (intro.startsWith('@html:')) {
      data['intro'] = htmlReadingText(intro.substring(6));
    }
    return SourceBook.fromJson(
      id,
      data,
      mediaKind: mediaKind ?? SourceMediaKind.qingyue(row['type']),
    );
  }

  Future<List<SourceBook>> _books(
    OnlineSource source,
    String fn,
    List<Object> args,
    SearchCancellation cancel,
  ) async {
    final rows = _list(await _json(source, fn, args, cancel), fn);
    final readableRows = rows
        .map(sourceMap)
        .where((row) => const {
          SourceMediaKind.text,
          SourceMediaKind.comic,
          SourceMediaKind.audio,
          SourceMediaKind.video,
        }.contains(SourceMediaKind.qingyue(row['type'])))
        .toList();
    final results = readableRows
        .map((row) => _book(source.id, row))
        .where((book) => book.nativeId.isNotEmpty && book.title.isNotEmpty)
        .toList();
    if (readableRows.isNotEmpty && results.isEmpty) {
      throw SourceException(
        SourceErrorKind.invalid,
        'Qingyue $fn returned invalid book records',
      );
    }
    return results;
  }

  @override
  Future<List<SourceBook>> search(
    OnlineSource source,
    String key,
    int page,
    SearchCancellation cancel,
  ) => _books(source, 'search', [key, page], cancel);

  @override
  Future<SourceBook> detail(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async {
    final candidate = _book(
      source.id,
      sourceMap(await _json(source, 'info', [book.nativeId], cancel)),
      mediaKind: book.mediaKind,
    );
    if (candidate.title.isEmpty) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Qingyue info did not return a book title',
      );
    }
    final fields = candidate.toJson();
    if (candidate.cover.isEmpty) fields['coverUrl'] = book.cover;
    fields['bookUrl'] = book.nativeId;
    return SourceBook.fromJson(source.id, fields);
  }

  @override
  Future<List<SourceChapter>> toc(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  ) async {
    final json = await _json(source, 'chapter', [
      book.tocUrl.isEmpty ? book.nativeId : book.tocUrl,
      book.nativeId,
    ], cancel);
    final seen = <String>{};
    return [
      for (final (i, row) in _list(json, 'chapter').indexed)
        if (SourceChapter.fromJson(sourceMap(row), i) case final chapter
            when chapter.title.isNotEmpty &&
                (chapter.volume ||
                    chapter.id.isNotEmpty && seen.add(chapter.id)))
          chapter,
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
    final base = publicSourceUri(source.sourceUrl);
    final locator = Uri.tryParse(chapter.id);
    final chapterBase =
        locator != null &&
            (locator.hasAuthority || chapter.id.startsWith('/'))
        ? publicSourceUri(base.resolveUri(locator).toString())
        : base;
    final content = await _call(source, 'content', [
      chapter.id,
      book.nativeId,
      chapter.index,
    ], cancel);
    cancel.check();
    return SourcePlaybackResource.parse(content, base: chapterBase, kind: book.mediaKind);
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
    final base = publicSourceUri(source.sourceUrl);
    final locator = Uri.tryParse(chapter.id);
    final chapterBase =
        locator != null &&
            (locator.hasAuthority || chapter.id.startsWith('/'))
        ? publicSourceUri(base.resolveUri(locator).toString())
        : base;
    final raw = await _call(source, 'content', [
      chapter.id,
      book.nativeId,
      chapter.index,
    ], cancel);
    final pages = SourceComicPages()..add(raw, chapterBase, cancel);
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
    final text = await _call(source, 'content', [
      chapter.id,
      book.nativeId,
      chapter.index,
    ], cancel);
    final rawClean = text
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '')
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), '')
        .trim();
    final clean = htmlReadingTextIfTagged(rawClean);
    if (clean.isEmpty) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Empty Qingyue chapter',
      );
    }
    return clean;
  }

  @override
  Future<List<SourceDiscovery>> discoverEntries(
    OnlineSource source,
    SearchCancellation cancel,
  ) async {
    final rows = _list(
      await _json(source, 'getfinds', const [], cancel),
      'getfinds',
    );
    return [
      for (final row in rows.map(sourceMap))
        if (sourceString(row['title']).isNotEmpty)
          SourceDiscovery(
            sourceString(row['title']),
            sourceString(row['url']).trim(),
            type: int.tryParse(sourceString(row['type'])) ?? 0,
            width: int.tryParse(sourceString(row['width'])) ?? 0,
            raw: row,
          ),
    ];
  }

  @override
  Future<List<SourceBook>> discoverBooks(
    OnlineSource source,
    SourceDiscovery entry,
    int page,
    SearchCancellation cancel,
  ) {
    if (!entry.listsBooks) {
      throw SourceException(
        SourceErrorKind.unsupported,
        'Qingyue discovery control type ${entry.type}',
      );
    }
    return _books(source, 'find', [entry.url, page], cancel);
  }
}

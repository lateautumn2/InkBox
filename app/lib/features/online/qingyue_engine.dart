import 'dart:convert';

import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_script.dart';

class QingyueEngine implements SourceEngine {
  QingyueEngine(this.runtime, this.bridge);
  final SourceScriptRuntime runtime;
  final QingyueBridge bridge;

  Future<String> _call(
    OnlineSource source,
    String fn,
    List<Object> args,
    SearchCancellation cancel,
  ) async {
    final doc = html.parse(source.sourceHtml ?? '');
    final scripts = <String>[];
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
      if (tag.attributes.containsKey('src') || type == 'module') {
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
    try {
      final output = await runtime.run(
        scripts: scripts,
        body: doc.body?.innerHtml ?? '',
        expression:
            'typeof $fn === "function" ? $fn(...${jsonEncode(args)}) : null',
        cancel: operation,
        bridge: bridge.handler(source, operation),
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
    } finally {
      remove();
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

  SourceBook _book(int id, SourceMap row) {
    final data = Map<String, dynamic>.of(row);
    final intro = sourceString(data['intro']);
    if (intro.startsWith('@html:')) {
      data['intro'] = htmlReadingText(intro.substring(6));
    }
    return SourceBook.fromJson(id, data);
  }

  Future<List<SourceBook>> _books(
    OnlineSource source,
    String fn,
    List<Object> args,
    SearchCancellation cancel,
  ) async {
    final rows = _list(await _json(source, fn, args, cancel), fn);
    final textRows = rows
        .map(sourceMap)
        .where((row) => row['type'] == null || sourceString(row['type']) == '0')
        .toList();
    final results = textRows
        .map((row) => _book(source.id, row))
        .where((book) => book.nativeId.isNotEmpty && book.title.isNotEmpty)
        .toList();
    if (textRows.isNotEmpty && results.isEmpty) {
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
    );
    if (candidate.title.isEmpty) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Qingyue info did not return a book title',
      );
    }
    return candidate.withNativeId(book.nativeId);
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
    final clean = text
        .replaceAll('\r\n', '\n')
        .replaceAll(RegExp(r'<img\b[^>]*>', caseSensitive: false), '')
        .replaceAll(RegExp(r'!\[[^\]]*\]\([^)]+\)'), '')
        .trim();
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
            sourceString(row['url']),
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
    if (entry.type != 0 ||
        entry.url.isEmpty ||
        sourceString(entry.raw['js']).isNotEmpty) {
      throw SourceException(
        SourceErrorKind.unsupported,
        'Qingyue discovery control type ${entry.type}',
      );
    }
    return _books(source, 'find', [entry.url, page], cancel);
  }
}

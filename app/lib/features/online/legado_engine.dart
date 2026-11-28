import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:json_path/json_path.dart';
import 'package:xpath_selector_html_parser/xpath_selector_html_parser.dart';

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_script.dart';
import 'source_transport.dart';

class LegadoEngine implements SourceEngine {
  LegadoEngine(this.transport, this.runtime);
  final SourceTransport transport;
  final SourceScriptRuntime runtime;

  SourceMap _config(OnlineSource source) =>
      sourceMap(jsonDecode(source.original));

  Future<SourceResponse> _fetch(
    OnlineSource source,
    String template,
    Uri base,
    SearchCancellation cancel, {
    String key = '',
    int page = 1,
  }) async {
    final expanded = template.replaceAllMapped(
      RegExp(r'\{\{\s*(key|page)\s*\}\}'),
      (match) => match[1] == 'page' ? '$page' : Uri.encodeQueryComponent(key),
    );
    if (expanded.contains('{{') ||
        expanded.startsWith('@js:') ||
        expanded.contains('<js>')) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado dynamic request template',
      );
    }
    final split = RegExp(r',\s*\{').firstMatch(expanded);
    final path = split == null ? expanded : expanded.substring(0, split.start);
    final extra = split == null
        ? <String, dynamic>{}
        : _options(expanded.substring(split.end - 1));
    if (extra['webView'] == true ||
        extra['webJs'] != null ||
        extra['js'] != null) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado WebView request options',
      );
    }
    final sharedHeaders = _config(source)['header'];
    final headers = <String, String>{};
    for (final value in [sharedHeaders, extra['headers']]) {
      final data = value is String && value.trim().isNotEmpty
          ? _options(value)
          : sourceMap(value);
      for (final entry in data.entries) {
        headers[entry.key.toLowerCase()] = sourceString(entry.value);
      }
    }
    final body = extra['body'];
    return transport.request(
      SourceRequest(
        publicSourceUri(base.resolve(path.trim()).toString()),
        method: sourceString(extra['method']).isEmpty
            ? 'GET'
            : sourceString(extra['method']),
        charset: extra['charset'] as String?,
        body: body == null
            ? null
            : body is String
            ? body
            : jsonEncode(body),
        headers: headers,
      ),
      cancel,
    );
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
  ) => _books(
    source,
    entry.url,
    sourceMap(_config(source)['ruleExplore']),
    cancel,
    page: page,
  );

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
      Uri.parse(source.sourceUrl),
      cancel,
      page: page,
      key: key,
    );
    final parser = _LegadoRules(response, runtime, cancel);
    final rows = await parser.values(sourceString(rules['bookList']));
    final books = <SourceBook>[];
    final seen = <String>{};
    for (final row in rows) {
      final fields = await _bookFields(parser, rules, row);
      final book = SourceBook.fromJson(source.id, fields);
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
      Uri.parse(source.sourceUrl),
      cancel,
    );
    final parser = _LegadoRules(response, runtime, cancel);
    final init = sourceString(rules['init']);
    final rows = init.isEmpty ? const <Object?>[] : await parser.values(init);
    final fields = await _bookFields(parser, rules, rows.firstOrNull);
    final merged = book.toJson();
    for (final entry in fields.entries) {
      if (sourceString(entry.value).isNotEmpty) merged[entry.key] = entry.value;
    }
    merged['bookUrl'] = book.nativeId;
    if (sourceString(merged['tocUrl']).isEmpty) {
      merged['tocUrl'] = response.uri.toString();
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
    final seen = <String>{};
    final chapters = <SourceChapter>[];
    final first = book.tocUrl.isEmpty ? book.nativeId : book.tocUrl;
    await _pages(
      source,
      first,
      cancel,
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
        Uri.parse(source.sourceUrl),
        cancel,
      );
      if (response.uri.toString() == stopAt) continue;
      if (response.uri.toString() != target &&
          !seen.add(response.uri.toString())) {
        continue;
      }
      final parser = _LegadoRules(response, runtime, cancel);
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
    final rule = sourceString(_config(source)['exploreUrl']);
    if (rule.trimLeft().startsWith('[') ||
        rule.contains('<js>') ||
        rule.contains('@js:')) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Legado scripted or custom discovery categories',
      );
    }
    return [
      for (final line in rule.split(RegExp(r'\r?\n|&&')))
        if (line.indexOf('::') case final split
            when split > 0 && split + 2 < line.length)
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

class _LegadoRules {
  _LegadoRules(this.response, this.runtime, this.cancel);
  final SourceResponse response;
  final SourceScriptRuntime runtime;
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
    final plain = jsStart == null ? rule : rule.substring(0, jsStart.start);
    for (final unsupported in const ['@put:', '@get:', '{{', '@webview:']) {
      if (plain.contains(unsupported)) {
        throw SourceException(
          SourceErrorKind.unsupported,
          'Legado rule construct $unsupported',
        );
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
    final value = await runtime.run(
      scripts: const [],
      expression:
          '''
(() => {
  var result = ${jsonEncode(result)};
  var baseUrl = ${jsonEncode(response.uri.toString())};
  const value = eval(${jsonEncode(code)});
  return value === undefined ? result : value;
})()
''',
      cancel: cancel,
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
      final input = context ?? jsonDecode(response.text);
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
        nodes = nodes.expand((node) => _query(node, part)).toList();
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
    return value?.toString() ?? '';
  }
}

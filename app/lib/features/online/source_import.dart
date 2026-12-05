import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_transport.dart';

class SourceDraft {
  const SourceDraft({
    required this.engine,
    required this.identity,
    required this.name,
    required this.url,
    required this.group,
    required this.original,
    required this.enabled,
    required this.discoverEnabled,
    required this.searchable,
    required this.discoverable,
    this.scriptHtml,
  });

  final SourceEngineKind engine;
  final String identity, name, url, group, original;
  final bool enabled, discoverEnabled, searchable, discoverable;
  final String? scriptHtml;
}

enum SourceImportChange { add, update, unchanged }

typedef SourceImportEntry = ({
  SourceImportChange change,
  int? id,
  int? revision,
});

SourceImportEntry compareSourceImport(SourceDraft draft, OnlineSource? source) {
  final change = switch (source) {
    null => SourceImportChange.add,
    final source
        when source.original != draft.original ||
            source.sourceHtml != draft.scriptHtml =>
      SourceImportChange.update,
    _ => SourceImportChange.unchanged,
  };
  return (change: change, id: source?.id, revision: source?.revision);
}

class SourceImportConflict implements Exception {
  const SourceImportConflict();
}

class SourcePreview {
  const SourcePreview(this.sources, this.issues);
  final List<SourceDraft> sources;
  final List<String> issues;
}

class SourceWebPageException extends FormatException {
  const SourceWebPageException()
    : super('The URL returned a web page instead of a source definition');
}

class SourceImporter {
  SourceImporter(this.transport);
  final SourceTransport transport;
  static const maxFileSize = 6 * 1024 * 1024;

  Future<SourcePreview> preview(String input, SearchCancellation cancel) async {
    var text = input.trim();
    Uri? origin;
    SourceEngineKind? expected;
    if (RegExp(r'^[a-z][\w+.-]*://', caseSensitive: false).hasMatch(text)) {
      final link = Uri.parse(text);
      var url = text;
      expected = switch ((link.scheme, link.host, link.path)) {
        ('yuedu', 'booksource', '/importonline') ||
        ('legado', 'import', '/bookSource') => SourceEngineKind.legado,
        ('qread', 'import', '/auto') => SourceEngineKind.qingyue,
        _ => null,
      };
      if (expected != null ||
          (link.scheme, link.host, link.path) ==
              ('inkbox', 'sources', '/import')) {
        final targets = link.queryParametersAll['src'];
        if (targets == null ||
            targets.length != 1 ||
            targets.single.trim().isEmpty) {
          throw const SourceAddressException(
            'Import link must have one src value',
          );
        }
        url = targets.single;
      }
      final response = await transport.request(
        SourceRequest(publicSourceUri(url)),
        cancel,
      );
      origin = response.uri;
      text = response.text.trimLeft();
    }
    if (text.length > maxFileSize) {
      throw const FormatException('Source file is too large');
    }
    final sources = <String, SourceDraft>{};
    final issues = <String>[];
    if (text.startsWith('<')) {
      final source = _qingyue(const {}, text, origin: origin);
      sources[source.identity] = source;
    } else {
      final payload = jsonDecode(text);
      final records = payload is List ? payload : <Object?>[payload];
      if (records.length > 500) {
        throw const FormatException('At most 500 sources per import');
      }
      for (final (index, record) in records.indexed) {
        cancel.check();
        try {
          final row = sourceMap(record);
          final draft = row.containsKey('html')
              ? await _qingyueRecord(row, origin, cancel)
              : _legado(row);
          final key = '${draft.engine.name}:${draft.identity}';
          if (sources.containsKey(key)) {
            issues.add('#${index + 1}: duplicate definition');
          }
          sources[key] = draft;
        } catch (error) {
          cancel.check();
          issues.add('#${index + 1}: $error');
        }
      }
    }
    if (expected != null &&
        sources.values.any((draft) => draft.engine != expected)) {
      issues.add(
        'The link suggests ${expected.label}, but the file contains a different engine.',
      );
    }
    return SourcePreview(sources.values.toList(), issues);
  }

  SourceDraft _legado(SourceMap record) {
    final url = sourceString(record['bookSourceUrl']).trim();
    final name = sourceString(record['bookSourceName']).trim();
    publicSourceUri(url);
    if (name.isEmpty ||
        !const [
          'ruleSearch',
          'ruleExplore',
          'ruleBookInfo',
          'ruleToc',
          'ruleContent',
        ].any((key) => record.containsKey(key))) {
      throw const FormatException('Missing Legado name or native rules');
    }
    final kind = SourceMediaKind.legado(record['bookSourceType']);
    final canRead = kind == SourceMediaKind.text ||
        (kind == SourceMediaKind.comic || kind == SourceMediaKind.audio || kind == SourceMediaKind.video) &&
            sourceString(sourceMap(record['ruleContent'])['content']).trim().isNotEmpty;
    return SourceDraft(
      engine: SourceEngineKind.legado,
      identity: url,
      name: name,
      url: url,
      group: sourceString(record['bookSourceGroup']),
      original: jsonEncode(record),
      enabled: record['enabled'] != false,
      discoverEnabled: record['enabledExplore'] == true,
      searchable:
          canRead &&
          sourceString(record['searchUrl']).trim().isNotEmpty &&
          sourceMap(record['ruleSearch']).isNotEmpty,
      discoverable:
          canRead &&
          sourceString(record['exploreUrl']).trim().isNotEmpty &&
          (sourceMap(record['ruleExplore']).isNotEmpty ||
              sourceString(sourceMap(record['ruleSearch'])['bookList'])
                  .trim()
                  .isNotEmpty),
    );
  }

  Future<SourceDraft> _qingyueRecord(
    SourceMap record,
    Uri? origin,
    SearchCancellation cancel,
  ) async {
    var script = sourceString(record['html']).trimLeft();
    if (script.isEmpty) throw const FormatException('Missing Qingyue HTML');
    if (!script.startsWith('<')) {
      final link = origin?.resolve(script) ?? Uri.parse(script);
      final res = await transport.request(
        SourceRequest(publicSourceUri(link.toString())),
        cancel,
      );
      script = res.text;
    }
    return _qingyue(record, script);
  }

  SourceDraft _qingyue(SourceMap record, String markup, {Uri? origin}) {
    final document = html.parse(markup);
    final scripts = document.querySelectorAll('script');
    final names = scripts
        .where((tag) => !tag.attributes.containsKey('src'))
        .map((s) => s.text)
        .join('\n');
    bool has(String name) =>
        RegExp('\\b(?:function\\s+$name\\s*\\(|$name\\s*=)').hasMatch(names);
    if (!has('search') &&
        !has('getfinds') &&
        !(has('chapter') && has('content'))) {
      if (origin != null) throw const SourceWebPageException();
      throw const FormatException('HTML has no Qingyue entry points');
    }
    final declared = sourceString(record['bookSourceUrl']).trim();
    if (record.isNotEmpty && declared.isEmpty) {
      throw const FormatException('Missing Qingyue bookSourceUrl');
    }
    final url = declared.isNotEmpty ? declared : origin?.toString() ?? '';
    if (url.isNotEmpty) publicSourceUri(url);
    final name = sourceString(record['bookSourceName']).trim();
    final title = document.querySelector('title')?.text.trim();
    return SourceDraft(
      engine: SourceEngineKind.qingyue,
      identity: record.isNotEmpty
          ? declared
          : 'html:${origin ?? sha256.convert(utf8.encode(markup))}',
      name: name.isNotEmpty
          ? name
          : (title?.isNotEmpty == true ? title! : 'Qingyue HTML'),
      url: url,
      group: sourceString(record['bookSourceGroup']),
      original: record.isEmpty ? markup : jsonEncode(record),
      scriptHtml: markup,
      enabled: record['enabled'] != false,
      discoverEnabled: record['enabledExplore'] != false,
      searchable: has('search'),
      discoverable: has('getfinds') && has('find'),
    );
  }
}

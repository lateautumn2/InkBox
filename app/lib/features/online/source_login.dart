import 'dart:convert';

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_transport.dart';

enum SourceLoginKind { none, web, form, script, qingyue, unsupported }

class SourceShowBrowserDirective {
  const SourceShowBrowserDirective({
    this.url = '',
    this.html,
    this.preloadJs,
    this.title = '',
    this.refetchAfterSuccess = false,
  });

  final String url;
  final String? html;
  final String? preloadJs;
  final String title;
  final bool refetchAfterSuccess;
}

class SourceLoginScriptResult {
  const SourceLoginScriptResult({
    this.value,
    this.toastMessages = const <String>[],
    this.copiedTexts = const <String>[],
    this.updatedLoginData,
    this.reLoginView = false,
    this.showBrowsers = const <SourceShowBrowserDirective>[],
    this.refreshTargets = const <String>[],
  });

  final Object? value;
  final List<String> toastMessages;
  final List<String> copiedTexts;
  final Map<String, String>? updatedLoginData;
  final bool reLoginView;
  final List<SourceShowBrowserDirective> showBrowsers;
  final List<String> refreshTargets;
}

class SourceRowStyle {
  const SourceRowStyle({
    this.flexGrow = 0,
    this.flexShrink = 1,
    this.flexBasisPercent = -1,
    this.alignSelf = 'auto',
    this.wrapBefore = false,
  });

  final double flexGrow;
  final double flexShrink;
  final double flexBasisPercent;
  final String alignSelf;
  final bool wrapBefore;

  factory SourceRowStyle.fromJson(Object? raw) {
    if (raw is! Map) return const SourceRowStyle();
    return SourceRowStyle(
      flexGrow: (raw['layout_flexGrow'] as num?)?.toDouble() ?? 0,
      flexShrink: (raw['layout_flexShrink'] as num?)?.toDouble() ?? 1,
      flexBasisPercent:
          (raw['layout_flexBasisPercent'] as num?)?.toDouble() ?? -1,
      alignSelf: raw['layout_alignSelf'] == null
          ? 'auto'
          : sourceString(raw['layout_alignSelf']),
      wrapBefore: raw['layout_wrapBefore'] == true,
    );
  }
}

class SourceLoginField {
  const SourceLoginField(
    this.name,
    this.type,
    this.action, {
    this.chars = const <String>[],
    this.defaultValue,
    this.viewName,
    this.style,
  });

  final String name;
  final String type;
  final String action;
  final List<String> chars;
  final String? defaultValue;
  final String? viewName;
  final SourceRowStyle? style;

  String get displayName =>
      (viewName != null && viewName!.trim().isNotEmpty) ? viewName! : name;

  bool get isTextLike => type == 'text' || type == 'password';
}

Uri? qingyueFormOrigin(OnlineSource source) {
  try {
    final record = sourceMap(jsonDecode(source.original));
    final declaredRaw = sourceString(
      record['bookSourceUrl'] ?? record['url'],
    ).trim();
    if (declaredRaw.isEmpty) return null;
    final declared = publicSourceUri(declaredRaw);
    final current = publicSourceUri(source.sourceUrl);
    if (!declared.isScheme('https') ||
        !current.isScheme('https') ||
        declared.origin != current.origin) {
      return null;
    }
    return Uri.parse(current.origin);
  } catch (_) {
    return null;
  }
}

class SourceLogin {
  const SourceLogin._(
    this.kind, {
    this.url,
    this.fields = const <SourceLoginField>[],
    this.dynamicUi = false,
    this.uiScript,
    this.loginUrlScript,
  });

  final SourceLoginKind kind;
  final Uri? url;
  final List<SourceLoginField> fields;
  final bool dynamicUi;
  final String? uiScript;
  final String? loginUrlScript;

  static const _none = SourceLogin._(SourceLoginKind.none);
  static const _unsupported = SourceLogin._(SourceLoginKind.unsupported);

  static final _scriptStartPattern = RegExp(
    r'^(@js:|<js>|function\b|async\s+function\b|var\s|let\s|const\s|\()',
    caseSensitive: false,
  );

  static bool isScriptText(String value) {
    final trimmed = value.trim();
    return trimmed.isNotEmpty &&
        (_scriptStartPattern.hasMatch(trimmed) || trimmed.contains('<js>'));
  }

  factory SourceLogin.fromSource(OnlineSource source) {
    if (source.engine == SourceEngineKind.qingyue.name) {
      final trimmed = source.original.trim();
      if (trimmed.isNotEmpty) {
        try {
          final decoded = jsonDecode(trimmed);
          if (decoded is Map) {
            final record = sourceMap(decoded);
            if (!record.containsKey('login')) return _unsupported;
            return record['login'] == true
                ? const SourceLogin._(SourceLoginKind.qingyue)
                : _none;
          }
        } on FormatException {
          // Standalone Qingyue HTML scripts can live directly in source.original.
        }
      }
      final html = source.sourceHtml ?? source.original;
      return RegExp(r'\bfunction\s+getloginurl\b').hasMatch(html)
          ? const SourceLogin._(SourceLoginKind.qingyue)
          : _none;
    }
    if (source.engine != SourceEngineKind.legado.name) return _unsupported;
    Map<String, dynamic> record;
    try {
      record = sourceMap(jsonDecode(source.original));
    } catch (_) {
      return _unsupported;
    }
    final base = Uri.tryParse(source.sourceUrl);
    final entry = record['loginUrl'];
    final fallbackUrl = entry is String && !isScriptText(entry)
        ? _web(entry.trim(), base: base).url
        : null;
    final loginScript = entry is String && isScriptText(entry)
        ? entry.trim()
        : null;

    final ui = record['loginUi'];
    if (ui != null && (ui is! String || ui.trim().isNotEmpty)) {
      if (ui is String && isScriptText(ui)) {
        return SourceLogin._(
          SourceLoginKind.form,
          url: fallbackUrl,
          dynamicUi: true,
          uiScript: ui.trim(),
          loginUrlScript: loginScript,
        );
      }
      final form = _form(ui, defaultText: true);
      if (form.kind == SourceLoginKind.form) {
        return SourceLogin._(
          form.kind,
          fields: form.fields,
          url: fallbackUrl,
          loginUrlScript: loginScript,
        );
      }
      return form;
    }
    if (entry == null || (entry is String && entry.trim().isEmpty)) {
      return _none;
    }
    if (entry is! String) return _unsupported;
    final value = entry.trim();
    if (isScriptText(value)) {
      return SourceLogin._(
        SourceLoginKind.script,
        loginUrlScript: value,
      );
    }
    return _web(value, base: base);
  }

  factory SourceLogin.fromQingyueResult(OnlineSource source, Object? result) {
    if (result is! String) return _unsupported;
    final value = result.trim();
    if (value.isEmpty) return _unsupported;
    if (value.startsWith('[')) {
      return _form(
        value,
        defaultText: false,
        allowedTypes: const {'text', 'password', 'button', 'toggle', 'select'},
      );
    }
    return _web(value);
  }

  /// Parses static or dynamically evaluated RowUi lists (supporting all
  /// refgd/legado types: `text`, `password`, `button`, `toggle`, `select`).
  static List<SourceLoginField>? parseRowUiList(
    Object? raw, {
    bool defaultText = true,
  }) {
    final parsed = _form(raw, defaultText: defaultText);
    return parsed.kind == SourceLoginKind.form ? parsed.fields : null;
  }

  static SourceLogin _web(String value, {Uri? base}) {
    if (value.isEmpty) return _none;
    if (!RegExp(r'^https?:', caseSensitive: false).hasMatch(value) &&
        RegExp(r'[();\s]').hasMatch(value)) {
      return _unsupported;
    }
    final Uri uri;
    try {
      uri = Uri.parse(value);
    } on FormatException {
      return _unsupported;
    }
    if (uri.hasScheme) {
      try {
        final validated = publicSourceUri(uri.toString());
        return SourceLogin._(
          SourceLoginKind.web,
          url: uri.hasFragment
              ? validated.replace(fragment: uri.fragment)
              : validated,
        );
      } on SourceException {
        return _unsupported;
      }
    }
    if (base == null || !base.hasScheme) return _unsupported;
    final Uri candidate = base.resolveUri(uri);
    final Uri validated;
    try {
      validated = publicSourceUri(candidate.toString());
    } on SourceException {
      return _unsupported;
    }
    return SourceLogin._(
      SourceLoginKind.web,
      url: candidate.hasFragment
          ? validated.replace(fragment: candidate.fragment)
          : validated,
    );
  }

  static SourceLogin _form(
    Object? value, {
    required bool defaultText,
    Set<String> allowedTypes = const {
      'text',
      'password',
      'button',
      'toggle',
      'select',
    },
  }) {
    Object? raw = value;
    if (value is String) {
      try {
        raw = jsonDecode(value);
      } on FormatException {
        return _unsupported;
      }
    }
    if (raw is! List || raw.isEmpty) return _unsupported;
    final rows = <SourceLoginField>[];
    for (final item in raw) {
      if (item is! Map) return _unsupported;
      final name = item['name'];
      final type = item['type'] ?? (defaultText ? 'text' : null);
      final action = item['action'];
      if (name is! String || name.trim().isEmpty) return _unsupported;
      if (type is! String || !allowedTypes.contains(type)) {
        return _unsupported;
      }
      if (action != null && action is! String) return _unsupported;

      final rawChars = item['chars'];
      final chars = rawChars is List
          ? rawChars.map((e) => '$e').toList(growable: false)
          : const <String>[];
      final rawDefault = item['default'];
      final defaultValue = rawDefault == null ? null : '$rawDefault';
      final rawViewName = item['viewName'];
      final viewName = rawViewName is String ? rawViewName : null;
      final style = item['style'] != null
          ? SourceRowStyle.fromJson(item['style'])
          : null;

      rows.add(
        SourceLoginField(
          name,
          type,
          action as String? ?? '',
          chars: chars,
          defaultValue: defaultValue,
          viewName: viewName,
          style: style,
        ),
      );
    }
    return SourceLogin._(SourceLoginKind.form, fields: List.unmodifiable(rows));
  }
}

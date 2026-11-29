import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart';
import '../../data/db/app_database.dart';
import 'legado_engine.dart';
import 'qingyue_engine.dart';
import 'source_engine.dart';
import 'source_login.dart';
import 'source_session_store.dart';
import 'source_webview.dart';
import 'source_webview_win.dart';

enum _LoginSheetMenuAction {
  viewHeader,
  clearHeader,
  openWeb,
  forgetSession,
}

/// Unified source login sheet supporting both **Legado** (`RowUi` static/dynamic
/// forms with `text`/`password`/`button`/`select`/`toggle`, `FlexChildStyle`,
/// `upLoginData`, `reLoginView`, `showBrowser`, `loginHeader` inspect/clear)
/// and **Qingyue** (`getloginurl` forms and actions).
Future<bool> showSourceLoginSheet(
  BuildContext context, {
  required OnlineSource source,
  required SourceEngine engine,
  required SourceLogin spec,
  SourceSessionStore? sessionStore,
}) async {
  if (engine is QingyueEngine) {
    final origin = qingyueFormOrigin(source);
    if (origin == null || spec.kind != SourceLoginKind.form) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.l10n.qyLoginOriginMissing)),
      );
      return false;
    }
    return await showInkBottomSheet<bool>(
          context: context,
          builder: (_) => _SourceLoginFormSheet(
            source: source,
            engine: engine,
            spec: spec,
            qingyueOrigin: origin,
            sessionStore: sessionStore,
          ),
        ) ??
        false;
  }
  if (spec.kind != SourceLoginKind.form &&
      spec.kind != SourceLoginKind.script) {
    return false;
  }
  return await showInkBottomSheet<bool>(
        context: context,
        builder: (_) => _SourceLoginFormSheet(
          source: source,
          engine: engine,
          spec: spec,
          sessionStore: sessionStore,
        ),
      ) ??
      false;
}

/// Maps source script/login failures to user-facing localized text without
/// leaking raw server responses or HTML payloads.
String describeSourceActionError(
  BuildContext context,
  Object error, {
  required bool isQingyue,
}) {
  final l10n = context.l10n;
  if (error is SourceException) {
    return switch (error.kind) {
      SourceErrorKind.timeout => l10n.sourceTimeout,
      SourceErrorKind.network => l10n.sourceNetwork,
      SourceErrorKind.verification => l10n.sourceVerification,
      _ => isQingyue ? l10n.qyLoginFailed : l10n.sourceLoginFormFailed,
    };
  }
  return isQingyue ? l10n.qyLoginFailed : l10n.sourceLoginFormFailed;
}

/// Opens the platform browser for a source login/browse action, seeding saved
/// cookies first and syncing captured cookies back to [sessionStore].
Future<SourceBrowserOutcome> openSourceInteractiveBrowser(
  BuildContext context, {
  required OnlineSource source,
  required SourceSessionStore? sessionStore,
  required SourceBrowserRequest request,
}) async {
  final seeds = request.seedCookies.isNotEmpty
      ? request.seedCookies
      : (request.url.isNotEmpty
            ? await collectSeedCookies(sessionStore, source, request.url)
            : const <String>[]);
  if (!context.mounted) return const SourceBrowserOutcome();
  final effectiveRequest = seeds == request.seedCookies
      ? request
      : SourceBrowserRequest(
          sourceKey: request.sourceKey,
          title: request.title,
          siteUrl: request.siteUrl,
          url: request.url,
          requestUrl: request.requestUrl,
          html: request.html,
          preloadJs: request.preloadJs,
          headers: request.headers,
          userAgent: request.userAgent,
          seedCookies: seeds,
          mode: request.mode,
          readPage: request.readPage,
          refetchAfterSuccess: request.refetchAfterSuccess,
          autoFinish: request.autoFinish,
          returnHtml: request.returnHtml,
        );
  final outcome = await openPlatformSourceBrowser(
    context,
    effectiveRequest,
    l10n: context.l10n,
  );
  await syncCapturedWebViewCookies(
    sessionStore,
    source,
    outcome.finalUrl ?? request.url,
    outcome.cookies,
  );
  return outcome;
}

/// Prompts the user to enter a verification code rendered from a data URI or
/// HTTPS image URL (`java.getVerificationCode`).
Future<String?> showSourceCaptchaDialog(
  BuildContext context,
  String imageSource,
) {
  return showInkModal<String?>(
    context: context,
    title: context.l10n.sourceVerification,
    builder: (dialog) => _CaptchaPromptBody(
      imageSource: imageSource,
      onSubmit: (value) => Navigator.pop(dialog, value),
    ),
    actionsBuilder: (dialog) => [
      TextButton(
        onPressed: () => Navigator.pop(dialog),
        child: Text(context.l10n.cancel),
      ),
    ],
  );
}

class _CaptchaPromptBody extends StatefulWidget {
  const _CaptchaPromptBody({
    required this.imageSource,
    required this.onSubmit,
  });

  final String imageSource;
  final ValueChanged<String> onSubmit;

  @override
  State<_CaptchaPromptBody> createState() => _CaptchaPromptBodyState();
}

class _CaptchaPromptBodyState extends State<_CaptchaPromptBody> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _buildCaptchaPreview() {
    final raw = widget.imageSource.trim();
    if (raw.startsWith('data:image/')) {
      final comma = raw.indexOf(',');
      if (comma > 0) {
        final meta = raw.substring(0, comma).toLowerCase();
        final payload = raw.substring(comma + 1).replaceAll(RegExp(r'\s+'), '');
        if (meta.contains(';base64')) {
          try {
            final bytes = base64Decode(payload);
            return Image.memory(
              bytes,
              height: 84,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            );
          } catch (_) {
            // Fall through cleanly if base64 image is malformed.
          }
        }
      }
    }
    final uri = Uri.tryParse(raw);
    if (uri != null && uri.isScheme('https')) {
      return Image.network(
        raw,
        height: 84,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    return const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: _buildCaptchaPreview()),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          autofocus: true,
          onSubmitted: widget.onSubmit,
          decoration: InputDecoration(
            labelText: l10n.sourceVerification,
            suffixIcon: IconButton(
              tooltip: l10n.confirm,
              onPressed: () => widget.onSubmit(_controller.text),
              icon: const InkIconWidget(InkIcon.check),
            ),
          ),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () => widget.onSubmit(_controller.text),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}

class _SourceLoginFormSheet extends StatefulWidget {
  const _SourceLoginFormSheet({
    required this.source,
    required this.engine,
    required this.spec,
    this.qingyueOrigin,
    this.sessionStore,
  });

  final OnlineSource source;
  final SourceEngine engine;
  final SourceLogin spec;
  final Uri? qingyueOrigin;
  final SourceSessionStore? sessionStore;

  @override
  State<_SourceLoginFormSheet> createState() => _SourceLoginFormSheetState();
}

class _SourceLoginFormSheetState extends State<_SourceLoginFormSheet> {
  late List<SourceLoginField> _fields;
  final Map<String, TextEditingController> _inputs =
      <String, TextEditingController>{};
  final Map<String, String> _values = <String, String>{};
  final Map<String, Timer> _debounceTimers = <String, Timer>{};

  SearchCancellation? _operation;
  bool _loadingDynamicUi = false;
  String? _tip;
  Timer? _tipTimer;
  bool _confirmedCustomAction = false;
  bool _sessionUpdated = false;

  bool get _isQingyue => widget.engine is QingyueEngine;

  LegadoEngine? get _legadoEngine =>
      widget.engine is LegadoEngine ? widget.engine as LegadoEngine : null;

  SourceSessionStore? get _store =>
      widget.sessionStore ??
      _legadoEngine?.sessionStore ??
      (widget.engine is QingyueEngine
          ? (widget.engine as QingyueEngine).bridge.sessionStore
          : null);

  bool get _hasInput {
    if (_isQingyue) {
      return _inputs.isEmpty ||
          _inputs.values.any((field) => field.text.isNotEmpty);
    }
    return _fields.isNotEmpty;
  }

  @override
  void initState() {
    super.initState();
    _fields = widget.spec.fields;
    _rebuildFieldState(const <String, String>{});
    unawaited(_hydrateInitialState());
  }

  bool _hasJsFieldExpression() => _fields.any((field) {
    final name = field.name.trim();
    final viewName = (field.viewName ?? '').trim();
    return SourceLogin.isScriptText(name) ||
        RegExp(r'^[A-Za-z_$][\w$.]*\([^)]*\)\s*;?$').hasMatch(name) ||
        SourceLogin.isScriptText(viewName) ||
        RegExp(r'^[A-Za-z_$][\w$.]*\([^)]*\)\s*;?$').hasMatch(viewName);
  });

  Future<void> _hydrateInitialState() async {
    final store = _store;
    final savedInfo = store != null
        ? await store.loadLoginInfoMap(widget.source)
        : const <String, String>{};
    final needsEval = widget.spec.dynamicUi || _hasJsFieldExpression();
    if (needsEval && _legadoEngine != null) {
      if (mounted) setState(() => _loadingDynamicUi = true);
      final cancel = SearchCancellation();
      try {
        final evaluated = await _legadoEngine!.evaluateLoginUi(
          widget.source,
          cancel,
        );
        if (!mounted || cancel.cancelled) return;
        if (evaluated.isNotEmpty) {
          _fields = evaluated;
        }
      } catch (_) {
        if (mounted && widget.spec.dynamicUi) {
          _showTip(context.l10n.sourceLoginFormFailed);
        }
      } finally {
        if (mounted) setState(() => _loadingDynamicUi = false);
      }
    }
    if (!mounted) return;
    setState(() => _rebuildFieldState(savedInfo));
  }

  void _rebuildFieldState(Map<String, String> savedInfo) {
    final existingValues = Map<String, String>.from(_values);
    for (final ctrl in _inputs.values) {
      ctrl.dispose();
    }
    _inputs.clear();
    _values.clear();

    for (final field in _fields) {
      final initial =
          savedInfo[field.name] ??
          existingValues[field.name] ??
          field.defaultValue ??
          (field.type == 'toggle'
              ? 'false'
              : (field.type == 'select' && field.chars.isNotEmpty
                    ? field.chars.first
                    : ''));
      if (field.isTextLike) {
        final controller = TextEditingController(text: initial);
        _inputs[field.name] = controller;
        _values[field.name] = initial;
      } else if (field.type != 'button') {
        _values[field.name] = initial;
      }
    }
  }

  Map<String, String> _collectCurrentValues() {
    final result = Map<String, String>.from(_values);
    for (final entry in _inputs.entries) {
      result[entry.key] = entry.value.text;
    }
    return result;
  }

  void _applyUpdatedLoginData(Map<String, String> updated) {
    if (!mounted) return;
    setState(() {
      for (final entry in updated.entries) {
        _values[entry.key] = entry.value;
        final ctrl = _inputs[entry.key];
        if (ctrl != null && ctrl.text != entry.value) {
          ctrl.text = entry.value;
        }
      }
    });
  }

  @override
  void dispose() {
    _operation?.cancel();
    _tipTimer?.cancel();
    for (final timer in _debounceTimers.values) {
      timer.cancel();
    }
    for (final controller in _inputs.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _showTip(String message) {
    _tipTimer?.cancel();
    setState(() => _tip = message);
    _tipTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _tip = null);
    });
  }

  Future<void> _handleLegadoDirectives(SourceLoginScriptResult res) async {
    for (final text in res.copiedTexts) {
      if (text.isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: text));
      }
    }
    if (res.updatedLoginData != null) {
      _applyUpdatedLoginData(res.updatedLoginData!);
    }
    if (res.reLoginView && _legadoEngine != null) {
      final cancel = SearchCancellation();
      try {
        final reloaded = await _legadoEngine!.evaluateLoginUi(
          widget.source,
          cancel,
        );
        if (mounted && !cancel.cancelled) {
          final latest = _store != null
              ? await _store!.loadLoginInfoMap(widget.source)
              : _collectCurrentValues();
          setState(() {
            _fields = reloaded;
            _rebuildFieldState(latest);
          });
        }
      } catch (_) {}
    }
    for (final directive in res.showBrowsers) {
      if (!mounted) return;
      await openSourceInteractiveBrowser(
        context,
        source: widget.source,
        sessionStore: _store,
        request: SourceBrowserRequest(
          sourceKey: computeSourceSiteKey(widget.source),
          title: directive.title.isNotEmpty
              ? directive.title
              : widget.source.name,
          siteUrl: widget.source.sourceUrl,
          url: directive.url,
          html: directive.html,
          preloadJs: directive.preloadJs,
          mode: SourceBrowserMode.browse,
        ),
      );
    }
    if (mounted && res.toastMessages.isNotEmpty) {
      _showTip(res.toastMessages.last);
    }
  }

  Map<String, String> _parseHeaderMap(String? raw) {
    if (raw == null || raw.trim().isEmpty) return const <String, String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return const <String, String>{};
      return {
        for (final entry in decoded.entries)
          if ('${entry.key}'.trim().isNotEmpty)
            '${entry.key}'.trim(): '${entry.value ?? ''}',
      };
    } catch (_) {
      return const <String, String>{};
    }
  }

  Future<String?> _openQingyueBrowser(
    String url,
    String title, {
    String? html,
    String? header,
  }) async {
    if (!mounted) return null;
    final outcome = await openSourceInteractiveBrowser(
      context,
      source: widget.source,
      sessionStore: _store,
      request: SourceBrowserRequest(
        sourceKey: computeSourceSiteKey(widget.source),
        title: title.isNotEmpty ? title : widget.source.name,
        siteUrl: widget.source.sourceUrl,
        url: url,
        html: html,
        headers: _parseHeaderMap(header),
        mode: SourceBrowserMode.browse,
        returnHtml: true,
      ),
    );
    return outcome.html;
  }

  Future<void> _submit({
    SourceLoginField? field,
    bool isLongClick = false,
  }) async {
    if (_operation != null || (field == null && !_hasInput)) return;
    final l10n = context.l10n;

    if (_isQingyue &&
        field != null &&
        !_confirmedCustomAction &&
        _inputs.values.any((input) => input.text.isNotEmpty)) {
      final origin = widget.qingyueOrigin!;
      final allowed = await showInkModal<bool>(
        context: context,
        title: l10n.qyLoginFormTitle,
        builder: (_) =>
            Text(l10n.qyLoginButtonConfirm(field.name, origin.origin)),
        actionsBuilder: (dialog) => [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(l10n.confirm),
          ),
        ],
      );
      if (!mounted || allowed != true || _operation != null) return;
      _confirmedCustomAction = true;
    }

    final cancel = SearchCancellation();
    _tipTimer?.cancel();
    setState(() {
      _operation = cancel;
      _tip = null;
    });
    final payload = _collectCurrentValues();
    final toasts = <String>[];
    try {
      if (_isQingyue) {
        final qy = widget.engine as QingyueEngine;
        final result = await qy.loginFormAction(
          widget.source,
          payload,
          cancel,
          action: field?.action,
          onToast: (message) {
            toasts.add(message);
            if (mounted && !cancel.cancelled) {
              _showTip(message);
            }
          },
          onBrowser: _openQingyueBrowser,
        );
        if (!mounted || cancel.cancelled) return;
        switch (result) {
          case true:
            _sessionUpdated = true;
            if (payload.values.any((value) => value.isNotEmpty)) {
              await _store?.putLoginInfo(widget.source, payload);
            }
            if (!mounted || cancel.cancelled) return;
            if (field == null) {
              Navigator.pop(context, true);
            } else if (toasts.isEmpty) {
              _showTip(l10n.qyLoginActionDone);
            }
          case false:
            if (toasts.isEmpty) {
              _showTip(l10n.qyLoginFailed);
            }
          case null:
            if (field == null && toasts.isEmpty) {
              _showTip(l10n.qyLoginUnconfirmed);
            }
        }
        return;
      }

      final legado = _legadoEngine;
      if (legado == null) return;
      final action = field?.action;
      final res = await legado.executeLogin(
        widget.source,
        payload,
        cancel,
        actionScript: (field != null && (action ?? '').trim().isNotEmpty)
            ? action
            : null,
        isLongClick: isLongClick,
        browserOverride: (request) => openSourceInteractiveBrowser(
          context,
          source: widget.source,
          sessionStore: _store,
          request: request,
        ),
        captchaOverride: (imageSource) =>
            showSourceCaptchaDialog(context, imageSource),
      );
      if (!mounted || cancel.cancelled) return;
      await _handleLegadoDirectives(res);
      if (!mounted || cancel.cancelled) return;
      _sessionUpdated = true;
      if (field == null) {
        Navigator.pop(context, true);
      } else if (res.toastMessages.isEmpty) {
        _showTip(l10n.qyLoginActionDone);
      }
    } catch (error) {
      if (mounted && !cancel.cancelled) {
        _showTip(
          describeSourceActionError(context, error, isQingyue: _isQingyue),
        );
      }
    } finally {
      if (mounted) setState(() => _operation = null);
    }
  }

  void _onFieldInputChanged(SourceLoginField field, String value) {
    _values[field.name] = value;
    setState(() {});
    if (!_isQingyue && field.action.trim().isNotEmpty) {
      _debounceTimers[field.name]?.cancel();
      _debounceTimers[field.name] = Timer(
        const Duration(milliseconds: 480),
        () {
          if (mounted) unawaited(_submit(field: field));
        },
      );
    }
  }

  Future<void> _openHeaderDialog() async {
    final l10n = context.l10n;
    final store = _store;
    final headers = store == null
        ? const <String, String>{}
        : await store.loadLoginHeaderMap(widget.source);
    if (!mounted) return;
    if (headers.isEmpty) {
      _showTip(l10n.sourceLoginHeaderEmpty);
      return;
    }
    final formatted = const JsonEncoder.withIndent('  ').convert(headers);
    await showInkModal<void>(
      context: context,
      title: l10n.sourceLoginViewHeader,
      builder: (_) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 280),
        child: SingleChildScrollView(
          child: SelectableText(
            formatted,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ),
      actionsBuilder: (dialog) => [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: formatted));
            if (dialog.mounted) Navigator.pop(dialog);
            if (mounted) _showTip(l10n.sourceLoginHeaderCopied);
          },
          child: Text(l10n.copy),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: Text(l10n.close),
        ),
      ],
    );
  }

  Future<void> _onMenuSelected(_LoginSheetMenuAction action) async {
    final l10n = context.l10n;
    final store = _store;
    switch (action) {
      case _LoginSheetMenuAction.viewHeader:
        await _openHeaderDialog();
      case _LoginSheetMenuAction.clearHeader:
        if (store != null) await store.removeLoginHeader(widget.source);
        if (mounted) _showTip(l10n.sourceLoginCleared);
      case _LoginSheetMenuAction.openWeb:
        final url = widget.spec.url;
        if (url == null || !mounted) return;
        final outcome = await openSourceInteractiveBrowser(
          context,
          source: widget.source,
          sessionStore: store,
          request: SourceBrowserRequest(
            sourceKey: computeSourceSiteKey(widget.source),
            title: widget.source.name,
            siteUrl: widget.source.sourceUrl,
            url: url.toString(),
            mode: SourceBrowserMode.login,
          ),
        );
        if (mounted && outcome.saved) {
          _sessionUpdated = true;
          _showTip(l10n.sourceLoginSaved);
        }
      case _LoginSheetMenuAction.forgetSession:
        if (store != null) await store.clearAuth(widget.source);
        if (widget.engine is QingyueEngine) {
          (widget.engine as QingyueEngine).clearLogin(widget.source);
        }
        await sourceSiteChannel
            .invokeMethod<void>('clear', {
              'key': computeSourceSiteKey(widget.source),
            })
            .catchError((Object _) {});
        if (mounted) {
          _sessionUpdated = true;
          setState(() => _rebuildFieldState(const <String, String>{}));
          _showTip(l10n.sourceLoginCleared);
        }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final busy = _operation != null || _loadingDynamicUi;
    final hasLegadoMenu = !_isQingyue || widget.spec.url != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              tooltip: l10n.close,
              onPressed: () => Navigator.pop(context, _sessionUpdated),
              icon: const InkIconWidget(InkIcon.close),
            ),
            Expanded(
              child: Text(
                '${l10n.qyLoginFormTitle} · ${widget.source.name}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            if (hasLegadoMenu)
              IconButton(
                tooltip: l10n.sourceLoginMenu,
                onPressed: busy
                    ? null
                    : () async {
                        final selected =
                            await showInkOptionSheet<_LoginSheetMenuAction>(
                              context: context,
                              title: l10n.sourceLoginMenu,
                              options: [
                                if (!_isQingyue)
                                  InkOptionItem(
                                    value: _LoginSheetMenuAction.viewHeader,
                                    label: l10n.sourceLoginViewHeader,
                                  ),
                                if (!_isQingyue)
                                  InkOptionItem(
                                    value: _LoginSheetMenuAction.clearHeader,
                                    label: l10n.sourceLoginClearHeader,
                                  ),
                                if (widget.spec.url != null)
                                  InkOptionItem(
                                    value: _LoginSheetMenuAction.openWeb,
                                    label: l10n.sourceOpenLoginWeb,
                                  ),
                                InkOptionItem(
                                  value: _LoginSheetMenuAction.forgetSession,
                                  label: l10n.sourceForgetSession,
                                ),
                              ],
                            );
                        if (mounted && selected != null) {
                          await _onMenuSelected(selected);
                        }
                      },
                icon: const Icon(Icons.more_horiz),
              ),
            IconButton(
              tooltip: l10n.save,
              onPressed: busy || !_hasInput ? null : () => _submit(),
              icon: const InkIconWidget(InkIcon.check),
            ),
          ],
        ),
        if (busy) const LinearProgressIndicator(),
        if (_tip case final message?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 10),
              child: Text(
                message,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.qingyueOrigin case final origin?)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(l10n.qyLoginSendTo(origin.origin)),
                  ),
                _buildFlexFields(context, busy),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFlexFields(BuildContext context, bool busy) {
    final hasFlexHints = _fields.any(
      (f) =>
          f.style != null &&
          (f.style!.flexBasisPercent > 0 || f.style!.wrapBefore),
    );
    if (!hasFlexHints) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final field in _fields)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _buildFieldControl(context, field, busy),
            ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : 360.0;
        const gap = 8.0;
        final rows = <List<SourceLoginField>>[];
        var currentRow = <SourceLoginField>[];
        var usedRatio = 0.0;

        for (final field in _fields) {
          final style = field.style;
          final ratio = (style != null && style.flexBasisPercent > 0)
              ? style.flexBasisPercent.clamp(0.15, 1.0)
              : 1.0;
          final forceBreak =
              style?.wrapBefore == true ||
              usedRatio + ratio > 1.02;
          if (currentRow.isNotEmpty && forceBreak) {
            rows.add(currentRow);
            currentRow = <SourceLoginField>[];
            usedRatio = 0.0;
          }
          currentRow.add(field);
          usedRatio += ratio;
        }
        if (currentRow.isNotEmpty) rows.add(currentRow);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Row(
                  children: [
                    for (final (i, field) in row.indexed) ...[
                      if (i > 0) const SizedBox(width: gap),
                      SizedBox(
                        width: _computeFlexItemWidth(row, field, maxW, gap),
                        child: _buildFieldControl(context, field, busy),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  double _computeFlexItemWidth(
    List<SourceLoginField> row,
    SourceLoginField field,
    double maxWidth,
    double gap,
  ) {
    final usable = (maxWidth - gap * (row.length - 1)).clamp(80.0, maxWidth);
    final totalBasis = row.fold<double>(0.0, (sum, item) {
      final p = item.style?.flexBasisPercent ?? -1;
      return sum + (p > 0 ? p : 1.0 / row.length);
    });
    final itemBasis = (field.style?.flexBasisPercent ?? -1) > 0
        ? field.style!.flexBasisPercent
        : (1.0 / row.length);
    final normalized = totalBasis > 0 ? (itemBasis / totalBasis) : 1.0 / row.length;
    return (usable * normalized).clamp(64.0, usable);
  }

  Widget _buildFieldControl(
    BuildContext context,
    SourceLoginField field,
    bool busy,
  ) {
    final tokens = InkBoxTokens.of(context);
    switch (field.type) {
      case 'button':
        final disabled = busy || (_isQingyue && field.action.trim().isEmpty);
        return OutlinedButton(
          onPressed: disabled ? null : () => _submit(field: field),
          onLongPress: (disabled || _isQingyue)
              ? null
              : () => _submit(field: field, isLongClick: true),
          child: Text(
            field.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      case 'toggle':
        final active =
            (_values[field.name] ?? field.defaultValue ?? '').toLowerCase() ==
                'true' ||
            _values[field.name] == '1';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: tokens.subtleBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  field.displayName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Switch(
                value: active,
                onChanged: busy
                    ? null
                    : (next) async {
                        setState(() {
                          _values[field.name] = next ? 'true' : 'false';
                        });
                        if (field.action.trim().isNotEmpty) {
                          await _submit(field: field);
                        }
                      },
              ),
            ],
          ),
        );
      case 'select':
        final options = field.chars.isEmpty
            ? <String>[
                if ((field.defaultValue ?? '').isNotEmpty) field.defaultValue!,
              ]
            : field.chars;
        final current = _values[field.name] ??
            (options.isNotEmpty ? options.first : '');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              field.displayName,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final option in options)
                  InkPillChip(
                    label: option,
                    selected: option == current,
                    onTap: busy
                        ? null
                        : () async {
                            setState(() => _values[field.name] = option);
                            if (field.action.trim().isNotEmpty) {
                              await _submit(field: field);
                            }
                          },
                  ),
              ],
            ),
          ],
        );
      default:
        return TextField(
          controller: _inputs[field.name],
          onChanged: (val) => _onFieldInputChanged(field, val),
          readOnly: busy,
          obscureText: field.type != 'text',
          autocorrect: false,
          enableSuggestions: false,
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(labelText: field.displayName),
        );
    }
  }
}

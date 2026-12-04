import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/md3_surface.dart' show InkCircleButton;
import '../../core/widgets/ink_controls.dart';
import '../../data/db/app_database.dart';
import 'legado_engine.dart';
import 'online_library.dart';
import 'qingyue_engine.dart';
import 'source_engine.dart';
import 'source_login.dart';
import 'source_login_sheet.dart';
import 'source_session_store.dart';
import 'source_site_session.dart';
import 'source_webview.dart' hide sourceSiteChannel;
import 'source_webview_win.dart';

Future<SourceBrowserOutcome> _openWebsite(
  BuildContext context,
  OnlineSource source,
  Uri url, {
  required SourceBrowserMode mode,
  required String doneLabel,
  Uri? requestUri,
  Map<String, String> headers = const <String, String>{},
}) {
  final customUserAgent = headers.entries
      .where((entry) => entry.key.toLowerCase() == 'user-agent')
      .map((entry) => entry.value)
      .firstOrNull;
  final readPage = mode == SourceBrowserMode.verification;
  return openPlatformSourceBrowser(
    context,
    SourceBrowserRequest(
      sourceKey: sourceSiteKey(source),
      title: source.name,
      siteUrl: source.sourceUrl,
      url: url.toString(),
      requestUrl: requestUri?.toString(),
      headers: headers,
      userAgent: customUserAgent,
      mode: mode,
      readPage: readPage,
      refetchAfterSuccess: readPage,
    ),
    l10n: context.l10n,
    doneLabel: doneLabel,
  );
}

final _activeVerificationDialogs = Expando<bool>('activeVerificationDialog');

enum _VerificationDialogAction { verify, retry }

/// Opens the site verification browser flow for [verification] and runs
/// [retry] on success.
Future<void> verifySourceVerification(
  BuildContext context,
  OnlineSource source,
  SourceVerificationRequired verification,
  VoidCallback? retry,
) async {
  final canRead = verification.method.toUpperCase() == 'GET';
  try {
    final result = await _openWebsite(
      context,
      source,
      verification.uri,
      mode: canRead
          ? SourceBrowserMode.verification
          : SourceBrowserMode.browse,
      doneLabel: context.l10n.sourceReturnRetry,
      requestUri: verification.requestUri,
      headers: verification.headers,
    );
    if (!context.mounted || retry == null) return;
    if (result.hasSessionData) {
      await syncCapturedWebViewCookies(
        _resolveSessionStore(context, source),
        source,
        result.finalUrl ?? verification.uri.toString(),
        result.cookies,
        fallbackUrl: verification.uri.toString(),
        fallbackCookies: result.urlCookies,
        userAgent: result.userAgent,
      );
    }
    if (!context.mounted) return;
    if (result.html case final html?) {
      final responseUrl = result.responseUrl;
      final responseUri = responseUrl == null
          ? verification.uri
          : Uri.tryParse(responseUrl);
      if (!canRead ||
          responseUri == null ||
          !responseUri.isScheme('https') ||
          responseUri.userInfo.isNotEmpty ||
          (responseUri.hasPort && responseUri.port != 443)) {
        _notice(context, context.l10n.sourceVerificationPageNotReady);
        return;
      }
      ManualSourcePage(
        source,
        responseUri,
        html,
        requestUri: verification.requestUri,
      ).retry(retry, continuation: verification);
    } else if (result.retry) {
      retry();
    }
  } on PlatformException catch (error) {
    if (context.mounted) _websiteError(context, error);
  } on MissingPluginException {
    if (context.mounted) {
      _notice(context, context.l10n.sourceUnavailable);
    }
  }
}

/// Prompts the user in an MD3 dialog when [verification] is triggered.
Future<void> showSourceVerificationDialog(
  BuildContext context, {
  required OnlineSource source,
  required SourceVerificationRequired verification,
  required VoidCallback? retry,
}) async {
  if (!context.mounted) return;
  final navigator = Navigator.maybeOf(context);
  if (navigator == null || _activeVerificationDialogs[navigator] == true) {
    return;
  }
  _activeVerificationDialogs[navigator] = true;
  final l10n = context.l10n;
  final host = verification.uri.host;
  final target = host.isNotEmpty ? host : verification.uri.toString();
  _VerificationDialogAction? action;
  try {
    action = await showDialog<_VerificationDialogAction>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(l10n.sourceVerification),
        content: Text('${source.name} · $target'),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(l10n.cancel),
          ),
          OutlinedButton(
            onPressed: retry == null
                ? null
                : () => Navigator.of(dialog).pop(
                      _VerificationDialogAction.retry,
                    ),
            child: Text(l10n.retry),
          ),
          FilledButton(
            onPressed: retry == null
                ? null
                : () => Navigator.of(dialog).pop(
                      _VerificationDialogAction.verify,
                    ),
            child: Text(l10n.sourceOpenVerification),
          ),
        ],
      ),
    );
  } finally {
    _activeVerificationDialogs[navigator] = false;
  }
  if (!context.mounted || action == null) return;
  switch (action) {
    case _VerificationDialogAction.verify:
      await verifySourceVerification(context, source, verification, retry);
    case _VerificationDialogAction.retry:
      retry?.call();
  }
}

class SourceFailureActions extends StatelessWidget {
  const SourceFailureActions({
    super.key,
    required this.source,
    required this.error,
    required this.retry,
  });
  final OnlineSource source;
  final Object error;
  final VoidCallback? retry;

  @override
  Widget build(BuildContext context) {
    if (error case final SourceVerificationRequired verification) {
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          FilledButton(
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: retry == null
                ? null
                : () => verifySourceVerification(
                      context,
                      source,
                      verification,
                      retry,
                    ),
            child: Text(context.l10n.sourceOpenVerification),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 14),
            ),
            onPressed: retry,
            child: Text(context.l10n.retry),
          ),
        ],
      );
    }
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
      ),
      onPressed: retry,
      child: Text(context.l10n.retry),
    );
  }
}

void _notice(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

SourceSessionStore? _resolveSessionStore(
  BuildContext context,
  OnlineSource source,
) {
  try {
    final engine = ProviderScope.containerOf(
      context,
      listen: false,
    ).read(onlineLibraryProvider).engine(source);
    return switch (engine) {
      LegadoEngine e => e.sessionStore,
      QingyueEngine q => q.bridge.sessionStore,
      _ => null,
    };
  } catch (_) {
    return null;
  }
}

void _websiteError(BuildContext context, PlatformException error) {
  final strings = context.l10n;
  _notice(context, switch (error.code) {
    'address' => strings.siteAddressUnsupported,
    'busy' => strings.siteAlreadyOpen,
    _ => strings.sourceBrowserUnsupported,
  });
}

Future<void> visitSourceWebsite(
  BuildContext context,
  OnlineSource source,
  Uri uri,
) async {
  try {
    await _openWebsite(
      context,
      source,
      uri,
      mode: SourceBrowserMode.browse,
      doneLabel: context.l10n.close,
    );
  } on PlatformException catch (error) {
    if (context.mounted) _websiteError(context, error);
  } on MissingPluginException {
    if (context.mounted) _notice(context, context.l10n.sourceUnavailable);
  }
}

Future<bool> openSourceLoginAction(
  BuildContext context,
  OnlineSource source, {
  OnlineLibrary? library,
  SourceEngine? engine,
  SearchCancellation? cancel,
  bool clear = false,
}) async {
  final declaration = SourceLogin.fromSource(source);
  if (!clear && declaration.kind == SourceLoginKind.none) {
    _notice(context, context.l10n.sourceNoLogin);
    return false;
  }
  final effectiveCancel = cancel ?? SearchCancellation();
  final resolvedLibrary =
      library ??
      ProviderScope.containerOf(
        context,
        listen: false,
      ).read<OnlineLibrary>(onlineLibraryProvider);
  final resolvedEngine = engine ?? resolvedLibrary.engine(source);
  final sessionStore = switch (resolvedEngine) {
        LegadoEngine e => e.sessionStore,
        QingyueEngine q => q.bridge.sessionStore,
        _ => null,
      } ??
      SourceSessionStore();
  try {
    if (clear) {
      if (resolvedEngine is QingyueEngine) resolvedEngine.clearLogin(source);
      await sessionStore.clearAuth(source);
      await sourceSiteChannel
          .invokeMethod<void>('clear', {'key': sourceSiteKey(source)})
          .catchError((Object _) {});
      if (context.mounted) _notice(context, context.l10n.sourceLoginCleared);
      return true;
    }
    var effectiveDeclaration = declaration;
    if (effectiveDeclaration.kind == SourceLoginKind.qingyue &&
        resolvedEngine is QingyueEngine) {
      final result = await resolvedEngine.loginDeclaration(
        source,
        effectiveCancel,
      );
      if (!context.mounted || effectiveCancel.cancelled) return false;
      effectiveDeclaration = SourceLogin.fromQingyueResult(source, result);
    }
    if (effectiveDeclaration.kind == SourceLoginKind.form) {
      final accepted = await showSourceLoginSheet(
        context,
        source: source,
        engine: resolvedEngine,
        spec: effectiveDeclaration,
        sessionStore: sessionStore,
      );
      if (context.mounted && accepted) {
        _notice(context, context.l10n.sourceLoginSaved);
      }
      return accepted;
    }
    if (effectiveDeclaration.kind == SourceLoginKind.script &&
        resolvedEngine is LegadoEngine) {
      final scriptResult = await resolvedEngine.executeLogin(
        source,
        const <String, String>{},
        effectiveCancel,
        browserOverride: (request) => openSourceInteractiveBrowser(
          context,
          source: source,
          sessionStore: sessionStore,
          request: request,
        ),
        captchaOverride: (imageSource) =>
            showSourceCaptchaDialog(context, imageSource),
      );
      if (!context.mounted || effectiveCancel.cancelled) return false;
      for (final text in scriptResult.copiedTexts) {
        if (text.isNotEmpty) {
          await Clipboard.setData(ClipboardData(text: text));
        }
      }
      for (final browser in scriptResult.showBrowsers) {
        if (!context.mounted) return false;
        await openSourceInteractiveBrowser(
          context,
          source: source,
          sessionStore: sessionStore,
          request: SourceBrowserRequest(
            sourceKey: sourceSiteKey(source),
            title: browser.title.isNotEmpty ? browser.title : source.name,
            siteUrl: source.sourceUrl,
            url: browser.url,
            html: browser.html,
            preloadJs: browser.preloadJs,
            mode: SourceBrowserMode.browse,
          ),
        );
      }
      if (context.mounted) {
        final msg = scriptResult.toastMessages.isNotEmpty
            ? scriptResult.toastMessages.last
            : context.l10n.sourceLoginSaved;
        _notice(context, msg);
      }
      return true;
    }
    final url = effectiveDeclaration.url;
    if (url == null) {
      _notice(context, context.l10n.sourceLoginScriptOnly);
      return false;
    }
    final answer = await _openWebsite(
      context,
      source,
      url,
      mode: SourceBrowserMode.login,
      doneLabel: context.l10n.sourceUseAccount,
    );
    if (answer.hasSessionData) {
      await syncCapturedWebViewCookies(
        sessionStore,
        source,
        answer.finalUrl ?? url.toString(),
        answer.cookies,
        fallbackUrl: url.toString(),
        fallbackCookies: answer.urlCookies,
        userAgent: answer.userAgent,
      );
    }
    if (context.mounted && !effectiveCancel.cancelled && answer.saved) {
      _notice(context, context.l10n.sourceLoginSaved);
      return true;
    }
    return answer.hasSessionData;
  } on PlatformException catch (error) {
    if (context.mounted) _websiteError(context, error);
    return false;
  } on MissingPluginException {
    if (context.mounted) _notice(context, context.l10n.sourceUnavailable);
    return false;
  } on SourceException catch (error) {
    if (context.mounted && !effectiveCancel.cancelled) {
      _notice(
        context,
        describeSourceActionError(
          context,
          error,
          isQingyue: declaration.kind == SourceLoginKind.qingyue,
        ),
      );
    }
    return false;
  }
}

class SourceLoginActions extends ConsumerStatefulWidget {
  const SourceLoginActions({
    super.key,
    required this.source,
    this.direct = false,
    this.onLoginChanged,
  });
  final OnlineSource source;
  final bool direct;
  final VoidCallback? onLoginChanged;
  @override
  ConsumerState<SourceLoginActions> createState() => _SourceLoginActionsState();
}

class _SourceLoginActionsState extends ConsumerState<SourceLoginActions> {
  late SourceLogin _declaration;
  SearchCancellation? _operation;

  @override
  void initState() {
    super.initState();
    _declaration = SourceLogin.fromSource(widget.source);
  }

  @override
  void didUpdateWidget(SourceLoginActions oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.source.id != oldWidget.source.id ||
        widget.source.revision != oldWidget.source.revision) {
      _operation?.cancel();
      _operation = null;
      _declaration = SourceLogin.fromSource(widget.source);
    }
  }

  @override
  void dispose() {
    _operation?.cancel();
    super.dispose();
  }

  Future<void> _open(bool clear) async {
    if (_operation != null) return;
    final source = widget.source;
    final cancel = SearchCancellation();
    setState(() => _operation = cancel);
    try {
      final library = ref.read(onlineLibraryProvider);
      final changed = await openSourceLoginAction(
        context,
        source,
        library: library,
        cancel: cancel,
        clear: clear,
      );
      if (mounted && changed) {
        widget.onLoginChanged?.call();
      }
    } finally {
      if (mounted && identical(_operation, cancel)) {
        setState(() => _operation = null);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (widget.direct) {
      return InkCircleButton(
        bare: true,
        icon: const InkIconWidget(InkIcon.user),
        tooltip: l10n.sourceWebsiteLogin,
        onPressed: _operation == null ? () => _open(false) : null,
      );
    }
    if (_declaration.kind == SourceLoginKind.none) {
      return const SizedBox.shrink();
    }
    return TextButton(
      onPressed: _operation != null
          ? null
          : () async {
              final source = widget.source;
              final choice = await showInkOptionSheet<bool>(
                context: context,
                title: l10n.sourceWebsiteLogin,
                options: [
                  if (source.enabled)
                    InkOptionItem(value: false, label: l10n.sourceWebsiteLogin),
                  InkOptionItem(value: true, label: l10n.sourceForgetSession),
                ],
              );
              if (mounted && choice != null && widget.source.id == source.id) {
                await _open(choice);
              }
            },
      child: Text(l10n.sourceWebsiteLogin),
    );
  }
}

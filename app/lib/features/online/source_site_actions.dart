import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/floating_surface.dart' show InkCircleButton;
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

Future<Map<String, Object?>?> _openWebsite(
  BuildContext context,
  OnlineSource source,
  Uri url, {
  bool login = false,
  bool readPage = false,
  bool visit = false,
  Uri? requestUri,
  Map<String, String> headers = const <String, String>{},
}) async {
  final strings = context.l10n;
  final customUserAgent = headers.entries
      .where((entry) => entry.key.toLowerCase() == 'user-agent')
      .map((entry) => entry.value)
      .firstOrNull;
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    final outcome = await showWindowsSourceBrowser(
      context,
      SourceBrowserRequest(
        sourceKey: sourceSiteKey(source),
        title: source.name,
        siteUrl: source.sourceUrl,
        url: url.toString(),
        requestUrl: requestUri?.toString(),
        headers: headers,
        userAgent: customUserAgent,
        mode: login
            ? SourceBrowserMode.login
            : (readPage
                  ? SourceBrowserMode.verification
                  : SourceBrowserMode.browse),
        readPage: readPage,
        refetchAfterSuccess: readPage,
      ),
      closeLabel: strings.close,
      backLabel: strings.siteBack,
      forwardLabel: strings.siteForward,
      refreshLabel: strings.refresh,
      doneLabel: visit
          ? strings.close
          : login
          ? strings.sourceUseAccount
          : strings.sourceReturnRetry,
      notReadyLabel: strings.sourcePageNotReady,
      verificationNotReadyLabel: strings.sourceVerificationPageNotReady,
    );
    if (!outcome.saved && !outcome.retry && !outcome.error && outcome.html == null) {
      return null;
    }
    return <String, Object?>{
      'saved': outcome.saved,
      'retry': outcome.retry,
      if (outcome.error) 'error': true,
      if (outcome.html != null) 'html': outcome.html,
      if (outcome.responseUrl != null) 'responseUrl': outcome.responseUrl,
      if (outcome.finalUrl != null) 'finalUrl': outcome.finalUrl,
      if (outcome.cookies.isNotEmpty) 'cookies': outcome.cookies,
      if (outcome.urlCookies.isNotEmpty) 'urlCookies': outcome.urlCookies,
      if (outcome.userAgent != null) 'userAgent': outcome.userAgent,
    };
  }
  return sourceSiteChannel.invokeMapMethod<String, Object?>('open', {
    'key': sourceSiteKey(source),
    'site': source.sourceUrl,
    'url': url.toString(),
    if (requestUri != null) 'requestUrl': requestUri.toString(),
    if (headers.isNotEmpty) 'headersJson': jsonEncode(headers),
    if (customUserAgent != null) 'userAgent': customUserAgent,
    'login': login,
    'readPage': readPage,
    'mode': login ? 'login' : (readPage ? 'verification' : 'browse'),
    'name': source.name,
    'dark': Theme.of(context).brightness == Brightness.dark,
    'close': strings.close,
    'back': strings.siteBack,
    'forward': strings.siteForward,
    'refresh': strings.refresh,
    'done': visit
        ? strings.close
        : login
        ? strings.sourceUseAccount
        : strings.sourceReturnRetry,
    'notReady': strings.sourcePageNotReady,
    'verificationPageNotReady': strings.sourceVerificationPageNotReady,
  });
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

  Future<void> _verify(
    BuildContext context,
    SourceVerificationRequired verification,
  ) async {
    final canRead = verification.method.toUpperCase() == 'GET';
    try {
      final result = await _openWebsite(
        context,
        source,
        verification.uri,
        readPage: canRead,
        requestUri: verification.requestUri,
        headers: verification.headers,
      );
      if (!context.mounted || result == null || retry == null) return;
      final cookies = result['cookies'];
      final urlCookies = result['urlCookies'] as String?;
      final finalUrl = result['finalUrl'] as String?;
      final userAgent = result['userAgent'] as String?;
      final sessionStore = _resolveSessionStore(context, source);
      if ((cookies is String && cookies.isNotEmpty) ||
          (urlCookies != null && urlCookies.isNotEmpty) ||
          (userAgent != null && userAgent.isNotEmpty)) {
        await syncCapturedWebViewCookies(
          sessionStore,
          source,
          finalUrl ?? verification.uri.toString(),
          cookies is String ? cookies : '',
          fallbackUrl: verification.uri.toString(),
          fallbackCookies: urlCookies,
          userAgent: userAgent,
        );
      }
      if (!context.mounted) return;
      if (result['html'] case final String html) {
        final rawUrl = result['responseUrl'];
        final responseUri = rawUrl is String
            ? Uri.tryParse(rawUrl)
            : verification.uri;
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
        ).retry(retry!, continuation: verification);
      } else if (result['retry'] == true) {
        retry!();
      }
    } on PlatformException catch (error) {
      if (context.mounted) _websiteError(context, error);
    } on MissingPluginException {
      if (context.mounted) {
        _notice(context, context.l10n.sourceUnavailable);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (error case final SourceVerificationRequired verification) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(40, 40),
            ),
            onPressed: retry == null
                ? null
                : () => _verify(context, verification),
            child: Text(context.l10n.sourceOpenVerification),
          ),
          TextButton(
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(40, 40),
            ),
            onPressed: retry,
            child: Text(context.l10n.retry),
          ),
        ],
      );
    }
    return TextButton(onPressed: retry, child: Text(context.l10n.retry));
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
    await _openWebsite(context, source, uri, visit: true);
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
    final answer = await _openWebsite(context, source, url, login: true);
    var updated = false;
    if (answer != null) {
      final cookies = answer['cookies'];
      final urlCookies = answer['urlCookies'] as String?;
      final finalUrl = answer['finalUrl'] as String?;
      final userAgent = answer['userAgent'] as String?;
      if ((cookies is String && cookies.isNotEmpty) ||
          (urlCookies != null && urlCookies.isNotEmpty) ||
          (userAgent != null && userAgent.isNotEmpty)) {
        await syncCapturedWebViewCookies(
          sessionStore,
          source,
          finalUrl ?? url.toString(),
          cookies is String ? cookies : '',
          fallbackUrl: url.toString(),
          fallbackCookies: urlCookies,
          userAgent: userAgent,
        );
        updated = true;
      }
    }
    if (context.mounted &&
        !effectiveCancel.cancelled &&
        answer?['saved'] == true) {
      _notice(context, context.l10n.sourceLoginSaved);
      return true;
    }
    return updated;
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

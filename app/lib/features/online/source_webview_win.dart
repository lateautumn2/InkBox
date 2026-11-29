import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/inkbox_theme.dart';
import '../../l10n/app_localizations.dart';
import 'source_webview.dart';

/// Launches a Windows floating-HWND WebView2 interactive browser dialog
/// (referencing autobcb/webview_win_floating's layout model: Flutter controls
/// occupy a header bar strictly outside the WebView2 HWND rectangle).
Future<SourceBrowserOutcome> showWindowsSourceBrowser(
  BuildContext context,
  SourceBrowserRequest request, {
  required String closeLabel,
  required String backLabel,
  required String forwardLabel,
  required String refreshLabel,
  required String doneLabel,
  required String notReadyLabel,
  required String verificationNotReadyLabel,
}) async {
  final result = await Navigator.of(context, rootNavigator: true)
      .push<SourceBrowserOutcome>(
        DialogRoute<SourceBrowserOutcome>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => _WindowsSourceBrowserDialog(
            request: request,
            closeLabel: closeLabel,
            backLabel: backLabel,
            forwardLabel: forwardLabel,
            refreshLabel: refreshLabel,
            doneLabel: doneLabel,
            notReadyLabel: notReadyLabel,
            verificationNotReadyLabel: verificationNotReadyLabel,
          ),
        ),
      );
  return result ?? const SourceBrowserOutcome();
}

class _WindowsSourceBrowserDialog extends StatefulWidget {
  const _WindowsSourceBrowserDialog({
    required this.request,
    required this.closeLabel,
    required this.backLabel,
    required this.forwardLabel,
    required this.refreshLabel,
    required this.doneLabel,
    required this.notReadyLabel,
    required this.verificationNotReadyLabel,
  });

  final SourceBrowserRequest request;
  final String closeLabel;
  final String backLabel;
  final String forwardLabel;
  final String refreshLabel;
  final String doneLabel;
  final String notReadyLabel;
  final String verificationNotReadyLabel;

  @override
  State<_WindowsSourceBrowserDialog> createState() =>
      _WindowsSourceBrowserDialogState();
}

class _WindowsSourceBrowserDialogState
    extends State<_WindowsSourceBrowserDialog> {
  final GlobalKey _viewportKey = GlobalKey();
  int? _viewId;
  bool _loading = true;
  bool _failed = false;
  bool _closed = false;
  String _currentUrl = '';
  String _pageTitle = '';
  String? _tip;
  Rect? _lastRect;
  Timer? _cfTimer;
  MethodChannelHandler? _channelDetach;

  @override
  void initState() {
    super.initState();
    _currentUrl = widget.request.url;
    _pageTitle = widget.request.title;
    _initWebView();
  }

  Future<void> _initWebView() async {
    _channelDetach = _FloatingWebViewEvents.register(this);
    try {
      final viewId = await sourceSiteChannel.invokeMethod<int>(
        'createFloating',
        {'key': widget.request.sourceKey},
      );
      if (!mounted || _closed || viewId == null) {
        if (viewId != null) {
          await sourceSiteChannel.invokeMethod<void>('destroyFloating', {
            'viewId': viewId,
          });
        }
        return;
      }
      _viewId = viewId;
      _syncBounds();
      await sourceSiteChannel.invokeMethod<void>('setVisible', {
        'viewId': viewId,
        'visible': true,
      });
      if ((widget.request.html ?? '').isNotEmpty &&
          widget.request.url.trim().isEmpty) {
        await sourceSiteChannel.invokeMethod<void>('loadHtml', {
          'viewId': viewId,
          'html': widget.request.html,
          'userAgent': widget.request.userAgent ?? '',
        });
      } else {
        await sourceSiteChannel.invokeMethod<void>('loadUrl', {
          'viewId': viewId,
          'url': widget.request.url,
          'userAgent': widget.request.userAgent ?? '',
          'seedCookies': widget.request.seedCookies,
        });
      }
    } catch (_) {
      if (mounted) {
        Navigator.of(context).pop(const SourceBrowserOutcome(error: true));
      }
    }
  }

  void _syncBounds() {
    final viewId = _viewId;
    if (viewId == null || _closed || !mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_closed || !mounted) return;
      final box = _viewportKey.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.hasSize) return;
      final dpr = MediaQuery.devicePixelRatioOf(context);
      final topLeft = box.localToGlobal(Offset.zero) * dpr;
      final bottomRight =
          box.localToGlobal(Offset(box.size.width, box.size.height)) * dpr;
      final rect = Rect.fromLTRB(
        topLeft.dx.roundToDouble(),
        topLeft.dy.roundToDouble(),
        bottomRight.dx.roundToDouble(),
        bottomRight.dy.roundToDouble(),
      );
      if (_lastRect == rect) return;
      _lastRect = rect;
      sourceSiteChannel.invokeMethod<void>('setBounds', {
        'viewId': viewId,
        'left': rect.left.toInt(),
        'top': rect.top.toInt(),
        'right': rect.right.toInt(),
        'bottom': rect.bottom.toInt(),
      });
    });
  }

  void _onPageStarted(String url) {
    _cfTimer?.cancel();
    if (!mounted) return;
    setState(() {
      _loading = true;
      _failed = false;
      _tip = null;
      if (url.isNotEmpty) _currentUrl = url;
    });
  }

  Future<void> _onPageFinished(String url, bool success) async {
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = !success;
      if (url.isNotEmpty) _currentUrl = url;
    });
    final viewId = _viewId;
    if (viewId == null) return;
    final preload = widget.request.preloadJs;
    if (preload != null && preload.trim().isNotEmpty) {
      await sourceSiteChannel.invokeMethod<String>('evalJs', {
        'viewId': viewId,
        'script': preload,
      });
    }
    if (widget.request.autoFinish &&
        widget.request.mode == SourceBrowserMode.verification) {
      _cfTimer?.cancel();
      _cfTimer = Timer.periodic(const Duration(milliseconds: 800), (t) async {
        if (!mounted || _closed || _viewId != viewId) {
          t.cancel();
          return;
        }
        final ok = await sourceSiteChannel.invokeMethod<String>('evalJs', {
          'viewId': viewId,
          'script':
              "typeof window._cf_chl_opt === 'undefined' && !document.querySelector('#challenge-running,#challenge-stage,iframe[src*=\"challenges.cloudflare.com\"]') ? 'true' : 'false'",
        });
        if (ok == 'true') {
          t.cancel();
          unawaited(_finishDone());
        }
      });
    }
  }

  void _onTitleChanged(String title) {
    if (!mounted || title.trim().isEmpty) return;
    setState(() => _pageTitle = title.trim());
  }

  Future<void> _finishDone() async {
    final viewId = _viewId;
    if (viewId == null || _closed) return;
    if (widget.request.mode == SourceBrowserMode.login) {
      final startOrigin = Uri.tryParse(widget.request.url)?.origin;
      final siteOrigin = Uri.tryParse(widget.request.siteUrl)?.origin;
      final curOrigin = Uri.tryParse(_currentUrl)?.origin;
      if (curOrigin == null ||
          (curOrigin != startOrigin && curOrigin != siteOrigin)) {
        setState(() => _tip = widget.notReadyLabel);
        return;
      }
      final cookies =
          await sourceSiteChannel.invokeMethod<String>('getFloatingCookies', {
            'viewId': viewId,
            'url': _currentUrl.isNotEmpty ? _currentUrl : widget.request.url,
          }) ??
          '';
      _closed = true;
      await _disposeNative();
      if (mounted) {
        Navigator.of(context).pop(
          SourceBrowserOutcome(
            saved: true,
            finalUrl: _currentUrl,
            cookies: cookies,
          ),
        );
      }
      return;
    }

    String? html;
    if (widget.request.readPage) {
      html = await sourceSiteChannel.invokeMethod<String>('evalJs', {
        'viewId': viewId,
        'script':
            '(() => { if (!document.body || document.querySelector(\'input[type="password"],form#captcha-form,#challenge-running,#challenge-stage,iframe[src*="challenges.cloudflare.com"]\')) return ""; const body = document.body.cloneNode(true); body.querySelectorAll("script,style,form,input,button,select,textarea,iframe,object,embed,meta,link,template,noscript,svg,[hidden]").forEach(e => e.remove()); return body.outerHTML; })()',
      });
      if ((html ?? '').isEmpty) {
        setState(() => _tip = widget.verificationNotReadyLabel);
        return;
      }
    }
    final targetCookieUrl = _currentUrl.isNotEmpty
        ? _currentUrl
        : widget.request.url;
    final cookies =
        targetCookieUrl.isEmpty
            ? ''
            : await sourceSiteChannel.invokeMethod<String>(
                  'getFloatingCookies',
                  {'viewId': viewId, 'url': targetCookieUrl},
                ) ??
                '';
    _closed = true;
    await _disposeNative();
    if (mounted) {
      Navigator.of(context).pop(
        SourceBrowserOutcome(
          saved: true,
          retry: html == null,
          html: html,
          responseUrl: _currentUrl,
          finalUrl: _currentUrl,
          cookies: cookies,
        ),
      );
    }
  }

  Future<void> _disposeNative() async {
    _cfTimer?.cancel();
    _channelDetach?.call();
    _channelDetach = null;
    final viewId = _viewId;
    _viewId = null;
    if (viewId != null) {
      await sourceSiteChannel.invokeMethod<void>('destroyFloating', {
        'viewId': viewId,
      });
    }
  }

  @override
  void dispose() {
    _closed = true;
    unawaited(_disposeNative());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final size = MediaQuery.sizeOf(context);
    _syncBounds();
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: tokens.cardSurface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: (size.width * 0.86).clamp(480.0, 1080.0),
        height: (size.height * 0.86).clamp(420.0, 820.0),
        child: Column(
          children: [
            // Toolbar stays strictly outside the WebView2 HWND bounds.
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
              child: Row(
                children: [
                  IconButton(
                    tooltip: widget.closeLabel,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _pageTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (_currentUrl.isNotEmpty)
                          Text(
                            _currentUrl,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: tokens.inkMuted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: widget.backLabel,
                    icon: const Icon(Icons.chevron_left),
                    onPressed: _viewId == null
                        ? null
                        : () => sourceSiteChannel.invokeMethod<void>('goBack', {
                            'viewId': _viewId,
                          }),
                  ),
                  IconButton(
                    tooltip: widget.forwardLabel,
                    icon: const Icon(Icons.chevron_right),
                    onPressed: _viewId == null
                        ? null
                        : () => sourceSiteChannel.invokeMethod<void>(
                            'goForward',
                            {'viewId': _viewId},
                          ),
                  ),
                  IconButton(
                    tooltip: widget.refreshLabel,
                    icon: const Icon(Icons.refresh),
                    onPressed: _viewId == null
                        ? null
                        : () => sourceSiteChannel.invokeMethod<void>('reload', {
                            'viewId': _viewId,
                          }),
                  ),
                  FilledButton.icon(
                    onPressed: (_failed || _viewId == null) ? null : _finishDone,
                    icon: const Icon(Icons.check, size: 18),
                    label: Text(widget.doneLabel),
                  ),
                ],
              ),
            ),
            if (_loading)
              const LinearProgressIndicator(minHeight: 2)
            else
              Divider(height: 2, thickness: 1, color: tokens.subtleBorder),
            if (_tip != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 8,
                ),
                color: tokens.inkPrimary.withValues(alpha: 0.08),
                child: Text(
                  _tip!,
                  style: TextStyle(fontSize: 12, color: tokens.inkPrimary),
                ),
              ),
            Expanded(
              child: LayoutBuilder(
                builder: (_, _) {
                  _syncBounds();
                  return Container(
                    key: _viewportKey,
                    color: tokens.cardSurface,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

typedef MethodChannelHandler = VoidCallback;

class _FloatingWebViewEvents {
  static final Set<_WindowsSourceBrowserDialogState> _listeners =
      <_WindowsSourceBrowserDialogState>{};
  static bool _installed = false;

  static VoidCallback register(_WindowsSourceBrowserDialogState state) {
    if (!_installed) {
      _installed = true;
      sourceSiteChannel.setMethodCallHandler((call) async {
        final args = call.arguments;
        if (args is! Map) return null;
        final viewId = args['viewId'];
        for (final listener in _listeners.toList()) {
          if (listener._viewId != viewId) continue;
          switch (call.method) {
            case 'onPageStarted':
              listener._onPageStarted('${args['url'] ?? ''}');
            case 'onPageFinished':
              await listener._onPageFinished(
                '${args['url'] ?? ''}',
                args['success'] != false,
              );
            case 'onTitleChanged':
              listener._onTitleChanged('${args['title'] ?? ''}');
          }
        }
        return null;
      });
    }
    _listeners.add(state);
    return () => _listeners.remove(state);
  }
}

/// Opens interactive source browser on Windows or Android depending on platform.
Future<SourceBrowserOutcome> openPlatformSourceBrowser(
  BuildContext context,
  SourceBrowserRequest request, {
  AppLocalizations? l10n,
}) async {
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
    return showWindowsSourceBrowser(
      context,
      request,
      closeLabel: l10n?.close ?? 'Close',
      backLabel: l10n?.siteBack ?? 'Back',
      forwardLabel: l10n?.siteForward ?? 'Forward',
      refreshLabel: l10n?.refresh ?? 'Refresh',
      doneLabel: request.mode == SourceBrowserMode.login
          ? (l10n?.sourceUseAccount ?? 'Done')
          : (l10n?.confirm ?? 'Done'),
      notReadyLabel: l10n?.sourcePageNotReady ?? 'Not ready',
      verificationNotReadyLabel:
          l10n?.sourceVerificationPageNotReady ?? 'Verification not ready',
    );
  }
  final dark = Theme.of(context).brightness == Brightness.dark;
  final map = await sourceSiteChannel.invokeMapMethod<String, Object?>('open', {
    'key': request.sourceKey,
    'url': request.url,
    'site': request.siteUrl,
    'name': request.title,
    'login': request.mode == SourceBrowserMode.login,
    'readPage': request.readPage,
    'mode': request.mode.name,
    'refetchAfterSuccess': request.refetchAfterSuccess,
    'autoFinish': request.autoFinish,
    'returnHtml': request.returnHtml,
    if (request.requestUrl != null) 'requestUrl': request.requestUrl,
    if (request.html != null) 'html': request.html,
    if (request.preloadJs != null) 'preloadJs': request.preloadJs,
    if (request.headers.isNotEmpty) 'headersJson': jsonEncode(request.headers),
    if (request.userAgent != null) 'userAgent': request.userAgent,
    if (request.seedCookies.isNotEmpty) 'seedCookies': request.seedCookies,
    'dark': dark,
    'close': l10n?.close ?? 'Close',
    'back': l10n?.siteBack ?? 'Back',
    'forward': l10n?.siteForward ?? 'Forward',
    'refresh': l10n?.refresh ?? 'Refresh',
    'done': request.mode == SourceBrowserMode.login
        ? (l10n?.sourceUseAccount ?? 'Done')
        : (l10n?.confirm ?? 'Done'),
    'notReady': l10n?.sourcePageNotReady ?? 'Not ready',
    'verificationPageNotReady':
        l10n?.sourceVerificationPageNotReady ?? 'Verification not ready',
  });
  return SourceBrowserOutcome.fromMap(map);
}

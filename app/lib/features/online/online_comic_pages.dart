import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import 'source_engine.dart';

typedef ComicPageLoader = Future<Uint8List> Function(
  int page,
  SearchCancellation cancel,
);

/// A bounded pager for one chapter. The enclosing reader owns the chapter
/// controls and persists [onPageChanged] alongside its stable chapter ID.
class OnlineComicPages extends StatefulWidget {
  const OnlineComicPages({
    super.key,
    required this.chapterKey,
    required this.pageCount,
    required this.loadPage,
    this.initialPage = 0,
    this.onPageChanged,
  }) : assert(pageCount > 0);

  final Object chapterKey;
  final int pageCount, initialPage;
  final ComicPageLoader loadPage;
  final ValueChanged<int>? onPageChanged;

  @override
  State<OnlineComicPages> createState() => _OnlineComicPagesState();
}

class _OnlineComicPagesState extends State<OnlineComicPages> {
  late int _page;
  late Future<Uint8List> _future;
  SearchCancellation? _request;

  @override
  void initState() {
    super.initState();
    _page = widget.initialPage.clamp(0, widget.pageCount - 1);
    _load();
  }

  @override
  void didUpdateWidget(OnlineComicPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.chapterKey != oldWidget.chapterKey ||
        widget.pageCount != oldWidget.pageCount) {
      _page = widget.initialPage.clamp(0, widget.pageCount - 1);
      _load();
    }
  }

  void _load() {
    _request?.cancel();
    final request = SearchCancellation();
    _request = request;
    final page = _page;
    _future = Future.sync(() => widget.loadPage(page, request));
  }

  void _move(int offset) {
    final next = _page + offset;
    if (next < 0 || next >= widget.pageCount) return;
    setState(() {
      _page = next;
      _load();
    });
    widget.onPageChanged?.call(next);
  }

  @override
  void dispose() {
    _request?.cancel();
    super.dispose();
  }

  Widget _failure(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.l10n.mangaDecodeFailed, textAlign: TextAlign.center),
        TextButton(
          onPressed: () => setState(_load),
          child: Text(context.l10n.retry),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final material = MaterialLocalizations.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () => _move(-1),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () => _move(1),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            Expanded(
              child: FutureBuilder<Uint8List>(
                future: _future,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final bytes = snapshot.data;
                  if (bytes == null) return _failure(context);
                  return SizedBox.expand(
                    child: InteractiveViewer(
                      key: ValueKey((widget.chapterKey, _page)),
                      maxScale: 4,
                      child: Image(
                        image: ResizeImage(
                          MemoryImage(bytes),
                          width: 2048,
                          height: 4096,
                          policy: ResizeImagePolicy.fit,
                        ),
                        fit: BoxFit.contain,
                        excludeFromSemantics: true,
                        errorBuilder: (context, error, stack) =>
                            _failure(context),
                      ),
                    ),
                  );
                },
              ),
            ),
            SafeArea(
              top: false,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: material.previousPageTooltip,
                    onPressed: _page > 0 ? () => _move(-1) : null,
                    icon: const Icon(Icons.chevron_left),
                  ),
                  Flexible(
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        '${_page + 1} / ${widget.pageCount}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: material.nextPageTooltip,
                    onPressed: _page < widget.pageCount - 1
                        ? () => _move(1)
                        : null,
                    icon: const Icon(Icons.chevron_right),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart';
import 'reader_text_search.dart';

class ReaderTextSearchSheet extends StatefulWidget {
  const ReaderTextSearchSheet({
    super.key,
    required this.chapters,
    required this.loadChapter,
  });

  final List<String> chapters;
  final Future<String> Function(int index) loadChapter;

  @override
  State<ReaderTextSearchSheet> createState() => _ReaderTextSearchSheetState();
}

class _ReaderTextSearchSheetState extends State<ReaderTextSearchSheet> {
  final _controller = TextEditingController();
  ReaderTextSearchResult? _result;
  int _generation = 0;
  int _checked = 0;
  bool _loading = false;

  @override
  void dispose() {
    _generation++;
    _controller.dispose();
    super.dispose();
  }

  void _reset() {
    setState(() {
      _generation++;
      _loading = false;
      _result = null;
    });
  }

  Future<void> _search() async {
    final query = _controller.text.trim();
    if (query.isEmpty) return;
    FocusScope.of(context).unfocus();
    final generation = ++_generation;
    setState(() {
      _loading = true;
      _checked = 0;
      _result = null;
    });
    bool cancelled() => !mounted || generation != _generation;
    final result = await searchReaderText(
      query: query,
      chapterCount: widget.chapters.length,
      loadChapter: widget.loadChapter,
      isCancelled: cancelled,
      onProgress: (checked) {
        if (!cancelled()) setState(() => _checked = checked);
      },
    );
    if (cancelled() || result == null) return;
    setState(() {
      _result = result;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final theme = Theme.of(context);
    final result = _result;
    final subtitle = switch (result) {
      null => null,
      final result when result.unreadableChapters == widget.chapters.length =>
        l10n.readerSearchBodyUnavailable,
      final result when result.unreadableChapters > 0 =>
        l10n.readerSearchBodyPartial,
      final result when result.truncated => l10n.readerSearchBodyLimit,
      final result when result.hits.isEmpty => l10n.readerSearchBodyEmpty,
      _ => null,
    };
    return LayoutBuilder(
      builder: (context, constraints) => SizedBox(
        height: (MediaQuery.sizeOf(context).height * .68).clamp(
          0.0,
          constraints.maxHeight,
        ),
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    l10n.readerSearchBody,
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: InkTextField(
                          controller: _controller,
                          autofocus: true,
                          prefixIcon: InkIcon.search,
                          hintText: l10n.readerSearchBodyHint,
                          onChanged: (_) => _reset(),
                          onSubmitted: (_) => _search(),
                          suffix: _controller.text.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: l10n.clear,
                                  onPressed: () {
                                    _controller.clear();
                                    _reset();
                                  },
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: _loading ? l10n.cancel : l10n.search,
                        onPressed: _loading
                            ? _reset
                            : _controller.text.trim().isEmpty
                            ? null
                            : _search,
                        icon: InkIconWidget(
                          _loading ? InkIcon.close : InkIcon.search,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_loading)
                    LinearProgressIndicator(
                      value: widget.chapters.isEmpty
                          ? null
                          : _checked / widget.chapters.length,
                      semanticsLabel: l10n.readerSearchBody,
                    ),
                  if (subtitle != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(subtitle, style: theme.textTheme.bodyMedium),
                    ),
                ],
              ),
            ),
            if (result != null && result.hits.isNotEmpty)
              SliverList.builder(
                itemCount: result.hits.length,
                itemBuilder: (context, index) {
                  final hit = result.hits[index];
                  return ListTile(
                    title: Text(
                      widget.chapters[hit.chapter],
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(text: hit.before),
                          TextSpan(
                            text: hit.match,
                            style: TextStyle(
                              color: tokens.accentPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          TextSpan(text: hit.after),
                        ],
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    onTap: () => Navigator.of(context).pop(hit),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}

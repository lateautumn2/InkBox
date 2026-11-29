import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';

enum ReaderCatalogTab { chapters, bookmarks, notes }

class ReaderCatalogPanel extends StatefulWidget {
  const ReaderCatalogPanel({
    super.key,
    required this.title,
    required this.author,
    required this.cover,
    required this.chapters,
    required this.currentChapter,
    required this.onChapter,
    this.annotationList,
    this.chapterCount,
    this.initialTab = ReaderCatalogTab.chapters,
    this.initialReversed = false,
    this.onOrderChanged,
    this.onClose,
    this.chapterEnabled,
    this.chapterTrailing,
  });

  final String title;
  final String author;
  final Widget cover;
  final List<String> chapters;
  final int currentChapter;
  final int? chapterCount;
  final ValueChanged<int> onChapter;
  final Widget Function(bool highlights)? annotationList;
  final ReaderCatalogTab initialTab;
  final bool initialReversed;
  final ValueChanged<bool>? onOrderChanged;
  final VoidCallback? onClose;
  final bool Function(int index)? chapterEnabled;
  final Widget? Function(int index)? chapterTrailing;

  @override
  State<ReaderCatalogPanel> createState() => _ReaderCatalogPanelState();
}

class _ReaderCatalogPanelState extends State<ReaderCatalogPanel> {
  final _scroll = ScrollController();
  final _query = TextEditingController();
  late var _tab = widget.initialTab;
  late var _reversed = widget.initialReversed;
  final _searchFocus = FocusNode();
  static const _extent = 48.0;

  @override
  void initState() {
    super.initState();
    _locate();
  }

  @override
  void didUpdateWidget(ReaderCatalogPanel old) {
    super.didUpdateWidget(old);
    if (widget.initialTab != old.initialTab) {
      _tab = widget.initialTab;
      _locate();
    } else if (old.chapters.length != widget.chapters.length ||
        old.currentChapter != widget.currentChapter) {
      _locate();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _query.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _locate() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _query.text.isNotEmpty) return;
      final index = _reversed
          ? widget.chapters.length - 1 - widget.currentChapter
          : widget.currentChapter;
      final target =
          index * _extent - (_scroll.position.viewportDimension - _extent) / 2;
      _scroll.jumpTo(target.clamp(0.0, _scroll.position.maxScrollExtent));
    });
  }

  void _focusCurrentChapter() {
    _searchFocus.unfocus();
    setState(_query.clear);
    _locate();
  }

  Widget _buildTabs(BuildContext context, bool showIcons) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final labels = [l10n.readerTabToc, l10n.bookmarkTag, l10n.readerPanelNotes];
    const icons = [InkIcon.toc, InkIcon.bookmark, InkIcon.note];
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: tokens.inkMuted.withValues(alpha: .08),
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            for (final tab in ReaderCatalogTab.values)
              Expanded(
                child: Semantics(
                  selected: tab == _tab,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: tab == _tab
                          ? tokens.cardSurface
                          : tokens.inkMuted,
                      backgroundColor: tab == _tab
                          ? tokens.inkPrimary
                          : Colors.transparent,
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      minimumSize: const Size(0, 34),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () {
                      _searchFocus.unfocus();
                      setState(() => _tab = tab);
                      if (tab == ReaderCatalogTab.chapters) _locate();
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        if (showIcons) ...[
                          InkIconWidget(icons[tab.index], size: 14),
                          const SizedBox(width: 5),
                        ],
                        Flexible(
                          child: Text(
                            labels[tab.index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final query = _query.text.trim().toLowerCase();
    final matches = query.isEmpty
        ? null
        : [
            for (var i = 0; i < widget.chapters.length; i++)
              if (widget.chapters[i].toLowerCase().contains(query)) i,
          ];
    final count = matches?.length ?? widget.chapters.length;
    final chapters = _tab == ReaderCatalogTab.chapters;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 260;
        return Column(
          children: [
            if (!compact)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: SizedBox(
                        width: 37,
                        height: 51,
                        child: widget.cover,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: tokens.inkPrimary,
                                ),
                          ),
                          if (widget.author.trim().isNotEmpty)
                            Text(
                              widget.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: MaterialLocalizations.of(context)
                          .closeButtonTooltip,
                      icon: const InkIconWidget(InkIcon.close, size: 20),
                      onPressed:
                          widget.onClose ??
                          () => Navigator.of(context).maybePop(),
                    ),
                  ],
                ),
              ),
            if (widget.annotationList != null &&
                (constraints.maxHeight > 90 || !_searchFocus.hasFocus))
              _buildTabs(context, constraints.maxWidth > 300),
            if (chapters && constraints.maxHeight > 155)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 12, end: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.readerPanelChapterCount(
                          widget.chapterCount ?? widget.chapters.length,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelLarge
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ),
                    Tooltip(
                      message: _reversed
                          ? l10n.descendingOrder
                          : l10n.ascendingOrder,
                      child: TextButton.icon(
                        iconAlignment: IconAlignment.end,
                        icon: const InkIconWidget(
                          InkIcon.chevronDown,
                          size: 14,
                        ),
                        label: Text(
                          _reversed
                              ? l10n.descendingOrder
                              : l10n.ascendingOrder,
                        ),
                        onPressed: () {
                          setState(() => _reversed = !_reversed);
                          widget.onOrderChanged?.call(_reversed);
                          _locate();
                        },
                      ),
                    ),
                  ],
                ),
              ),
            Divider(height: 1, color: tokens.subtleBorder),
            Expanded(
              child: !chapters
                  ? widget.annotationList!(_tab == ReaderCatalogTab.notes)
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        if (count == 0)
                          Center(child: Text(l10n.noMatchingChapters))
                        else
                          ListView.builder(
                            padding: const EdgeInsets.only(bottom: 42),
                            controller: _scroll,
                            itemExtent: _extent,
                            itemCount: count,
                            itemBuilder: (context, position) {
                              final index = _reversed
                                  ? count - 1 - position
                                  : position;
                              final ordinal = matches?[index] ?? index;
                              final selected = ordinal == widget.currentChapter;
                              final enabled =
                                  widget.chapterEnabled?.call(ordinal) ?? true;
                              return Semantics(
                                selected: selected,
                                enabled: enabled,
                                child: InkWell(
                                  onTap: enabled
                                      ? () => widget.onChapter(ordinal)
                                      : null,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    color: selected
                                        ? tokens.accentPrimary.withValues(
                                            alpha: .08,
                                          )
                                        : null,
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            widget.chapters[ordinal],
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: selected
                                                  ? tokens.accentPrimary
                                                  : enabled
                                                  ? tokens.inkPrimary
                                                  : tokens.inkMuted,
                                              fontWeight: selected
                                                  ? FontWeight.w700
                                                  : FontWeight.normal,
                                            ),
                                          ),
                                        ),
                                        ?widget.chapterTrailing?.call(ordinal),
                                        if (selected)
                                          InkIconWidget(
                                            InkIcon.check,
                                            size: 16,
                                            color: tokens.accentPrimary,
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        if (widget.currentChapter >= 0 &&
                            constraints.maxHeight >= 150)
                          PositionedDirectional(
                            end: 5,
                            bottom: 4,
                            child: IconButton.filledTonal(
                              tooltip: l10n.readerPanelLocate,
                              onPressed: _focusCurrentChapter,
                              icon: const Icon(
                                Icons.my_location_outlined,
                                size: 19,
                              ),
                            ),
                          ),
                      ],
                    ),
            ),
            if (chapters &&
                constraints.maxHeight >
                    (widget.annotationList == null || _searchFocus.hasFocus
                        ? 65
                        : 110))
              Padding(
                padding: const EdgeInsets.fromLTRB(6, 4, 6, 6),
                child: TextField(
                  focusNode: _searchFocus,
                  controller: _query,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) {
                    setState(() {});
                    if (_scroll.hasClients) _scroll.jumpTo(0);
                  },
                  decoration: InputDecoration(
                    hintText: l10n.searchChapterHint,
                    prefixIcon: const Icon(Icons.search, size: 19),
                    suffixIcon: query.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.cancel,
                            icon: const Icon(Icons.close, size: 17),
                            onPressed: _focusCurrentChapter,
                          ),
                    isDense: true,
                    filled: true,
                    fillColor: tokens.inkMuted.withValues(alpha: .08),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 13,
                      vertical: 8,
                    ),
                    border: const OutlineInputBorder(
                      borderSide: BorderSide.none,
                      borderRadius: BorderRadius.all(Radius.circular(28)),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

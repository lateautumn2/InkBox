import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_wash.dart';
import '../../core/widgets/md3_surface.dart';
import '../../data/db/app_database.dart';
import '../book_reader/reader_catalog_panel.dart';
import '../bookshelf/book_annotations_page.dart';
import '../bookshelf/work_presentation.dart';
import 'online_cache_page.dart';
import 'online_chapter_status.dart';
import 'online_library.dart';
import 'online_pages.dart';
import 'source_engine.dart';
import 'source_settings.dart';
import 'source_site_actions.dart';

typedef _Detail = ({
  OnlineWork work,
  OnlineEdition edition,
  OnlineSource source,
  SourceBook book,
  List<SourceChapter> catalog,
  Set<String> cached,
  int editionCount,
  Object? error,
});

Future<bool> switchOnlineWorkSourceInteractive(
  BuildContext context,
  OnlineLibrary library,
  OnlineWork work, {
  void Function(SearchCancellation cancel)? onCancelCreated,
}) async {
  final l10n = context.l10n;
  try {
    final currentId = work.currentEdition;
    if (currentId == null) return false;
    final currentEdition = await library.editionById(currentId);
    final currentBook = library.editionBook(currentEdition);
    final cancel = SearchCancellation();
    onCancelCreated?.call(cancel);
    final sources = await library.sources();
    final editions = await library.editionsFor(work.id);
    if (!context.mounted) return false;
    final candidates = <SourceBook>[];
    final author = normalizeTitle(work.author);
    if (author.isNotEmpty &&
        !const {'佚名', '未知作者', 'unknown'}.contains(author)) {
      final searchSources = sources.where(
        (source) => editions.every((edition) => edition.sourceId != source.id),
      );
      final discovery = library.search(searchSources, work.title, 1, cancel, (
        result,
      ) {
        candidates.addAll(
          result.books.where(
            (book) =>
                book.mediaKind == currentBook.mediaKind &&
                normalizeTitle(book.title) == normalizeTitle(work.title) &&
                normalizeTitle(book.author) == author,
          ),
        );
      });
      try {
        await discovery.timeout(const Duration(seconds: 15));
      } on TimeoutException {
        cancel.cancel();
      }
      if (!context.mounted) return false;
    }
    if (candidates.isNotEmpty) {
      await library.open([currentBook, ...candidates]);
    }
    final alternatives = await library.editionsFor(work.id);
    if (!context.mounted) return false;
    final byId = {for (final source in sources) source.id: source};
    final choice = await showModalBottomSheet<OnlineEdition>(
      context: context,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (ctx) => _EditionSheet(
        editions: alternatives,
        sources: byId,
        activeEdition: currentEdition.id,
        library: library,
      ),
    );
    if (choice == null || !context.mounted) return false;
    final operation = SearchCancellation();
    onCancelCreated?.call(operation);
    final source = await library.sourceById(choice.sourceId);
    final catalog = await library.catalog(choice, source, operation);
    final readable = catalog.where((chapter) => !chapter.volume).toList();
    var index = await library.alignedIndex(work, choice, readable);
    if (index != null && readable[index].locked) index = null;
    if (index == null) {
      if (!context.mounted) return false;
      index = await showModalBottomSheet<int>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text(l10n.onlineSelectChapter)),
            Flexible(
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: readable.length,
                itemBuilder: (_, i) => ListTile(
                  title: Text(readable[i].title),
                  enabled: !readable[i].locked,
                  onTap: () => Navigator.of(ctx).pop(i),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (index == null || !context.mounted) return false;
    await library.switchSource(work, choice, source, readable, index, operation);
    return true;
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
    return false;
  }
}

class OnlineDetailPage extends ConsumerStatefulWidget {
  const OnlineDetailPage({
    super.key,
    required this.workId,
    this.openSourcePicker = false,
  });
  final bool openSourcePicker;
  final int workId;

  @override
  ConsumerState<OnlineDetailPage> createState() => _OnlineDetailPageState();
}

class _OnlineDetailPageState extends ConsumerState<OnlineDetailPage> {
  late Future<_Detail> _details;
  SearchCancellation? _cancel;
  bool _switching = false;
  bool _reverse = false;

  OnlineLibrary get _library => ref.read(onlineLibraryProvider);

  @override
  void initState() {
    super.initState();
    _details = _load();
    if (widget.openSourcePicker) {
      _details.then<void>(
        (data) {
          if (mounted) _switch(data);
        },
        onError: (_, _) {
          /* The detail view displays the load error. */
        },
      );
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<_Detail> _load({bool refreshCatalog = false}) async {
    _cancel?.cancel();
    final cancel = _cancel = SearchCancellation();
    final library = _library;
    final work = await library.workById(widget.workId);
    var edition = await library.editionById(work.currentEdition!);
    final source = await library.sourceById(edition.sourceId);
    List<SourceChapter> catalog = const [];
    Object? error;
    try {
      catalog = await library.catalog(
        edition, source, cancel, refresh: refreshCatalog,
      );
      edition = await library.editionById(edition.id);
    } catch (failure) {
      if (cancel.cancelled) rethrow;
      error = failure;
      if (refreshCatalog) {
        catalog = await library.cachedCatalog(edition, source) ?? const [];
      }
      if (mounted &&
          !widget.openSourcePicker &&
          failure is SourceVerificationRequired) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || cancel.cancelled) return;
          showSourceVerificationDialog(
            context,
            source: source,
            verification: failure,
            retry: () => _reload(refreshCatalog: refreshCatalog),
          );
        });
      }
    }
    final cached = await library.cachedChapters(edition, source);
    final editions = await library.editionsFor(work.id);
    return (
      work: work,
      edition: edition,
      source: source,
      catalog: catalog,
      cached: cached,
      editionCount: editions.length,
      book: library.editionBook(edition),
      error: error,
    );
  }

  void _reload({bool refreshCatalog = false}) {
    final pending = _load(refreshCatalog: refreshCatalog);
    setState(() {
      _details = pending;
    });
  }

  Future<void> _read([int? chapterIndex, int? charOffset]) async {
    final query = chapterIndex == null
        ? ''
        : '?chapter=$chapterIndex&offset=${charOffset ?? 0}';
    await context.push(
      '/reader/online/${widget.workId}$query',
      extra: 'online-detail',
    );
    if (mounted) _reload();
  }

  Future<void> _toggle(bool current) async {
    await _library.setOnShelf(widget.workId, !current);
    if (mounted) _reload();
  }

  Future<void> _switch(_Detail data) async {
    setState(() => _switching = true);
    try {
      final switched = await switchOnlineWorkSourceInteractive(
        context,
        _library,
        data.work,
        onCancelCreated: (cancel) => _cancel = cancel,
      );
      if (switched && mounted) _reload();
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  Widget _cover(_Detail data) => OnlineCover(
    title: data.book.title,
    source: data.source,
    url: data.book.cover,
    workId: data.work.id,
  );

  Future<void> _catalog(_Detail data, List<SourceChapter> readable) async {
    final current =
        readable
            .where((chapter) => chapter.id == data.work.chapterId)
            .firstOrNull ??
        readable.where((chapter) => !chapter.locked).firstOrNull;
    final selected =
        await showWorkCatalog<({int chapterIndex, int charOffset})>(
          context,
          (sheet) => ReaderCatalogPanel(
            title: data.book.title,
            author: data.book.author,
            cover: _cover(data),
            chapters: [for (final chapter in data.catalog) chapter.title],
            chapterCount: readable.length,
            currentChapter: current == null
                ? -1
                : data.catalog.indexOf(current),
            initialReversed: _reverse,
            onOrderChanged: (reversed) => _reverse = reversed,
            chapterEnabled: (i) =>
                !data.catalog[i].locked && !data.catalog[i].volume,
            chapterTrailing: (i) => OnlineChapterStatus(
              chapter: data.catalog[i],
              cached: data.cached.contains(data.catalog[i].id),
            ),
            onChapter: (i) => Navigator.of(sheet).pop((
              chapterIndex: readable.indexOf(data.catalog[i]),
              charOffset: 0,
            )),
            annotationList: (highlights) => BookAnnotationList(
              contentHash: readerNamespace(
                data.work.id,
                data.edition.id,
                data.source.revision,
              ),
              highlights: highlights,
              onSelected: (mark) => Navigator.of(sheet).pop(mark),
            ),
          ),
        );
    if (selected != null && selected.chapterIndex >= 0 && mounted) {
      await _read(selected.chapterIndex, selected.charOffset);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    return FutureBuilder<_Detail>(
      future: _details,
      builder: (context, state) {
        final data = state.data;
        final native = data == null ? null : Uri.tryParse(data.book.nativeId);
        final address = native == null || native.hasScheme
            ? native
            : Uri.tryParse(data!.source.sourceUrl)?.resolveUri(native);
        final canCopy =
            address != null &&
            (address.scheme == 'http' || address.scheme == 'https');
        final readable =
            data?.catalog.where((chapter) => !chapter.volume).toList() ??
            const <SourceChapter>[];
        return Scaffold(
          backgroundColor: tokens.canvasBg,
          appBar: AppBar(
            title: Text(l10n.bookDetailsTitle),
            backgroundColor: tokens.canvasBg,
            actions: [
              if (canCopy)
                IconButton(
                  icon: const Icon(Icons.ios_share, size: 20),
                  tooltip: l10n.copy,
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: address.toString()),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(
                        context,
                      ).showSnackBar(SnackBar(content: Text(l10n.copiedToast)));
                    }
                  },
                ),
              if (data != null)
                PopupMenuButton<String>(
                  tooltip: l10n.moreActionsTooltip,
                  position: PopupMenuPosition.under,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  color: tokens.cardSurface,
                  icon: const InkIconWidget(InkIcon.more, size: 20),
                  onSelected: (value) async {
                    switch (value) {
                      case 'refresh':
                        if (mounted) _reload(refreshCatalog: true);
                      case 'login':
                        final changed = await openSourceLoginAction(
                          context,
                          data.source,
                          library: _library,
                        );
                        if (changed && mounted) _reload(refreshCatalog: true);
                      case 'switch':
                        if (!_switching) await _switch(data);
                    }
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'refresh',
                      child: Row(
                        children: [
                          const InkIconWidget(InkIcon.refresh, size: 17),
                          const SizedBox(width: 10),
                          Text(l10n.readerRefreshCatalog),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'login',
                      child: Row(
                        children: [
                          const InkIconWidget(InkIcon.user, size: 17),
                          const SizedBox(width: 10),
                          Text(l10n.sourceWebsiteLogin),
                        ],
                      ),
                    ),
                    PopupMenuItem(
                      value: 'switch',
                      child: Row(
                        children: [
                          const InkIconWidget(InkIcon.online, size: 17),
                          const SizedBox(width: 10),
                          Text(l10n.onlineSwitch),
                        ],
                      ),
                    ),
                  ],
                ),
            ],
          ),
          body: data == null
              ? Center(
                  child: state.hasError
                      ? Text(l10n.sourceInvalid)
                      : const CircularProgressIndicator(),
                )
              : ResponsiveConstrainedBody(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
                    children: [
                      if (_switching ||
                          state.connectionState != ConnectionState.done)
                        const LinearProgressIndicator(),
                      DetailReadingActions(
                        identity: WorkIdentity(
                          cover: _cover(data),
                          title: data.book.title,
                          author: data.book.author,
                          metadata: [
                            if (data.book.kind.isNotEmpty) data.book.kind,
                            data.source.name,
                          ],
                        ),
                        actions: [
                          OutlinedButton(
                            onPressed: _switching
                                ? null
                                : () => _toggle(data.work.onShelf),
                            child: Text(
                              data.work.onShelf
                                  ? l10n.onlineRemove
                                  : l10n.onlineAdd,
                            ),
                          ),
                          OutlinedButton(
                            onPressed: _switching
                                ? null
                                : () async {
                                    await showOnlineBookCache(
                                      context,
                                      editionId: data.edition.id,
                                    );
                                    if (mounted) _reload();
                                  },
                            child: Text(
                              data.cached.isEmpty
                                  ? l10n.shelfDetailCache
                                  : l10n.onlineCacheCount(data.cached.length),
                            ),
                          ),
                        ],
                        readLabel: l10n.onlineRead,
                        onRead:
                            _switching ||
                                !readable.any((chapter) => !chapter.locked)
                            ? null
                            : () => _read(),
                        catalogLabel: l10n.tocChaptersCount(readable.length),
                        onCatalog: _switching || readable.isEmpty
                            ? null
                            : () => _catalog(data, readable),
                      ),
                      const SizedBox(height: 18),
                      InkCard(
                        padding: const EdgeInsets.symmetric(
                          vertical: 2,
                          horizontal: 4,
                        ),
                        child: ListTile(
                          leading: SourceBadge(
                            SourceEngineKind.of(data.source),
                          ),
                          title: Text(data.source.name),
                          subtitle: Text(
                            [
                              '${data.editionCount} ${l10n.settingsSources}',
                              if (data.source.latency case final latency?)
                                '$latency ms',
                            ].join(' · '),
                          ),
                          trailing: Text(l10n.onlineSwitch),
                          onTap: _switching ? null : () => _switch(data),
                        ),
                      ),
                      if (data.error != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: InkCard(
                            padding: const EdgeInsets.all(14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  data.error is SourceVerificationRequired
                                      ? l10n.sourceVerification
                                      : data.error.toString(),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                                const SizedBox(height: 10),
                                SourceFailureActions(
                                  source: data.source,
                                  error: data.error!,
                                  retry: () => _reload(refreshCatalog: true),
                                ),
                              ],
                            ),
                          ),
                        ),
                      if (data.book.latest.isNotEmpty) ...[
                        const Divider(height: 24),
                        Text(
                          l10n.shelfDetailLatest,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(data.book.latest),
                      ],
                      if (data.book.intro.isNotEmpty) ...[
                        const Divider(height: 24),
                        Text(
                          l10n.shelfDetailIntro,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          data.book.intro,
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(height: 1.6),
                        ),
                      ],
                    ],
                  ),
                ),
        );
      },
    );
  }
}

class _EditionSheet extends StatefulWidget {
  const _EditionSheet({
    required this.editions,
    required this.sources,
    required this.activeEdition,
    required this.library,
  });

  final List<OnlineEdition> editions;
  final Map<int, OnlineSource> sources;
  final int activeEdition;
  final OnlineLibrary library;

  @override
  State<_EditionSheet> createState() => _EditionSheetState();
}

class _EditionSheetState extends State<_EditionSheet> {
  SearchCancellation? _retesting;
  late final sources = Map.of(widget.sources);

  @override
  void dispose() {
    _retesting?.cancel();
    super.dispose();
  }

  Future<void> _retest() async {
    final cancel = SearchCancellation();
    setState(() => _retesting = cancel);
    final queue = widget.editions
        .map((edition) => edition.sourceId)
        .toSet()
        .iterator;
    Future<void> check() async {
      while (!cancel.cancelled && queue.moveNext()) {
        final id = queue.current;
        final source = sources[id];
        if (source == null || !source.enabled) continue;
        await widget.library.check(source, cancel);
        final refreshed = await widget.library.sourceById(id);
        if (mounted && !cancel.cancelled) {
          setState(() => sources[id] = refreshed);
        }
      }
    }

    try {
      await Future.wait(List.generate(3, (_) => check()));
    } finally {
      if (mounted) setState(() => _retesting = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    return InkBottomSheetSurface(
      showDragHandle: false,
      padding: EdgeInsets.zero,
      child: ListView(
        shrinkWrap: true,
        children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 9),
                decoration: BoxDecoration(
                  color: tokens.inkMuted.withValues(alpha: .42),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 12, 3),
              child: Row(
                children: [
                  Text(
                    l10n.onlineSwitch,
                    style: const TextStyle(
                      fontFamily: inkTitleFont,
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: InkTag(
                        '${widget.editions.length} ${l10n.settingsSources}',
                      ),
                    ),
                  ),
                  if (_retesting != null)
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    TextButton.icon(
                      onPressed: sources.values.any((source) => source.enabled)
                          ? _retest
                          : null,
                      icon: const InkIconWidget(InkIcon.refresh, size: 14),
                      label: Text(l10n.onlineRetest),
                    ),
                ],
              ),
            ),
            for (final edition in widget.editions)
              if (sources[edition.sourceId] case final source?) ...[
                const Divider(height: 1),
                ListTile(
                  leading: SourceBadge(
                    SourceEngineKind.of(source),
                    muted: !source.enabled,
                  ),
                  title: Text(
                    source.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      widget.library.editionBook(edition).latest,
                      if (source.latency case final latency?) '$latency ms',
                      if (source.health != null && source.health != 'ok')
                        sourceStatus(context, source.health),
                    ].where((value) => value.isNotEmpty).join(' · '),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  trailing: Semantics(
                    selected: edition.id == widget.activeEdition,
                    child: Container(
                      alignment: Alignment.center,
                      width: 21,
                      height: 21,
                      decoration: BoxDecoration(
                        color: edition.id == widget.activeEdition
                            ? tokens.accentWarm
                            : null,
                        border: Border.all(color: tokens.subtleBorder),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: edition.id == widget.activeEdition
                          ? const InkIconWidget(
                              InkIcon.check,
                              size: 13,
                              color: Colors.white,
                            )
                          : null,
                    ),
                  ),
                  onTap: edition.id == widget.activeEdition
                      ? null
                      : () => Navigator.of(context).pop(edition),
                ),
              ],
          ],
        ),
    );
  }
}

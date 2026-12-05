import 'dart:async';

import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../l10n/app_localizations.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/navigation/book_opening_page.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart'
    show InkOptionItem, showInkBottomSheet, showInkOptionSheet;
import '../../core/widgets/ink_status_panel.dart';
import '../../core/widgets/ink_wash.dart';
import '../../core/widgets/md3_surface.dart';
import '../../core/widgets/menu_segments.dart';
import '../../data/db/app_database.dart';
import 'discovery_source_picker.dart';
import '../bookshelf/work_presentation.dart';
import 'online_cached_cover.dart';
import 'online_cache_page.dart';
import 'online_library.dart';
import 'online_playback_reader.dart';
import 'source_engine.dart';
import 'source_settings.dart';
import 'source_site_actions.dart';
import 'source_transport.dart';

String _onlineReaderRoute(SourceMediaKind kind, int workId) => switch (kind) {
  SourceMediaKind.comic => '/reader/comic/$workId',
  SourceMediaKind.audio || SourceMediaKind.video => '/reader/media/$workId',
  _ => '/reader/online/$workId',
};

String _playbackLabel(AppLocalizations l10n, SourceMediaKind kind) =>
    kind == SourceMediaKind.audio ? l10n.onlinePlaybackAudio : l10n.onlinePlaybackVideo;

class OnlineShelfPage extends ConsumerStatefulWidget {
  const OnlineShelfPage({super.key});

  @override
  ConsumerState<OnlineShelfPage> createState() => _OnlineShelfPageState();
}

class _OnlineShelfPageState extends ConsumerState<OnlineShelfPage> {
  final _updates = <int, OnlineCatalogUpdate>{};
  SearchCancellation? _checking;
  DateTime? _checkedAt;
  int _failed = 0;

  @override
  void dispose() {
    _checking?.cancel();
    super.dispose();
  }

  Future<void> _checkUpdates(List<OnlineShelfEntry> entries) async {
    final library = ref.read(onlineLibraryProvider);
    final cancel = SearchCancellation();
    final items = entries
        .where(
          (entry) =>
              entry.source.enabled &&
              library.editionBook(entry.edition).mediaKind == SourceMediaKind.text,
        )
        .iterator;
    var failed = 0;
    setState(() => _checking = cancel);
    Future<void> check() async {
      while (!cancel.cancelled && items.moveNext()) {
        final entry = items.current;
        try {
          final result = await library.checkForUpdates(entry, cancel);
          if (!mounted || cancel.cancelled) return;
          final previous = _updates[entry.edition.id];
          setState(() {
            _updates[entry.edition.id] = (
              revision: result.revision,
              chapters: result.chapters,
              added: {
                if (previous != null && previous.revision == result.revision)
                  ...previous.added,
                ...result.added,
              },
            );
          });
        } on SourceException catch (error) {
          if (error.kind != SourceErrorKind.cancelled) failed++;
        } catch (_) {
          failed++;
        }
      }
    }

    await Future.wait(List.generate(3, (_) => check()));
    if (!mounted || cancel.cancelled) return;
    setState(() {
      _checking = null;
      _checkedAt = DateTime.now();
      _failed = failed;
    });
  }

  int _unreadUpdates(OnlineShelfEntry entry) {
    final update = _updates[entry.edition.id];
    if (update == null || update.revision != entry.source.revision) return 0;
    final readId = entry.work.chapterId;
    final current = update.chapters.indexWhere(
      (chapter) => chapter.id == readId,
    );
    final firstUnread = current < 0
        ? 0
        : current + (entry.work.progress >= .999 ? 1 : 0);
    return update.chapters
        .skip(firstUnread)
        .where((chapter) => update.added.contains(chapter.id))
        .length;
  }

  void _openActions(OnlineShelfEntry entry, SourceBook book) {
    final l10n = context.l10n;
    final detail = '/online/book/${entry.work.id}';
    final comic = book.mediaKind == SourceMediaKind.comic;
    final playback = isPlaybackKind(book.mediaKind);
    final reader = _onlineReaderRoute(book.mediaKind, entry.work.id);
    showWorkActions(
      context,
      identity: WorkIdentity(
        compact: true,
        title: entry.work.title,
        author: entry.work.author,
        cover: OnlineCover(
          title: entry.work.title,
          source: entry.source,
          url: book.cover,
          workId: entry.work.id,
        ),
        metadata: [
          entry.source.name,
          if (comic)
            l10n.formatComicArchive
          else if (playback)
            _playbackLabel(l10n, book.mediaKind)
          else
            l10n.readProgressShort(
              (entry.work.progress * 100).round().toString(),
            ),
        ],
      ),
      actions: [
        ShelfAction(
          playback ? l10n.onlinePlaybackTitle : l10n.continueReading,
          playback ? Icons.play_circle_outline : Icons.menu_book_outlined,
          () => context.push(reader),
        ),
        if (!comic && !playback)
          ShelfAction(
            l10n.details,
            Icons.info_outline,
            () => context.push(detail),
          ),
        if (!comic && !playback)
          ShelfAction(
            l10n.onlineSwitch,
            Icons.swap_horiz,
            () => context.push('$detail?switch=1'),
          ),
        if (!comic && !playback)
          ShelfAction(
            l10n.shelfDetailCache,
            Icons.download_outlined,
            () => showOnlineBookCache(context, editionId: entry.edition.id),
          ),
      ],
      remove: ShelfAction(
        l10n.onlineRemove,
        Icons.delete_outline,
        () => ref.read(onlineLibraryProvider).setOnShelf(entry.work.id, false),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final shelf = ref.watch(onlineShelfProvider);
    final sources = ref.watch(onlineSourcesProvider).valueOrNull;
    final entries = shelf.valueOrNull ?? const <OnlineShelfEntry>[];
    final library = ref.watch(onlineLibraryProvider);
    final canCheckNovels = entries.any(
      (entry) =>
          entry.source.enabled &&
          library.editionBook(entry.edition).mediaKind == SourceMediaKind.text,
    );
    return _OnlineMenu(
      title: l10n.onlineShelfTitle,
      action: InkCircleButton(
        bare: true,
        icon: const InkIconWidget(InkIcon.search),
        tooltip: l10n.searchBooks,
        onPressed: () => context.push('/online/search'),
      ),
      children: [
        if (sources != null && sources.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Row(
              children: [
                for (final kind in SourceEngineKind.values) ...[
                  SourceBadge(kind),
                  const SizedBox(width: 4),
                  Text(
                    '${sources.where((source) => source.enabled && SourceEngineKind.of(source) == kind).length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(width: 10),
                ],
              ],
            ),
          ),
        Expanded(
          child: shelf.when(
            loading: () => InkStatusPanel(title: l10n.loading, loading: true),
            error: (_, _) => InkStatusPanel(
              title: l10n.sourceInvalid,
              error: true,
              actionLabel: l10n.retry,
              onAction: () => ref.invalidate(onlineShelfProvider),
            ),
            data: (entries) => entries.isEmpty
                ? InkStatusPanel(
                    title: l10n.onlineEmpty,
                    icon: InkIcon.bookshelf,
                    actionLabel: l10n.searchBooks,
                    onAction: () => context.push('/online/search'),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 136,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 12,
                          childAspectRatio: .62,
                        ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      final book = ref
                          .read(onlineLibraryProvider)
                          .editionBook(item.edition);
                      return InkWell(
                        onTap: () => context.push(
                          _onlineReaderRoute(book.mediaKind, item.work.id),
                        ),
                        onLongPress: () => _openActions(item, book),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Semantics(
                                label: item.source.name,
                                child: BookOpenSource(
                                  child: OnlineCover(
                                    title: item.work.title,
                                    source: item.source,
                                    url: book.cover,
                                    workId: item.work.id,
                                    updates: _unreadUpdates(item),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              item.work.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontFamily: tokens.inkMenu
                                    ? inkTitleFont
                                    : null,
                                fontSize: tokens.inkMenu ? 15 : null,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.work.author.isEmpty
                                        ? item.source.name
                                        : item.work.author,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${(item.work.progress * 100).round()}%',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
        if (entries.isNotEmpty)
          Material(
            color: tokens.cardSurface,
            surfaceTintColor: Colors.transparent,
            shape: Border(top: BorderSide(color: tokens.subtleBorder)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  const InkIconWidget(InkIcon.refresh, size: 16),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _checkedAt == null
                          ? l10n.sourceUnchecked
                          : [
                              if (entries.any(
                                (entry) => _unreadUpdates(entry) > 0,
                              ))
                                '${entries.where((entry) => _unreadUpdates(entry) > 0).length} ${l10n.onlineNewChapters}'
                              else if (_failed == 0)
                                l10n.onlineNoNewChapters,
                              if (_failed > 0) '${l10n.sourceFailed} $_failed',
                              '${l10n.onlineLastChecked} ${TimeOfDay.fromDateTime(_checkedAt!).format(context)}',
                            ].join(' · '),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                  if (_checking != null)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      child: SizedBox.square(
                        dimension: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    )
                  else
                    InkFilterChip(
                      label: l10n.onlineCheckUpdates,
                      onTap: canCheckNovels
                          ? () => _checkUpdates(entries)
                          : null,
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

final _otherEditionCover = StreamProvider.autoDispose.family<SourceBook?, int>((
  ref,
  workId,
) {
  final library = ref.watch(onlineLibraryProvider);
  final editions = library.db.onlineEditions;
  return (library.db.select(
    editions,
  )..where((row) => row.workId.equals(workId))).watch().map(
    (rows) => rows
        .map(library.editionBook)
        .where((book) => book.cover.trim().isNotEmpty)
        .firstOrNull,
  );
});

class OnlineCover extends ConsumerWidget {
  const OnlineCover({
    super.key,
    required this.title,
    required this.source,
    required this.url,
    this.workId,
    this.updates = 0,
  });
  final String title;
  final OnlineSource source;
  final String url;
  final int? workId;
  final int updates;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fallback = InkThreadCover(title: title);
    final id = workId;
    final alternate = url.trim().isEmpty && id != null
        ? ref.watch(_otherEditionCover(id)).asData?.value
        : null;
    final image = alternate == null
        ? OnlineCachedCover(source: source, url: url, placeholder: fallback)
        : OnlineCachedCover.byId(
            sourceId: alternate.sourceId,
            url: alternate.cover,
            placeholder: fallback,
          );
    return Stack(
      fit: StackFit.expand,
      children: [
        ClipRRect(borderRadius: BorderRadius.circular(4), child: image),
        PositionedDirectional(
          start: 4,
          bottom: 4,
          child: SourceBadge(SourceEngineKind.of(source), size: 16),
        ),
        if (updates > 0)
          PositionedDirectional(
            top: 4,
            end: 4,
            child: InkTag('$updates', solid: true),
          ),
      ],
    );
  }
}

EdgeInsets _menuPadding(BuildContext context) =>
    EdgeInsets.fromLTRB(14, 6, 14, MediaQuery.paddingOf(context).bottom + 22);

class _OnlineMenu extends StatelessWidget {
  const _OnlineMenu({
    required this.title,
    required this.action,
    required this.children,
    this.tools = const [],
  });
  final String title;
  final Widget action;
  final List<Widget> tools;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ResponsiveConstrainedBody(
      child: Column(
        children: [
          InkHeaderBar(
            title: title,
            compact: true,
            actions: [...tools, action],
          ),
          ...children,
        ],
      ),
    ),
  );
}

class OnlineSearchPage extends ConsumerStatefulWidget {
  const OnlineSearchPage({super.key});

  @override
  ConsumerState<OnlineSearchPage> createState() => _OnlineSearchPageState();
}

class _OnlineSearchPageState extends ConsumerState<OnlineSearchPage> {
  final _input = TextEditingController();
  final _results = <int, List<SourceBook>>{};
  final _statuses = <int, SourceSearchResult>{};
  final _nextPage = <int, int>{};
  var _query = '';
  bool? _hasImportedSources;
  SearchCancellation? _cancel;
  Completer<void>? _searchBatchDone;
  int _queryGeneration = 0;
  // null follows every enabled searchable source, including future imports.
  Set<int>? _sourceIds;
  int _total = 0, _done = 0;

  @override
  void dispose() {
    _cancel?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _chooseScope(List<OnlineSource> sources) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final allIds = sources.map((source) => source.id).toSet();
    final picked = await showModalBottomSheet<Set<int>>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: kMaxModalWidth),
      backgroundColor: Colors.transparent,
      builder: (_) => _SearchScopeSheet(
        sources: sources,
        initial: _sourceIds?.intersection(allIds) ?? allIds,
      ),
    );
    if (!mounted || picked == null) return;
    final selected = setEquals(picked, allIds) ? null : picked;
    if (setEquals(selected, _sourceIds)) return;
    setState(() => _sourceIds = selected);
    if (_query.isNotEmpty) await _search(submittedQuery: _query);
  }

  Future<void> _search({
    bool reset = true,
    OnlineSource? retry,
    String? submittedQuery,
  }) async {
    final query = reset ? submittedQuery ?? _input.text.trim() : _query;
    if (query.isEmpty) return;
    if (reset) {
      _queryGeneration++;
      _cancel?.cancel();
      _query = query;
      _hasImportedSources = null;
      _statuses.clear();
      _results.clear();
      _nextPage.clear();
      _done = 0;
      _total = 0;
    } else if (_cancel != null) {
      final pending = _searchBatchDone;
      if (retry == null || pending == null) return;
      final generation = _queryGeneration;
      await pending.future;
      if (!mounted || generation != _queryGeneration || _cancel != null) {
        return;
      }
      await _search(reset: false, retry: retry);
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final library = ref.read(onlineLibraryProvider);
    final cancel = SearchCancellation();
    final done = Completer<void>();
    final generation = _queryGeneration;
    _searchBatchDone = done;
    setState(() => _cancel = cancel);
    try {
      final all = await library.sources();
      if (!mounted || !identical(_cancel, cancel)) return;
      final sources = all
          .where(
            (s) =>
                s.enabled &&
                s.searchable &&
                (_sourceIds?.contains(s.id) ?? true) &&
                (retry != null
                    ? s.id == retry.id
                    : reset ||
                          (_nextPage.containsKey(s.id) &&
                              _statuses[s.id]?.error == null)),
          )
          .toList();
      setState(() {
        _hasImportedSources = all.isNotEmpty;
        _total = sources.length;
        _done = 0;
      });
      final pages = <int, List<OnlineSource>>{};
      for (final source in sources) {
        pages
            .putIfAbsent(reset ? 1 : _nextPage[source.id] ?? 1, () => [])
            .add(source);
      }
      for (final entry in pages.entries) {
        await library.search(entry.value, query, entry.key, cancel, (result) {
          if (!mounted || !identical(_cancel, cancel)) return;
          setState(() {
            _done++;
            _statuses[result.source.id] = result;
            if (result.error?.kind == SourceErrorKind.cancelled) {
              _nextPage.remove(result.source.id);
              return;
            }
            if (result.error != null) {
              _nextPage[result.source.id] = entry.key;
              return;
            }
            final known = _results.putIfAbsent(result.source.id, () => []);
            final ids = known.map((book) => book.nativeId).toSet();
            final fresh = result.books
                .where((book) => ids.add(book.nativeId))
                .toList();
            known.addAll(fresh);
            if (fresh.isEmpty) {
              _nextPage.remove(result.source.id);
            } else {
              _nextPage[result.source.id] = entry.key + 1;
            }
          });
          if (result.error case final SourceVerificationRequired verification) {
            final target = result.source;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted ||
                  generation != _queryGeneration ||
                  !identical(_statuses[target.id], result) ||
                  ModalRoute.of(context)?.isCurrent == false) {
                return;
              }
              showSourceVerificationDialog(
                context,
                source: target,
                verification: verification,
                retry: () {
                  if (generation == _queryGeneration) {
                    _search(reset: false, retry: target);
                  }
                },
              );
            });
          }
        });
      }
    } finally {
      if (identical(_searchBatchDone, done)) _searchBatchDone = null;
      if (mounted && identical(_cancel, cancel)) setState(() => _cancel = null);
      done.complete();
    }
  }

  void _stop() {
    _queryGeneration++;
    _cancel?.cancel();
    setState(() => _cancel = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sources = ref.watch(onlineSourcesProvider).valueOrNull;
    final available = sources
        ?.where((source) => source.enabled && source.searchable)
        .toList();
    final scoped = available
        ?.where((source) => _sourceIds?.contains(source.id) ?? true)
        .toList();
    final allowed = scoped?.map((source) => source.id).toSet();
    final statuses = _statuses.values.where(
      (result) => allowed?.contains(result.source.id) ?? true,
    );
    final failed = statuses.where(
      (result) =>
          result.error != null &&
          result.error!.kind != SourceErrorKind.cancelled,
    );
    final shown = groupSearchBooks(
      _results.entries
          .where((entry) => allowed?.contains(entry.key) ?? true)
          .expand((entry) => entry.value),
    );
    final scopeLabel = _sourceIds == null
        ? l10n.searchScopeAll
        : scoped?.length == 1
        ? scoped!.single.name
        : l10n.searchScopeSelected(scoped?.length ?? _sourceIds!.length);
    final noTargets = scoped?.isEmpty ?? (_total == 0);
    final hasSources = sources?.isNotEmpty ?? (_hasImportedSources == true);
    var emptyMessage = l10n.onlineNoResults;
    Widget? emptyAction;
    if (noTargets) {
      if (available?.isNotEmpty == true) {
        emptyMessage = l10n.searchScopeUnavailable;
        emptyAction = TextButton(
          onPressed: () => _chooseScope(available!),
          child: Text(l10n.sourceSelect),
        );
      } else {
        emptyMessage = hasSources ? l10n.sourceNoSearch : l10n.sourceEmpty;
        emptyAction = TextButton(
          onPressed: hasSources
              ? () => context.push('/settings/sources')
              : () => showSourceImport(context),
          child: Text(hasSources ? l10n.settingsSources : l10n.sourceImport),
        );
      }
    }
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsetsDirectional.only(end: 14),
          child: InkCard(
            radius: 24,
            backgroundColor: InkBoxTokens.of(
              context,
            ).surfaceVariant.withValues(alpha: 0.72),
            padding: const EdgeInsets.fromLTRB(12, 2, 5, 2),
            child: Row(
              children: [
                const InkIconWidget(InkIcon.search, size: 15),
                const SizedBox(width: 7),
                Expanded(
                  child: TextField(
                    controller: _input,
                    autofocus: _query.isEmpty,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: l10n.onlineSearchHint,
                      isDense: true,
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                ),
                FilledButton(
                  onPressed: _search,
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    minimumSize: const Size(0, 30),
                  ),
                  child: Text(l10n.search),
                ),
              ],
            ),
          ),
        ),
      ),
      body: ResponsiveConstrainedBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 22),
          children: [
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InkFilterChip(
                label: scopeLabel,
                leading: const InkIconWidget(InkIcon.filter, size: 15),
                onTap: available == null || available.isEmpty
                    ? null
                    : () => _chooseScope(available),
              ),
            ),
            if (_query.isNotEmpty) ...[
              if ((_total > 0 && !noTargets) || _cancel != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: InkCard(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            if (_cancel != null) ...[
                              Text(
                                l10n.onlineSearchActive,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                '$_done / $_total · ${shown.length}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            if (_cancel != null)
                              TextButton(
                                onPressed: _stop,
                                child: Text(l10n.onlineStop),
                              ),
                          ],
                        ),
                        if (_cancel != null)
                          LinearProgressIndicator(
                            value: _total == 0 ? null : _done / _total,
                            minHeight: 2,
                          ),
                        if (statuses.any((result) => result.error == null))
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                spacing: 12,
                                children: [
                                  for (final result in statuses.where(
                                    (result) => result.error == null,
                                  ))
                                    Text(
                                      '${result.source.name} ${result.elapsed.inMilliseconds}ms',
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              if (shown.isEmpty &&
                  _cancel == null &&
                  _hasImportedSources != null &&
                  (noTargets ||
                      _total == 0 ||
                      statuses.any((result) => result.error == null)))
                ListTile(title: Text(emptyMessage), trailing: emptyAction),
            ],
            for (final group in shown)
              OnlineResultTile(
                key: ValueKey((group.first.sourceId, group.first.nativeId)),
                group: group,
                kind: SourceEngineKind.of(
                  _statuses[group.first.sourceId]!.source,
                ),
              ),
            for (final result in failed)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InkCard(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${result.source.name} · ${sourceErrorText(context, result.error!)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 10,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          InkTag(
                            sourceStatus(context, result.error!.kind.name),
                            warning: true,
                          ),
                          SourceFailureActions(
                            source: result.source,
                            error: result.error!,
                            retry: _cancel == null
                                ? () => _search(
                                    reset: false,
                                    retry: result.source,
                                  )
                                : null,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            if (_cancel == null &&
                _nextPage.keys.any(
                  (id) =>
                      (allowed?.contains(id) ?? true) &&
                      _statuses[id]?.error == null,
                ))
              TextButton(
                onPressed: () => _search(reset: false),
                child: Text(l10n.onlineMore),
              ),
          ],
        ),
      ),
    );
  }
}

class _SearchScopeSheet extends StatefulWidget {
  const _SearchScopeSheet({required this.sources, required this.initial});

  final List<OnlineSource> sources;
  final Set<int> initial;

  @override
  State<_SearchScopeSheet> createState() => _SearchScopeSheetState();
}

class _SearchScopeSheetState extends State<_SearchScopeSheet> {
  late final _ids = Set.of(widget.initial);

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final all = _ids.length == widget.sources.length;
    return InkBottomSheetSurface(
      showDragHandle: false,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .65,
        ),
        child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.sourceSelect,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                    ),
                    TextButton(
                      onPressed: _ids.isEmpty
                          ? null
                          : () => Navigator.pop(context, _ids),
                      child: Text(l10n.confirm),
                    ),
                  ],
                ),
                CheckboxListTile(
                  title: Text(l10n.searchScopeAll),
                  tristate: true,
                  value: all
                      ? true
                      : _ids.isEmpty
                      ? false
                      : null,
                  onChanged: (_) => setState(() {
                    if (all) {
                      _ids.clear();
                    } else {
                      _ids.addAll(widget.sources.map((source) => source.id));
                    }
                  }),
                ),
                const Divider(height: 1),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: widget.sources.length,
                    itemBuilder: (_, index) {
                      final source = widget.sources[index];
                      final host = Uri.tryParse(source.sourceUrl)?.host ?? '';
                      return CheckboxListTile(
                        title: Text(source.name),
                        subtitle: host.isEmpty ? null : Text(host),
                        value: _ids.contains(source.id),
                        onChanged: (checked) => setState(() {
                          if (checked == true) {
                            _ids.add(source.id);
                          } else {
                            _ids.remove(source.id);
                          }
                        }),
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

class OnlineResultTile extends ConsumerStatefulWidget {
  const OnlineResultTile({
    super.key,
    required this.group,
    required this.kind,
    this.showSources = true,
  });
  final List<SourceBook> group;
  final SourceEngineKind kind;
  final bool showSources;

  @override
  ConsumerState<OnlineResultTile> createState() => _OnlineResultTileState();
}

class _OnlineResultTileState extends ConsumerState<OnlineResultTile> {
  bool _opening = false;

  Future<void> _open({bool shelf = false}) async {
    if (_opening) return;
    _opening = true;
    try {
      final id = await ref
          .read(onlineLibraryProvider)
          .open(widget.group, addToShelf: shelf);
      if (!mounted) return;
      if (shelf) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(context.l10n.onlineAdded)));
      } else {
        await context.push(
          widget.group.first.mediaKind == SourceMediaKind.text
              ? '/online/book/$id'
              : _onlineReaderRoute(widget.group.first.mediaKind, id),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizeError(context.l10n, error))),
        );
      }
    } finally {
      _opening = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final group = widget.group;
    final book = group.first;
    final coverBook = group
        .where((candidate) => candidate.cover.trim().isNotEmpty)
        .firstOrNull;
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final sources =
        ref.watch(onlineSourcesProvider).valueOrNull ?? const <OnlineSource>[];
    final kinds = {
      for (final source in sources) source.id: SourceEngineKind.of(source),
    };
    return Column(
      children: [
        InkWell(
          onTap: () => _open(),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 54,
                  height: 76,
                  child: coverBook == null
                      ? InkThreadCover(title: book.title)
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: OnlineCachedCover.byId(
                            sourceId: coverBook.sourceId,
                            url: coverBook.cover,
                            placeholder: InkThreadCover(title: book.title),
                          ),
                        ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        book.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: tokens.inkMenu ? inkTitleFont : null,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        [
                          book.author,
                          if (book.mediaKind == SourceMediaKind.comic)
                            l10n.formatComicArchive,
                          if (isPlaybackKind(book.mediaKind))
                            _playbackLabel(l10n, book.mediaKind),
                          book.kind,
                        ].where((value) => value.isNotEmpty).join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      if (book.latest.isNotEmpty)
                        Text(
                          book.latest,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      if (widget.showSources)
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              for (final candidate in group.take(4))
                                SourceBadge(
                                  kinds[candidate.sourceId] ?? widget.kind,
                                  size: 14,
                                ),
                              InkTag('${group.length} ${l10n.settingsSources}'),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 7),
                InkFilterChip(
                  label: l10n.onlineAdd,
                  onTap: () => _open(shelf: true),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  int? _id;
  int _refresh = 0;
  var _order = DiscoverySourceOrder.imported;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sources = ref.watch(onlineSourcesProvider);
    final discoverable = [
      for (final source in sources.valueOrNull ?? <OnlineSource>[])
        if (source.enabled && source.discoverEnabled && source.discoverable)
          source,
    ];
    final source =
        discoverable.where((source) => source.id == _id).firstOrNull ??
        discoverable.firstOrNull;
    return _OnlineMenu(
      title: l10n.navDiscover,
      tools: [
        InkCircleButton(
          bare: true,
          icon: const InkIconWidget(InkIcon.refresh),
          tooltip: l10n.refresh,
          onPressed: source == null ? null : () => setState(() => _refresh++),
        ),
      ],
      action: source == null
          ? InkCircleButton(
              bare: true,
              icon: const InkIconWidget(InkIcon.user),
              tooltip: l10n.sourceWebsiteLogin,
              onPressed: null,
            )
          : SourceLoginActions(
              source: source,
              direct: true,
              onLoginChanged: () => setState(() => _refresh++),
            ),
      children: [
        Expanded(
          child: sources.when(
            loading: () => InkStatusPanel(title: l10n.loading, loading: true),
            error: (_, _) => InkStatusPanel(
              title: l10n.sourceInvalid,
              error: true,
              actionLabel: l10n.retry,
              onAction: () => ref.invalidate(onlineSourcesProvider),
            ),
            data: (rows) {
              if (source == null) {
                return InkStatusPanel(
                  title: rows.isEmpty ? l10n.sourceEmpty : l10n.sourceNoDiscover,
                  icon: InkIcon.discover,
                  actionLabel: rows.isEmpty
                      ? l10n.sourceImport
                      : l10n.settingsSources,
                  onAction: rows.isEmpty
                      ? () => showSourceImport(context)
                      : () => context.push('/settings/sources'),
                );
              }
              return Padding(
                padding: _menuPadding(context),
                child: Column(
                  children: [
                    InkCard(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      child: ListTile(
                        key: const ValueKey('discover-source-picker'),
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: SourceBadge(SourceEngineKind.of(source)),
                        title: Text(
                          source.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: const InkIconWidget(InkIcon.chevronDown),
                        onTap: () async {
                          final id = await showInkBottomSheet<int>(
                            context: context,
                            builder: (_) => DiscoverySourcePicker(
                              sources: discoverable,
                              selected: source.id,
                              initialOrder: _order,
                              onOrderChanged: (value) => _order = value,
                            ),
                          );
                          if (mounted && id != null) setState(() => _id = id);
                        },
                      ),
                    ),
                    Expanded(
                      child: _DiscoverResults(
                        key: ValueKey((source.id, source.revision)),
                        source: source,
                        refresh: _refresh,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DiscoverResults extends ConsumerStatefulWidget {
  const _DiscoverResults({
    super.key,
    required this.source,
    required this.refresh,
  });
  final OnlineSource source;
  final int refresh;

  @override
  ConsumerState<_DiscoverResults> createState() => _DiscoverResultsState();
}

class _DiscoveryGroup {
  _DiscoveryGroup(this.heading);
  final SourceDiscovery? heading;
  final entries = <SourceDiscovery>[];

  static List<_DiscoveryGroup> fromEntries(
    List<SourceDiscovery> entries,
    SourceEngineKind engine,
  ) {
    final groups = <_DiscoveryGroup>[];
    for (final entry in entries) {
      final sectionTitle =
          entry.type <= 1 &&
          entry.url.isEmpty &&
          sourceString(entry.raw['js']).trim().isEmpty;
      // Some Legado sources give the full-width section title its own book
      // list (e.g. 晋江web). Keep that list as the group's first child.
      final style = sourceMap(entry.raw['style']);
      final fullWidthTitle =
          engine == SourceEngineKind.legado &&
          double.tryParse(sourceString(style['layout_flexBasisPercent'])) == 1;
      if (sectionTitle || fullWidthTitle) {
        groups.add(_DiscoveryGroup(entry));
        if (sectionTitle) continue;
      }
      if (groups.isEmpty) groups.add(_DiscoveryGroup(null));
      groups.last.entries.add(entry);
    }
    return groups;
  }
}

class _DiscoverResultsState extends ConsumerState<_DiscoverResults> {
  SearchCancellation? _cancel;
  List<_DiscoveryGroup> _groups = const [];
  int _groupIndex = 0;
  final _items = <SourceBook>[];
  final _controlValues = <String, String>{};
  final _controlDefaults = <String, String>{};
  SourceDiscovery? _current;
  Object? _error;
  VoidCallback? _retry;
  var _page = 1;
  var _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_DiscoverResults oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) {
      _load(preserveGroup: true);
    }
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  void _selectGroup(int index) {
    if (index == _groupIndex) return;
    setState(() => _groupIndex = index);
    final entries = _groups[index].entries;
    final first = entries.where((entry) => entry.listsBooks).firstOrNull;
    if (first != null) {
      _load(value: first);
    } else if (!entries.any(
      (entry) =>
          entry.type >= 2 || sourceString(entry.raw['js']).trim().isNotEmpty,
    )) {
      _cancel?.cancel();
      setState(() {
        _cancel = null;
        _current = null;
        _error = null;
        _items.clear();
        _more = false;
      });
    }
  }

  Future<void> _choose(SourceDiscovery entry) async {
    if (entry.type != 1) {
      if (SourceEngineKind.of(widget.source) == SourceEngineKind.qingyue &&
          sourceString(entry.raw['js']).isNotEmpty) {
        await _applyControl(entry);
        return;
      }
      await _load(value: entry);
      return;
    }
    try {
      final url = publicSourceUri(entry.url);
      await visitSourceWebsite(context, widget.source, url);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(sourceErrorText(context, error))),
        );
      }
    }
  }

  Future<void> _applyControl(SourceDiscovery entry) async {
    if (_cancel != null) return;
    final cancel = SearchCancellation();
    final toasts = <String>[];
    setState(() {
      _cancel = cancel;
      _error = null;
    });
    try {
      final shouldRefreshEntries = await ref
          .read(onlineLibraryProvider)
          .applyDiscoveryControl(
            widget.source,
            entry,
            Map.of(_controlValues),
            cancel,
            onToast: toasts.add,
          );
      if (!mounted || !identical(_cancel, cancel)) return;
      if (toasts.isNotEmpty) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(toasts.last)));
      }
      setState(() => _cancel = null);
      if (shouldRefreshEntries || entry.type >= 2) {
        await _load(preserveGroup: true);
      } else if (_current case final current?) {
        await _load(value: current);
      } else {
        await _load(preserveGroup: true);
      }
    } catch (error) {
      if (mounted && identical(_cancel, cancel)) {
        void retry() => _applyControl(entry);
        setState(() {
          _error = error;
          _retry = retry;
        });
        if (error is SourceVerificationRequired) {
          _promptVerification(error, retry);
        }
      }
    } finally {
      if (mounted && identical(_cancel, cancel)) setState(() => _cancel = null);
    }
  }

  void _promptVerification(
    SourceVerificationRequired verification,
    VoidCallback? retry,
  ) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      showSourceVerificationDialog(
        context,
        source: widget.source,
        verification: verification,
        retry: retry,
      );
    });
  }

  Future<void> _load({
    SourceDiscovery? value,
    bool next = false,
    bool preserveGroup = false,
  }) async {
    _cancel?.cancel();
    final cancel = SearchCancellation();
    final prevGroupIndex = _groupIndex;
    final prevHeadingTitle = _groups.isNotEmpty && _groupIndex < _groups.length
        ? _groups[_groupIndex].heading?.title
        : null;
    final prevCurrentTitle = _current?.title;
    setState(() {
      _error = null;
      _cancel = cancel;
      if (!next) {
        _current = value;
        _items.clear();
        _page = 1;
        _more = false;
      }
    });
    try {
      final library = ref.read(onlineLibraryProvider);
      if (value == null) {
        final entries = await library.discoverEntries(widget.source, cancel);
        if (mounted && identical(cancel, _cancel)) {
          final groups = _DiscoveryGroup.fromEntries(
            entries,
            SourceEngineKind.of(widget.source),
          );
          final matchingEntry = preserveGroup && prevCurrentTitle != null
              ? entries
                    .where(
                      (entry) =>
                          entry.listsBooks && entry.title == prevCurrentTitle,
                    )
                    .firstOrNull
              : null;
          final first =
              matchingEntry ??
              entries.where((entry) => entry.listsBooks).firstOrNull;
          var nextGroupIndex = first == null
              ? 0
              : groups.indexWhere((g) => g.entries.contains(first));
          if (preserveGroup && groups.isNotEmpty) {
            if (prevHeadingTitle != null) {
              final byTitle = groups.indexWhere(
                (g) => g.heading?.title == prevHeadingTitle,
              );
              if (byTitle >= 0) nextGroupIndex = byTitle;
            } else if (prevGroupIndex >= 0 && prevGroupIndex < groups.length) {
              nextGroupIndex = prevGroupIndex;
            }
          }
          if (nextGroupIndex < 0) nextGroupIndex = 0;
          final prevControls = Map<String, String>.from(_controlValues);
          final prevDefaults = Map<String, String>.from(_controlDefaults);
          setState(() {
            _groups = groups;
            _groupIndex = nextGroupIndex;
            _controlValues.clear();
            _controlDefaults.clear();
            for (final entry in entries.where(
              (entry) => entry.type == 2 || entry.type == 3,
            )) {
              final serverDefault = sourceString(entry.raw['default']);
              _controlDefaults[entry.title] = serverDefault;
              final serverChanged =
                  preserveGroup &&
                  prevDefaults.containsKey(entry.title) &&
                  serverDefault != prevDefaults[entry.title];
              final prevValue = prevControls[entry.title] ?? '';
              _controlValues[entry.title] = serverChanged || prevValue.isEmpty
                  ? serverDefault
                  : prevValue;
            }
          });
          if (first != null) await _load(value: first);
        }
      } else {
        if ((value.type >= 2 ||
                sourceString(value.raw['js']).trim().isNotEmpty) &&
            SourceEngineKind.of(widget.source) == SourceEngineKind.qingyue) {
          await library.applyDiscoveryControl(
            widget.source,
            value,
            Map.of(_controlValues),
            cancel,
          );
        }
        final books = await library.discoverBooks(
          widget.source,
          value,
          _page,
          cancel,
        );
        if (!mounted || !identical(cancel, _cancel)) return;
        final ids = _items.map((item) => item.nativeId).toSet();
        final fresh = books.where((book) => ids.add(book.nativeId)).toList();
        setState(() {
          _items.addAll(fresh);
          _more = fresh.isNotEmpty;
          if (_more) _page++;
        });
      }
    } catch (err) {
      if (mounted && identical(cancel, _cancel)) {
        void retry() => _load(value: value, next: next);
        setState(() {
          _error = err;
          _retry = retry;
        });
        if (err is SourceVerificationRequired) {
          _promptVerification(err, retry);
        }
      }
    } finally {
      if (mounted && identical(cancel, _cancel)) setState(() => _cancel = null);
    }
  }

  Widget _categoryControl(SourceDiscovery entry, String label) {
    final decoration = InputDecoration(
      labelText: entry.title,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
    );
    switch (entry.type) {
      case 2:
        final raw = entry.raw['chars'];
        final options = raw is List
            ? raw.map(sourceString).where((value) => value.isNotEmpty).toSet()
            : const <String>{};
        final current = _controlValues[entry.title];
        return ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 92, maxWidth: 132),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              minimumSize: const Size(0, 36),
            ),
            onPressed: _cancel != null || options.isEmpty
                ? null
                : () async {
                    final value = await showInkOptionSheet<String>(
                      context: context,
                      title: entry.title,
                      options: [
                        for (final option in options)
                          InkOptionItem(value: option, label: option),
                      ],
                      selectedValue: current,
                    );
                    if (!mounted || value == null) return;
                    _controlValues[entry.title] = value;
                    _applyControl(entry);
                  },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    options.contains(current) ? current! : entry.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 4),
                const InkIconWidget(InkIcon.chevronDown, size: 15),
              ],
            ),
          ),
        );
      case 3:
        return SizedBox(
          width: 148,
          child: TextFormField(
            initialValue: _controlValues[entry.title],
            enabled: _cancel == null,
            maxLines: 1,
            decoration: decoration,
            onChanged: (value) => _controlValues[entry.title] = value,
            onFieldSubmitted: (_) => _applyControl(entry),
          ),
        );
      case 4:
        return FilledButton(
          style: FilledButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            minimumSize: const Size(0, 36),
          ),
          onPressed: _cancel == null ? () => _applyControl(entry) : null,
          child: Text(
            entry.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );
      default:
        return InkFilterChip(
          label: label,
          selected: _current == entry,
          onTap: () => _choose(entry),
        );
    }
  }

  Widget _tabRow(Iterable<Widget> tabs, {Key? key}) => SingleChildScrollView(
    key: key,
    scrollDirection: Axis.horizontal,
    child: Row(
      spacing: 6,
      children: [
        for (final tab in tabs)
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: tab,
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final kind = SourceEngineKind.of(widget.source);
    final group = _groups.isEmpty ? null : _groups[_groupIndex];
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 10, 0, 10),
      children: [
        if (group != null) ...[
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _tabRow([
              for (final (index, section) in _groups.indexed)
                InkWashTab(
                  label: section.heading?.title ?? l10n.shelfGroupAll,
                  selected: index == _groupIndex,
                  onTap: () => _selectGroup(index),
                ),
            ]),
          ),
          if (group.entries.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 3, bottom: 6),
              child: _tabRow(
                group.entries.map(
                  (entry) => _categoryControl(
                    entry,
                    identical(entry, group.heading)
                        ? l10n.shelfGroupAll
                        : entry.title,
                  ),
                ),
                key: ValueKey(group),
              ),
            ),
        ],
        if (_cancel != null) const LinearProgressIndicator(),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: InkCard(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    error is SourceException
                        ? sourceStatus(context, error.kind.name)
                        : l10n.sourceInvalid,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    sourceErrorText(context, error),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  SourceFailureActions(
                    source: widget.source,
                    error: error,
                    retry: _retry,
                  ),
                ],
              ),
            ),
          ),
        if ((_current != null || _groups.isEmpty) &&
            _items.isEmpty &&
            _cancel == null &&
            _error == null)
          ListTile(title: Text(l10n.onlineNoResults)),
        for (final item in _items)
          OnlineResultTile(
            key: ValueKey((item.sourceId, item.nativeId)),
            group: [item],
            kind: kind,
            showSources: false,
          ),
        if (_more && _cancel == null && _error == null)
          TextButton(
            onPressed: () => _load(value: _current, next: true),
            child: Text(l10n.onlineMore),
          ),
      ],
    );
  }
}

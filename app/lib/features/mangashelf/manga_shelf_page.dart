import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart';
import '../../core/widgets/ink_status_panel.dart';
import '../../core/widgets/ink_wash.dart';
import '../../core/widgets/md3_surface.dart';
import '../../data/db/app_database.dart';
import '../../data/providers/app_providers.dart';
import '../importer/file_import_actions.dart';
import '../bookshelf/shelf_sheets.dart';
import '../bookshelf/work_presentation.dart';

class MangaShelfPage extends ConsumerStatefulWidget {
  const MangaShelfPage({super.key, this.segments});

  final Widget? segments;

  @override
  ConsumerState<MangaShelfPage> createState() => _MangaShelfPageState();
}

class _MangaShelfPageState extends ConsumerState<MangaShelfPage> {
  bool _unreadOnly = false;
  bool _showSearch = false;
  String _query = '';
  final Set<int> _selectedIds = {};

  static const _palettes = [
    [Color(0xFF1F2733), Color(0xFF3E4E63)],
    [Color(0xFF6B2D2D), Color(0xFF9C4747)],
    [Color(0xFF2B4C40), Color(0xFF477867)],
    [Color(0xFF283454), Color(0xFF465A8E)],
    [Color(0xFF3A3546), Color(0xFF5D5670)],
  ];

  void _toggleSelect(int id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  Future<void> _markMangas(List<int> ids, {required bool finished}) async {
    final db = ref.read(appDatabaseProvider);
    for (final id in ids) {
      await db.updateMangaMeta(id, shelfGroup: finished ? '已读完' : '在读');
      await db.markAllChaptersRead(id, finished);
    }
    if (mounted) setState(() => _selectedIds.removeAll(ids));
  }

  void _mangaActions(Manga manga, List<Shelf> shelves, int shelfId) {
    if (_selectedIds.isNotEmpty) {
      _toggleSelect(manga.id);
      return;
    }
    final l10n = context.l10n;
    final finished = isMangaFinished(manga);
    final ids = [manga.id];
    showWorkActions(
      context,
      identity: WorkIdentity(
        compact: true,
        cover: LocalWorkCover(title: manga.title, path: manga.coverPath),
        title: manga.title,
        author: localizedAuthor(l10n, manga.author),
        metadata: [
          [
            manga.format,
            localizedShelfName(
              l10n,
              shelves.where((shelf) => shelf.id == shelfId).firstOrNull,
              isComic: true,
            ),
          ].join(' · '),
          l10n.chaptersVolumeList(manga.totalChapters),
        ],
      ),
      actions: [
        ShelfAction(
          l10n.details,
          Icons.info_outline,
          () => context.push('/manga/${manga.id}'),
        ),
        ShelfAction(
          l10n.moveShelf,
          Icons.drive_file_move_outline,
          () => _batchMoveShelf(shelves, shelfId, mangaIds: ids),
        ),
        ShelfAction(
          manga.isPinned ? l10n.unpinFromShelf : l10n.pinToShelf,
          Icons.push_pin_outlined,
          () => ref
              .read(appDatabaseProvider)
              .updateMangaMeta(manga.id, isPinned: !manga.isPinned),
        ),
        ShelfAction(
          finished ? l10n.resetUnread : l10n.markAllRead,
          Icons.done_all,
          () => _markMangas(ids, finished: !finished),
        ),
        ShelfAction(
          l10n.shelfDetailSelect,
          Icons.checklist_outlined,
          () => _toggleSelect(manga.id),
        ),
      ],
      remove: ShelfAction(
        l10n.removeManga,
        Icons.delete_outline,
        () => _batchRemoveMangas(mangaIds: ids),
      ),
    );
  }

  Future<void> _batchMoveShelf(
    List<Shelf> shelves,
    int currentShelfId, {
    List<int>? mangaIds,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final ids = mangaIds ?? _selectedIds.toList(growable: false);
    final targetShelfId = await showMoveToShelfDialog(
      context: context,
      db: db,
      mediaKind: 'comic',
      shelves: shelves,
      currentShelfId: currentShelfId,
    );
    if (targetShelfId == null || !mounted) return;
    final count = ids.length;
    await db.moveMangasToShelf(ids, targetShelfId);
    if (!mounted) return;
    setState(() => _selectedIds.removeAll(ids));
    final updatedShelves = await db.getShelves('comic');
    final targetShelf = updatedShelves
        .where((s) => s.id == targetShelfId)
        .firstOrNull;
    if (!mounted) return;
    final l10n = context.l10n;
    final targetName = localizedShelfName(l10n, targetShelf, isComic: true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.moveMangaSuccess(count, targetName))),
    );
  }

  Future<void> _batchRemoveMangas({List<int>? mangaIds}) async {
    final l10n = context.l10n;
    final ids = mangaIds ?? _selectedIds.toList(growable: false);
    final count = ids.length;
    final choice = await showInkOptionSheet<String>(
      context: context,
      title: l10n.removeMangaTitle(count),
      options: [
        InkOptionItem(
          value: 'archive',
          label: l10n.removeArchiveMangaOption,
          icon: InkIcon.history,
        ),
        InkOptionItem(
          value: 'permanent',
          label: l10n.removePermanentOption,
          icon: InkIcon.trash,
          danger: true,
        ),
      ],
    );
    if (choice == null || !mounted) return;
    if (choice == 'archive') {
      await ref.read(appDatabaseProvider).archiveMangasByIds(ids);
    } else if (choice == 'permanent') {
      await ref.read(importServiceProvider).permanentlyDeleteMangas(ids);
    }
    if (mounted) setState(() => _selectedIds.removeAll(ids));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final l10n = context.l10n;
    final mangasAsync = ref.watch(mangasStreamProvider);
    final shelves =
        ref.watch(mangaShelvesStreamProvider).valueOrNull ?? const <Shelf>[];
    final rawActiveShelfId = ref.watch(activeMangaShelfIdProvider);
    final activeShelfId = AppDatabase.resolveEffectiveShelfId(
      rawActiveShelfId,
      shelves,
    );
    final activeShelf = shelves.where((s) => s.id == activeShelfId).firstOrNull;
    final headerTitle = localizedShelfName(l10n, activeShelf, isComic: true);
    final ink = tokens.inkMenu && widget.segments != null;
    final selecting = _selectedIds.isNotEmpty;
    final navBottomInset = KeyboardInsetPadding.remainingBottomPaddingOf(
      context,
      enabled: _showSearch,
    );
    final wide = isWideLayout(context);
    final shelf = SafeArea(
      bottom: false,
      child: Stack(
        children: [
          Column(
            children: [
              InkHeaderBar(
                compact: true,
                title: selecting
                    ? l10n.selectedCountManga(_selectedIds.length)
                    : l10n.navBooks,
                actions: selecting
                    ? [
                        TextButton(
                          onPressed: () => setState(() => _selectedIds.clear()),
                          child: Text(
                            l10n.cancel,
                            style: TextStyle(color: tokens.accentPrimary),
                          ),
                        ),
                      ]
                    : [
                        InkCircleButton(
                          bare: true,
                          icon: InkIconWidget(
                            InkIcon.search,
                            size: 18,
                            color: tokens.inkPrimary,
                          ),
                          highlighted: _showSearch,
                          tooltip: l10n.searchManga,
                          onPressed: () => setState(() {
                            _showSearch = !_showSearch;
                            if (!_showSearch) _query = '';
                          }),
                        ),
                        const SizedBox(width: 4),
                        InkCircleButton(
                          bare: true,
                          icon: InkIconWidget(
                            InkIcon.filter,
                            size: 18,
                            color: _unreadOnly
                                ? tokens.accentPrimary
                                : tokens.inkPrimary,
                          ),
                          highlighted: _unreadOnly,
                          tooltip: l10n.unreadOnly,
                          onPressed: () =>
                              setState(() => _unreadOnly = !_unreadOnly),
                        ),
                        if (ink)
                          InkCircleButton(
                            bare: true,
                            icon: const InkIconWidget(InkIcon.plus, size: 19),
                            tooltip: l10n.importLocalManga,
                            onPressed: () => ref
                                .read(shelfFilePickerProvider)
                                .pick(context, ref),
                          ),
                      ],
              ),
              InkShelfNavigation(
                segments: widget.segments,
                shelf: headerTitle,
                onShelfTap: () => showShelfSwitcherSheet(
                  context: context,
                  mediaKind: 'comic',
                ),
              ),
              if (_showSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: InkTextField(
                    autofocus: true,
                    prefixIcon: InkIcon.search,
                    hintText: l10n.searchMangaHint,
                    onChanged: (v) => setState(() => _query = v.trim()),
                  ),
                ),
              Expanded(
                child: mangasAsync.when(
                  loading: () => InkStatusPanel(
                    title: l10n.loading,
                    loading: true,
                  ),
                  error: (_, _) => InkStatusPanel(
                    title: l10n.shelfCouldNotLoad,
                    error: true,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(mangasStreamProvider),
                  ),
                  data: (list) {
                    final shelfMangas = shelves.isEmpty
                        ? list
                        : list
                              .where(
                                (m) =>
                                    AppDatabase.resolveEffectiveShelfId(
                                      m.shelfId,
                                      shelves,
                                    ) ==
                                    activeShelfId,
                              )
                              .toList();
                    final filtered = shelfMangas.where((m) {
                      final unreadOk = !_unreadOnly || m.unreadCount > 0;
                      final qMatch =
                          _query.isEmpty ||
                          m.title.toLowerCase().contains(
                            _query.toLowerCase(),
                          ) ||
                          m.author.toLowerCase().contains(_query.toLowerCase());
                      return unreadOk && qMatch;
                    }).toList();
                    final bottomPad = navBottomInset + 80;
                    return filtered.isEmpty
                        ? Center(
                            child: SingleChildScrollView(
                              padding: EdgeInsets.only(
                                left: 24,
                                right: 24,
                                bottom: navBottomInset + 16,
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  InkIconWidget(
                                    InkIcon.manga,
                                    size: 40,
                                    color: tokens.inkMuted,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    list.isEmpty
                                        ? l10n.emptyLibraryManga
                                        : (shelfMangas.isEmpty
                                              ? l10n.emptyShelfManga(
                                                  headerTitle,
                                                )
                                              : _query.isNotEmpty
                                              ? l10n.onlineNoResults
                                              : l10n.emptyGroupManga),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                  if (shelfMangas.isEmpty) ...[
                                    const SizedBox(height: 14),
                                    Wrap(
                                      spacing: 10,
                                      runSpacing: 8,
                                      alignment: WrapAlignment.center,
                                      children: [
                                        FilledButton.icon(
                                          style: ink
                                              ? null
                                              : FilledButton.styleFrom(
                                                  backgroundColor:
                                                      tokens.accentPrimary,
                                                  shape: const StadiumBorder(),
                                                ),
                                          onPressed: () => ref
                                              .read(shelfFilePickerProvider)
                                              .pick(context, ref),
                                          icon: InkIconWidget(
                                            InkIcon.importTray,
                                            size: 16,
                                            color: Theme.of(context)
                                                .colorScheme
                                                .onPrimary,
                                          ),
                                          label: Text(l10n.importLocalManga),
                                        ),
                                        if (shelves.length > 1)
                                          OutlinedButton(
                                            style: ink
                                                ? null
                                                : OutlinedButton.styleFrom(
                                                    shape:
                                                        const StadiumBorder(),
                                                    side: BorderSide(
                                                      color:
                                                          tokens.subtleBorder,
                                                    ),
                                                  ),
                                            onPressed: () =>
                                                showShelfSwitcherSheet(
                                                  context: context,
                                                  mediaKind: 'comic',
                                                ),
                                            child: Text(
                                              l10n.switchOtherShelf,
                                              style: TextStyle(
                                                color: tokens.inkPrimary,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          )
                        : GridView.builder(
                            padding: EdgeInsets.fromLTRB(14, 0, 14, bottomPad),
                            gridDelegate: adaptiveShelfGridDelegate(
                              context,
                              childAspectRatio: 0.68,
                            ),
                            itemCount: filtered.length,
                            itemBuilder: (context, idx) {
                              final manga = filtered[idx];
                              final colors =
                                  _palettes[manga.title.hashCode.abs() %
                                      _palettes.length];
                              final isSelected = _selectedIds.contains(
                                manga.id,
                              );
                              return _MangaGridCard(
                                manga: manga,
                                colors: colors,
                                selected: isSelected,
                                onTap: () {
                                  if (selecting) {
                                    _toggleSelect(manga.id);
                                  } else {
                                    context.push('/manga/${manga.id}');
                                  }
                                },
                                onLongPress: () => _mangaActions(
                                  manga,
                                  shelves,
                                  activeShelfId,
                                ),
                              );
                            },
                          );
                  },
                ),
              ),
            ],
          ),
          if (selecting)
            Builder(
              builder: (context) {
                final curMangas = mangasAsync.valueOrNull ?? const <Manga>[];
                final selectedMangas = curMangas
                    .where((m) => _selectedIds.contains(m.id))
                    .toList();
                final allFinished =
                    selectedMangas.isNotEmpty &&
                    selectedMangas.every(isMangaFinished);
                return Positioned(
                  left: 0,
                  right: 0,
                  bottom: navBottomInset,
                  child: Material(
                    color: tokens.cardSurface,
                    surfaceTintColor: Colors.transparent,
                    shape: Border(top: BorderSide(color: tokens.subtleBorder)),
                    child: Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: wide ? 560 : double.infinity,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          child: OverflowBar(
                            alignment: MainAxisAlignment.spaceAround,
                            overflowAlignment: OverflowBarAlignment.center,
                            children: [
                              TextButton(
                                onPressed: () =>
                                    _batchMoveShelf(shelves, activeShelfId),
                                child: Text(
                                  l10n.moveShelf,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: tokens.accentPrimary,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: () => _markMangas(
                                  _selectedIds.toList(),
                                  finished: !allFinished,
                                ),
                                child: Text(
                                  allFinished
                                      ? l10n.resetUnread
                                      : l10n.markAllRead,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: tokens.accentPrimary,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _batchRemoveMangas,
                                child: Text(
                                  l10n.removeManga,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: tokens.accentWarm,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            )
          else if (!ink)
            Positioned(
              right: 18,
              bottom: navBottomInset + 18,
              child: FloatingActionButton.small(
                heroTag: 'manga_import_fab',
                backgroundColor: tokens.accentPrimary,
                foregroundColor: Theme.of(context).colorScheme.onPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                onPressed: () =>
                    ref.read(shelfFilePickerProvider).pick(context, ref),
                child: InkIconWidget(
                  InkIcon.plus,
                  size: 20,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
        ],
      ),
    );
    return KeyboardInsetPadding(enabled: _showSearch, child: shelf);
  }
}

class _MangaGridCard extends StatelessWidget {
  const _MangaGridCard({
    required this.manga,
    required this.colors,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final Manga manga;
  final List<Color> colors;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final hasCover =
        manga.coverPath != null && File(manga.coverPath!).existsSync();

    final cover = ClipRRect(
      borderRadius: BorderRadius.circular(tokens.inkMenu ? 4 : 11),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCover)
            Image.file(
              File(manga.coverPath!),
              fit: BoxFit.cover,
              errorBuilder: tokens.inkMenu
                  ? (_, _, _) => InkThreadCover(title: manga.title)
                  : null,
            )
          else if (tokens.inkMenu)
            InkThreadCover(title: manga.title)
          else
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: colors,
                ),
              ),
            ),
          if (selected || manga.unreadCount > 0)
            Positioned(
              top: 6,
              left: selected || !tokens.inkMenu ? 6 : null,
              right: !selected && tokens.inkMenu ? 6 : null,
              child: selected
                  ? Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: InkIconWidget(
                          InkIcon.check,
                          size: 12,
                          color: Theme.of(context).colorScheme.onPrimary,
                        ),
                      ),
                    )
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5.5,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.accentPrimary,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '${manga.unreadCount}',
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
            ),
          if (!tokens.inkMenu)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(7, 20, 7, 7),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
                child: Text(
                  manga.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    if (tokens.inkMenu) {
      final l10n = context.l10n;
      return InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: cover),
            const SizedBox(height: 5),
            Text(
              manga.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: inkTitleFont, fontSize: 14),
            ),
            Text(
              l10n.historyMangaSubtitle(
                localizedAuthor(l10n, manga.author),
                manga.totalChapters,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.inkMuted),
            ),
          ],
        ),
      );
    }
    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(10),
      child: cover,
    );
  }
}

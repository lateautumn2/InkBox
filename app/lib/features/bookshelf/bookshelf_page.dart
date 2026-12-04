import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/navigation/book_opening_page.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart';
import '../../core/widgets/ink_status_panel.dart';
import '../../core/widgets/ink_wash.dart';
import '../../core/widgets/md3_surface.dart';
import '../../data/db/app_database.dart';
import '../../data/providers/app_providers.dart';
import '../importer/file_import_actions.dart';
import 'book_order.dart';
import 'shelf_sheets.dart';
import 'work_presentation.dart';

class BookshelfPage extends ConsumerStatefulWidget {
  const BookshelfPage({super.key, this.segments});

  final Widget? segments;

  @override
  ConsumerState<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends ConsumerState<BookshelfPage> {
  bool _isGrid = true;
  bool _showSearch = false;
  String _query = '';
  final _searchController = TextEditingController();
  BookShelfSort _sortMode = BookShelfSort.lastRead;
  final Set<int> _selectedIds = {};

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    _searchController.clear();
    setState(() => _query = '');
  }

  static const _coverPalettes = [
    [Color(0xFF1D3557), Color(0xFF3B608C)],
    [Color(0xFF264653), Color(0xFF437689)],
    [Color(0xFF3D3456), Color(0xFF64588A)],
    [Color(0xFF7D3838), Color(0xFFA85252)],
    [Color(0xFF2D4F44), Color(0xFF487A69)],
    [Color(0xFF36414E), Color(0xFF59697D)],
  ];

  List<Color> _paletteFor(Book book) {
    return _coverPalettes[book.title.hashCode.abs() % _coverPalettes.length];
  }

  void _toggleSelect(int id) {
    setState(() {
      if (!_selectedIds.remove(id)) _selectedIds.add(id);
    });
  }

  Future<void> _markBooks(List<Book> books, {required bool finished}) async {
    final db = ref.read(appDatabaseProvider);
    for (final book in books) {
      final double? nextRatio;
      if (finished) {
        nextRatio = 1;
      } else if (book.progressRatio >= .99) {
        nextRatio = book.currentChapterIndex == 0 && book.currentCharOffset == 0
            ? 0
            : .98;
      } else {
        nextRatio = null;
      }
      await db.updateBookMeta(
        book.id,
        shelfGroup: finished ? '已读完' : '在读',
        progressRatio: nextRatio,
      );
    }
    if (mounted) {
      setState(() => _selectedIds.removeAll(books.map((book) => book.id)));
    }
  }

  void _bookActions(Book book, List<Shelf> shelves, int activeShelfId) {
    if (_selectedIds.isNotEmpty) {
      _toggleSelect(book.id);
      return;
    }
    final l10n = context.l10n;
    final finished = isBookFinished(book);
    final ids = [book.id];
    showWorkActions(
      context,
      identity: WorkIdentity(
        compact: true,
        title: book.title,
        author: localizedAuthor(l10n, book.author),
        metadata: [
          [
            book.format,
            localizedShelfName(
              l10n,
              shelves.where((shelf) => shelf.id == activeShelfId).firstOrNull,
              isComic: false,
            ),
          ].join(' · '),
          l10n.readProgressShort((book.progressRatio * 100).round().toString()),
        ],
        cover: _BookCoverArt(
          book: book,
          palette: _paletteFor(book),
          compact: true,
        ),
      ),
      actions: [
        ShelfAction(
          l10n.details,
          Icons.info_outline,
          () => context.push('/book/${book.id}'),
        ),
        ShelfAction(
          l10n.moveShelf,
          Icons.drive_file_move_outline,
          () => _batchMoveShelf(shelves, activeShelfId, bookIds: ids),
        ),
        ShelfAction(
          book.isPinned ? l10n.unpinFromShelf : l10n.pinToShelf,
          Icons.push_pin_outlined,
          () => ref
              .read(appDatabaseProvider)
              .updateBookMeta(book.id, isPinned: !book.isPinned),
        ),
        ShelfAction(
          finished ? l10n.markReading : l10n.markFinished,
          Icons.done_all,
          () => _markBooks([book], finished: !finished),
        ),
        ShelfAction(
          l10n.shelfDetailSelect,
          Icons.checklist_outlined,
          () => _toggleSelect(book.id),
        ),
      ],
      remove: ShelfAction(
        l10n.removeBooks,
        Icons.delete_outline,
        () => _batchRemoveBooks(bookIds: ids),
      ),
    );
  }

  Future<void> _showSortSheet() async {
    final l10n = context.l10n;
    final picked = await showInkOptionSheet<BookShelfSort>(
      context: context,
      title: l10n.sortBy,
      selectedValue: _sortMode,
      options: [
        InkOptionItem(value: BookShelfSort.lastRead, label: l10n.sortLastRead),
        InkOptionItem(value: BookShelfSort.addedAt, label: l10n.sortAddedAt),
        InkOptionItem(value: BookShelfSort.title, label: l10n.sortTitle),
        InkOptionItem(value: BookShelfSort.progress, label: l10n.sortProgress),
      ],
    );
    if (picked != null && mounted) {
      setState(() => _sortMode = picked);
    }
  }

  Future<void> _batchMoveShelf(
    List<Shelf> shelves,
    int currentShelfId, {
    List<int>? bookIds,
  }) async {
    final db = ref.read(appDatabaseProvider);
    final ids = bookIds ?? _selectedIds.toList(growable: false);
    final targetShelfId = await showMoveToShelfDialog(
      context: context,
      db: db,
      mediaKind: 'book',
      shelves: shelves,
      currentShelfId: currentShelfId,
    );
    if (targetShelfId == null || !mounted) return;
    final count = ids.length;
    await db.moveBooksToShelf(ids, targetShelfId);
    if (!mounted) return;
    setState(() => _selectedIds.removeAll(ids));
    final updatedShelves = await db.getShelves('book');
    final targetShelf = updatedShelves
        .where((s) => s.id == targetShelfId)
        .firstOrNull;
    if (!mounted) return;
    final l10n = context.l10n;
    final targetName = localizedShelfName(l10n, targetShelf, isComic: false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(l10n.moveBookSuccess(count, targetName))),
    );
  }

  Future<void> _batchRemoveBooks({List<int>? bookIds}) async {
    final l10n = context.l10n;
    final ids = bookIds ?? _selectedIds.toList(growable: false);
    final count = ids.length;
    final choice = await showInkOptionSheet<String>(
      context: context,
      title: l10n.removeBooksTitle(count),
      options: [
        InkOptionItem(
          value: 'archive',
          label: l10n.removeArchiveOption,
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
      await ref.read(appDatabaseProvider).archiveBooksByIds(ids);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.archivedBooksToast(count))),
        );
      }
    } else if (choice == 'permanent') {
      await ref.read(importServiceProvider).permanentlyDeleteBooks(ids);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.deletedBooksToast(count))),
        );
      }
    }
    if (mounted) setState(() => _selectedIds.removeAll(ids));
  }

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final l10n = context.l10n;
    final booksAsync = ref.watch(booksStreamProvider);
    final readingTimes = _sortMode == BookShelfSort.lastRead
        ? ref.watch(bookReadingTimesProvider).valueOrNull ??
              const <String, int>{}
        : const <String, int>{};
    final shelves =
        ref.watch(bookShelvesStreamProvider).valueOrNull ?? const <Shelf>[];
    final rawActiveShelfId = ref.watch(activeBookShelfIdProvider);
    final activeShelfId = AppDatabase.resolveEffectiveShelfId(
      rawActiveShelfId,
      shelves,
    );
    final activeShelf = shelves.where((s) => s.id == activeShelfId).firstOrNull;
    final headerTitle = localizedShelfName(l10n, activeShelf, isComic: false);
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
                    ? l10n.selectedCountBooks(_selectedIds.length)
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
                          tooltip: l10n.searchBooks,
                          onPressed: () {
                            if (_showSearch) _searchController.clear();
                            setState(() {
                              _showSearch = !_showSearch;
                              if (!_showSearch) _query = '';
                            });
                          },
                        ),
                        const SizedBox(width: 4),
                        InkCircleButton(
                          bare: true,
                          icon: InkIconWidget(
                            _isGrid ? InkIcon.list : InkIcon.grid,
                            size: 18,
                            color: tokens.inkPrimary,
                          ),
                          tooltip: _isGrid ? l10n.listView : l10n.gridView,
                          onPressed: () => setState(() => _isGrid = !_isGrid),
                        ),
                        const SizedBox(width: 4),
                        InkCircleButton(
                          bare: true,
                          icon: InkIconWidget(
                            InkIcon.sort,
                            size: 17,
                            color: tokens.inkPrimary,
                          ),
                          tooltip: l10n.sortBy,
                          onPressed: _showSortSheet,
                        ),
                        if (ink)
                          InkCircleButton(
                            bare: true,
                            icon: const InkIconWidget(InkIcon.plus, size: 19),
                            tooltip: l10n.importLocalBooks,
                            onPressed: () => ref
                                .read(shelfFilePickerProvider)
                                .pick(context, ref),
                          ),
                      ],
              ),
              InkShelfNavigation(
                segments: widget.segments,
                shelf: headerTitle,
                onShelfTap: () =>
                    showShelfSwitcherSheet(context: context, mediaKind: 'book'),
              ),
              if (_showSearch)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: InkTextField(
                    controller: _searchController,
                    autofocus: true,
                    prefixIcon: InkIcon.search,
                    hintText: l10n.searchBooksHint,
                    onChanged: (v) => setState(() => _query = v.trim()),
                    onSubmitted: (_) => FocusScope.of(context).unfocus(),
                    suffix: _searchController.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: l10n.clear,
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: _clearSearch,
                          ),
                  ),
                ),
              Expanded(
                child: booksAsync.when(
                  loading: () => InkStatusPanel(
                    title: l10n.loading,
                    loading: true,
                  ),
                  error: (_, _) => InkStatusPanel(
                    title: l10n.shelfCouldNotLoad,
                    error: true,
                    actionLabel: l10n.retry,
                    onAction: () => ref.invalidate(booksStreamProvider),
                  ),
                  data: (allBooks) {
                    final shelfBooks = shelves.isEmpty
                        ? allBooks
                        : allBooks
                              .where(
                                (b) =>
                                    AppDatabase.resolveEffectiveShelfId(
                                      b.shelfId,
                                      shelves,
                                    ) ==
                                    activeShelfId,
                              )
                              .toList();
                    final query = _query.toLowerCase();
                    final filtered = orderShelfBooks(
                      shelfBooks.where(
                        (book) =>
                            query.isEmpty ||
                            book.title.toLowerCase().contains(query) ||
                            book.author.toLowerCase().contains(query),
                      ),
                      _sortMode,
                      readingTimes: readingTimes,
                    );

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
                                    InkIcon.bookshelf,
                                    size: 42,
                                    color: tokens.inkMuted,
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    allBooks.isEmpty
                                        ? l10n.emptyLibraryBooks
                                        : (shelfBooks.isEmpty
                                              ? l10n.emptyShelfBooks(
                                                  headerTitle,
                                                )
                                              : l10n.onlineNoResults),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: tokens.inkMuted,
                                    ),
                                  ),
                                  if (shelfBooks.isNotEmpty) ...[
                                    const SizedBox(height: 14),
                                    OutlinedButton(
                                      onPressed: _clearSearch,
                                      child: Text(l10n.clear),
                                    ),
                                  ],
                                  if (shelfBooks.isEmpty) ...[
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
                                          label: Text(l10n.importLocalBooks),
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
                                                  mediaKind: 'book',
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
                        : CustomScrollView(
                            slivers: [
                              if (_isGrid)
                                SliverPadding(
                                  padding: EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    bottomPad,
                                  ),
                                  sliver: SliverGrid(
                                    gridDelegate: adaptiveShelfGridDelegate(
                                      context,
                                      childAspectRatio: 0.62,
                                    ),
                                    delegate: SliverChildBuilderDelegate((
                                      context,
                                      i,
                                    ) {
                                      final book = filtered[i];
                                      final isSelected = _selectedIds.contains(
                                        book.id,
                                      );
                                      return _BookGridItem(
                                        book: book,
                                        palette: _paletteFor(book),
                                        selected: isSelected,
                                        onTap: () {
                                          if (selecting) {
                                            _toggleSelect(book.id);
                                          } else {
                                            context.push(
                                              '/reader/book/${book.id}',
                                            );
                                          }
                                        },
                                        onLongPress: () => _bookActions(
                                          book,
                                          shelves,
                                          activeShelfId,
                                        ),
                                      );
                                    }, childCount: filtered.length),
                                  ),
                                )
                              else
                                SliverPadding(
                                  padding: EdgeInsets.fromLTRB(
                                    14,
                                    0,
                                    14,
                                    bottomPad,
                                  ),
                                  sliver: SliverList.separated(
                                    itemCount: filtered.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(height: 10),
                                    itemBuilder: (context, i) {
                                      final book = filtered[i];
                                      final isSelected = _selectedIds.contains(
                                        book.id,
                                      );
                                      return _BookListItem(
                                        book: book,
                                        palette: _paletteFor(book),
                                        selected: isSelected,
                                        onTap: () {
                                          if (selecting) {
                                            _toggleSelect(book.id);
                                          } else {
                                            context.push(
                                              '/reader/book/${book.id}',
                                            );
                                          }
                                        },
                                        onLongPress: () => _bookActions(
                                          book,
                                          shelves,
                                          activeShelfId,
                                        ),
                                        onInfoTap: () =>
                                            context.push('/book/${book.id}'),
                                      );
                                    },
                                  ),
                                ),
                            ],
                          );
                  },
                ),
              ),
            ],
          ),
          if (selecting)
            Builder(
              builder: (context) {
                final curBooks = booksAsync.valueOrNull ?? const <Book>[];
                final selectedBooks = curBooks
                    .where((b) => _selectedIds.contains(b.id))
                    .toList();
                final allFinished =
                    selectedBooks.isNotEmpty &&
                    selectedBooks.every(isBookFinished);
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
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: [
                              if (_selectedIds.length == 1)
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: _BatchActionBtn(
                                      label: l10n.details,
                                      onTap: () {
                                        final id = _selectedIds.first;
                                        setState(() => _selectedIds.clear());
                                        context.push('/book/$id');
                                      },
                                    ),
                                  ),
                                ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _BatchActionBtn(
                                    label: l10n.moveShelf,
                                    onTap: () =>
                                        _batchMoveShelf(shelves, activeShelfId),
                                  ),
                                ),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _BatchActionBtn(
                                    label: allFinished
                                        ? l10n.markReading
                                        : l10n.markFinished,
                                    onTap: () => _markBooks(
                                      selectedBooks,
                                      finished: !allFinished,
                                    ),
                                  ),
                                ),
                              ),
                              Flexible(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _BatchActionBtn(
                                    label: l10n.removeBooks,
                                    danger: true,
                                    onTap: _batchRemoveBooks,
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
                heroTag: 'bookshelf_import_fab',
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

class _BatchActionBtn extends StatelessWidget {
  const _BatchActionBtn({
    required this.label,
    required this.onTap,
    this.danger = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return TextButton(
      style: TextButton.styleFrom(
        minimumSize: Size.zero,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onTap,
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: danger ? tokens.accentWarm : tokens.accentPrimary,
        ),
      ),
    );
  }
}

class _BookCoverArt extends StatelessWidget {
  const _BookCoverArt({
    required this.book,
    required this.palette,
    this.compact = false,
  });

  final Book book;
  final List<Color> palette;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final hasCover =
        book.coverPath != null && File(book.coverPath!).existsSync();
    if (InkBoxTokens.of(context).inkMenu) {
      if (!hasCover) return InkThreadCover(title: book.title);
      return ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: Image.file(
          File(book.coverPath!),
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => InkThreadCover(title: book.title),
        ),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(compact ? 10 : 11),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (hasCover)
            Image.file(File(book.coverPath!), fit: BoxFit.cover)
          else
            Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: palette,
                ),
              ),
              padding: EdgeInsets.all(compact ? 6 : 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: compact ? 9.5 : 11.5,
                      height: 1.2,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                  if (!compact) ...[
                    const SizedBox(height: 2),
                    Text(
                      localizedAuthor(l10n, book.author),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 9.5,
                        color: Colors.white70,
                      ),
                    ),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _BookGridItem extends StatelessWidget {
  const _BookGridItem({
    required this.book,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final List<Color> palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final pct = (book.progressRatio * 100).round();
    final cover = Stack(
      children: [
        _BookCoverArt(book: book, palette: palette),
        if (selected)
          Positioned(
            top: 6,
            left: 6,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: tokens.accentPrimary,
                shape: BoxShape.circle,
              ),
              child: Center(
                child: InkIconWidget(
                  InkIcon.check,
                  size: 13,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
              ),
            ),
          ),
      ],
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
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: inkTitleFont,
                fontSize: 14,
                color: tokens.inkPrimary,
              ),
            ),
            Text(
              '${localizedAuthor(l10n, book.author)} · $pct%',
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
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: cover),
          const SizedBox(height: 5),
          Text(
            book.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: LinearProgressIndicator(
                    value: book.progressRatio.clamp(0.0, 1.0),
                    minHeight: 3,
                    backgroundColor: tokens.surfaceVariant,
                    valueColor: AlwaysStoppedAnimation(
                      pct >= 99 ? tokens.statusOk : tokens.accentPrimary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 5),
              Text(
                '$pct%',
                style: TextStyle(
                  fontSize: 9.5,
                  color: tokens.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _BookListItem extends StatelessWidget {
  const _BookListItem({
    required this.book,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    required this.onInfoTap,
  });

  final Book book;
  final List<Color> palette;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;
  final VoidCallback onInfoTap;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final l10n = context.l10n;
    final pct = (book.progressRatio * 100).round();
    final author = localizedAuthor(l10n, book.author);
    final chapter = localizedChapterTitle(l10n, book.currentChapterTitle);
    return InkCard(
      onTap: onTap,
      onLongPress: onLongPress,
      borderColor: selected ? tokens.accentPrimary : null,
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          SizedBox(
            width: 44,
            height: 60,
            child: BookOpenSource(
              child: _BookCoverArt(book: book, palette: palette, compact: true),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '$author · $chapter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(999),
                        child: LinearProgressIndicator(
                          value: book.progressRatio.clamp(0.0, 1.0),
                          minHeight: 3.5,
                          backgroundColor: tokens.surfaceVariant,
                          valueColor: AlwaysStoppedAnimation(
                            tokens.accentPrimary,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '$pct%',
                      style: TextStyle(
                        fontSize: 11,
                        color: tokens.inkMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: l10n.details,
            onPressed: onInfoTap,
            icon: InkIconWidget(InkIcon.more, size: 17, color: tokens.inkMuted),
          ),
        ],
      ),
    );
  }
}

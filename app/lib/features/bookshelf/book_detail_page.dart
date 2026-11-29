import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/floating_surface.dart';
import '../../core/widgets/ink_controls.dart';
import '../../data/db/app_database.dart';
import '../../data/platform/library_storage.dart';
import '../../data/ffi/rust_core_bridge.dart';
import '../../data/providers/app_providers.dart';
import '../book_reader/book_paginator.dart';
import '../book_reader/reader_catalog_panel.dart';
import 'work_presentation.dart';
import 'book_annotations_page.dart';
import 'shelf_sheets.dart';

class BookDetailPage extends ConsumerStatefulWidget {
  const BookDetailPage({
    super.key,
    required this.bookId,
    this.fromReader = false,
  });

  final int bookId;
  final bool fromReader;

  @override
  ConsumerState<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends ConsumerState<BookDetailPage> {
  List<BookChapterRef> _chapters = const [];
  String? _matchedRuleName;
  bool _forcedRuleUnmatched = false;
  String? _forcedRuleRawName;
  String? _detectedEncoding;
  bool _loadingToc = true;
  bool _tocReversed = false;
  Object? _lastTocFingerprint;
  int _tocRequest = 0;
  Future<bool>? _tocLoad;

  Object _tocFingerprint(Book book) => (
    book.id,
    book.filePath,
    book.tocRuleId,
    book.forcedEncoding,
    context.l10n.localeName,
  );

  Future<bool> _loadToc(Book book, {bool refresh = false}) {
    final fingerprint = _tocFingerprint(book);
    if (!refresh && _lastTocFingerprint == fingerprint) return _tocLoad!;
    _lastTocFingerprint = fingerprint;
    return _tocLoad = _readToc(book, ++_tocRequest);
  }

  Future<bool> _readToc(Book book, int request) async {
    final db = ref.read(appDatabaseProvider);
    final storage = ref.read(libraryStorageProvider);
    final l10n = context.l10n;
    final loader = BookContentLoader(
      rustCore: ref.read(rustCoreProvider),
      l10n: l10n,
    );
    setState(() => _loadingToc = true);
    try {
      final tocRules = await db.getTocRules();
      final forcedRule = book.tocRuleId != null
          ? tocRules.where((r) => r.id == book.tocRuleId).firstOrNull
          : null;
      ReadableMedia? media;
      if (LibraryStorage.isDocument(book.filePath)) {
        try {
          media = await storage.open(book.filePath, extension: book.format);
        } catch (_) {
          // The TOC loader handles unavailable files.
        }
      }
      final LoadedTocResult tocResult;
      try {
        tocResult = await loader.loadChapterToc(
          media == null ? book : book.copyWith(filePath: media.path),
          tocRules: tocRules,
          forcedRule: forcedRule,
        );
      } finally {
        await media?.close();
      }
      if (!mounted || request != _tocRequest) return false;
      setState(() {
        _chapters = tocResult.chapters;
        _matchedRuleName = tocResult.matchedRuleName;
        _forcedRuleUnmatched =
            tocResult.matchedRuleName == null && forcedRule != null;
        _forcedRuleRawName = forcedRule?.name;
        _detectedEncoding = tocResult.detectedEncoding;
        _loadingToc = false;
      });
      return tocResult.matchedRuleName != null;
    } catch (error) {
      if (mounted && request == _tocRequest) {
        setState(() {
          _chapters = const [];
          _matchedRuleName = null;
          _forcedRuleUnmatched = false;
          _forcedRuleRawName = null;
          _detectedEncoding = null;
          _loadingToc = false;
        });
        _toast(localizeError(l10n, error));
      }
      return false;
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(milliseconds: 1600),
        ),
      );
  }

  void _openChapter(Book book, int chapterIndex, {int? charOffset}) {
    if (widget.fromReader) {
      context.pop((chapterIndex: chapterIndex, charOffset: charOffset ?? 0));
    } else {
      final offSuffix = charOffset != null ? '&offset=$charOffset' : '';
      context.push('/reader/book/${book.id}?chapter=$chapterIndex$offSuffix');
    }
  }

  Future<void> _showTocRuleSelector(Book book) async {
    final db = ref.read(appDatabaseProvider);
    final rules = await db.getTocRules();
    if (!mounted) return;
    final l10n = context.l10n;
    final currentVal = book.tocRuleId ?? -1;
    final picked = await showInkOptionSheet<int>(
      context: context,
      title: l10n.selectTocRuleTitle,
      selectedValue: currentVal,
      options: [
        InkOptionItem<int>(
          value: -1,
          label: l10n.autoDetectRecommended,
          icon: InkIcon.spark,
        ),
        ...rules.map(
          (r) => InkOptionItem<int>(
            value: r.id,
            label: r.name,
            subtitle: r.example.isNotEmpty ? r.example : r.rule,
            icon: InkIcon.toc,
          ),
        ),
      ],
    );
    if (picked == null || !mounted) return;
    if (picked == -1) {
      await db.updateBookMeta(book.id, clearTocRuleId: true);
    } else {
      await db.updateBookMeta(book.id, tocRuleId: picked);
    }
    final fresh = await db.findBookById(book.id);
    if (!mounted || fresh == null) return;
    final matched = await _loadToc(fresh);
    if (!mounted || _lastTocFingerprint != _tocFingerprint(fresh)) return;
    if (_chapters.isNotEmpty) {
      final safeIdx = fresh.currentChapterIndex.clamp(0, _chapters.length - 1);
      await db.updateBookMeta(
        fresh.id,
        currentChapterTitle: _chapters[safeIdx].title,
      );
    }
    if (!mounted) return;
    _toast(
      matched
          ? l10n.tocReloadedCount(_chapters.length)
          : l10n.tocNoMatchFallback(_chapters.length),
    );
  }

  Future<void> _showEncodingSelector(Book book) async {
    final db = ref.read(appDatabaseProvider);
    final l10n = context.l10n;
    final current = book.forcedEncoding ?? 'auto';
    final picked = await showInkOptionSheet<String>(
      context: context,
      title: l10n.selectEncodingTitle,
      selectedValue: current,
      options: [
        InkOptionItem(value: 'auto', label: l10n.encodingAuto),
        const InkOptionItem(value: 'UTF-8', label: 'UTF-8'),
        InkOptionItem(value: 'GB18030', label: l10n.encodingGb18030),
        InkOptionItem(value: 'Big5', label: l10n.encodingBig5),
        const InkOptionItem(value: 'UTF-16LE', label: 'UTF-16 LE'),
        const InkOptionItem(value: 'UTF-16BE', label: 'UTF-16 BE'),
      ],
    );
    if (picked == null || !mounted) return;
    if (picked == 'auto') {
      await db.updateBookMeta(book.id, clearForcedEncoding: true);
    } else {
      await db.updateBookMeta(book.id, forcedEncoding: picked);
    }
    final fresh = await db.findBookById(book.id);
    if (!mounted || fresh == null) return;
    await _loadToc(fresh);
    if (!mounted || _lastTocFingerprint != _tocFingerprint(fresh)) return;
    if (_chapters.isNotEmpty) {
      final safeIdx = fresh.currentChapterIndex.clamp(0, _chapters.length - 1);
      await db.updateBookMeta(
        fresh.id,
        currentChapterTitle: _chapters[safeIdx].title,
      );
    }
    if (!mounted) return;
    _toast(l10n.encodingSwitched(_detectedEncoding ?? picked));
  }

  Future<void> _openFullTocSheet(Book book) async {
    if (_chapters.isEmpty) return;
    final location =
        await showWorkCatalog<({int chapterIndex, int charOffset})>(
          context,
          (sheet) => ReaderCatalogPanel(
            title: book.title,
            author: localizedAuthor(context.l10n, book.author),
            cover: LocalWorkCover(title: book.title, path: book.coverPath),
            chapters: [for (final chapter in _chapters) chapter.title],
            currentChapter: book.currentChapterIndex,
            initialReversed: _tocReversed,
            onOrderChanged: (reversed) => _tocReversed = reversed,
            onChapter: (index) =>
                Navigator.of(sheet)
                    .pop((chapterIndex: _chapters[index].index, charOffset: 0)),
            annotationList: (highlights) => BookAnnotationList(
              contentHash: book.contentHash,
              highlights: highlights,
              onSelected: (mark) => Navigator.of(sheet).pop(mark),
            ),
          ),
        );
    if (location != null && mounted) {
      _openChapter(
        book,
        location.chapterIndex,
        charOffset: location.charOffset,
      );
    }
  }

  Future<void> _removeBook(Book book) async {
    final l10n = context.l10n;
    final choice = await showInkOptionSheet<String>(
      context: context,
      title: l10n.removeBookTitleSingle(book.title),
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
      await ref.read(appDatabaseProvider).archiveBooksByIds([book.id]);
    } else if (choice == 'permanent') {
      await ref.read(importServiceProvider).permanentlyDeleteBooks([book.id]);
    }
    if (mounted) context.pop();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final l10n = context.l10n;
    final books = ref.watch(bookHistoryStreamProvider);
    final book = books.valueOrNull
        ?.where((b) => b.id == widget.bookId)
        .firstOrNull;
    final shelves =
        ref.watch(bookShelvesStreamProvider).valueOrNull ?? const <Shelf>[];
    final db = ref.watch(appDatabaseProvider);

    if (book == null) {
      return Scaffold(
        backgroundColor: tokens.canvasBg,
        appBar: AppBar(title: Text(l10n.bookDetailsTitle)),
        body: Center(
          child: books.when(
            loading: () => const CircularProgressIndicator(),
            error: (error, _) => Text(localizeError(l10n, error)),
            data: (_) => Text(l10n.notFoundBook),
          ),
        ),
      );
    }

    if (_lastTocFingerprint != _tocFingerprint(book)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _loadToc(book);
      });
    }

    final effectiveShelfId = AppDatabase.resolveEffectiveShelfId(
      book.shelfId,
      shelves,
    );
    final matchedShelf = shelves
        .where((s) => s.id == effectiveShelfId)
        .firstOrNull;
    final shelfName = localizedShelfName(l10n, matchedShelf, isComic: false);
    final isFinished = isBookFinished(book);

    final pct = (book.progressRatio * 100).toStringAsFixed(1);
    final mins = (book.readingTimeSec / 60).floor();
    final isTxt = book.format.toUpperCase() == 'TXT';

    final ruleDisplay =
        _matchedRuleName ??
        (_forcedRuleUnmatched && _forcedRuleRawName != null
            ? l10n.ruleUnmatchedTag(_forcedRuleRawName!)
            : l10n.smartAutoDetect);
    final encodingDisplay =
        book.forcedEncoding ?? _detectedEncoding ?? l10n.encodingAuto;

    return Scaffold(
      backgroundColor: tokens.canvasBg,
      appBar: AppBar(
        title: Text(l10n.bookDetailsTitle),
        backgroundColor: tokens.canvasBg,
        actions: [
          IconButton(
            tooltip: l10n.editMetadata,
            icon: const InkIconWidget(InkIcon.note),
            onPressed: () => _showEditMetaDialog(context, db, book, shelves),
          ),
        ],
      ),
      body: ResponsiveConstrainedBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 30),
          children: [
            DetailReadingActions(
              identity: WorkIdentity(
                cover: LocalWorkCover(title: book.title, path: book.coverPath),
                title: book.title,
                author: localizedAuthor(l10n, book.author),
                metadata: [
                  book.format,
                  shelfName,
                  isFinished ? l10n.shelfGroupFinished : l10n.shelfGroupReading,
                ],
              ),
              actions: [
                OutlinedButton(
                  child: Text(l10n.moveShelf),
                  onPressed: () async {
                    final target = await showMoveToShelfDialog(
                      context: context,
                      db: db,
                      mediaKind: 'book',
                      shelves: shelves,
                      currentShelfId: effectiveShelfId,
                      itemTitle: book.title,
                    );
                    if (target != null) {
                      await db.updateBookMeta(book.id, shelfId: target);
                      _toast(l10n.movedShelfSuccess);
                    }
                  },
                ),
                OutlinedButton(
                  child: Text(
                    book.isPinned ? l10n.unpinFromShelf : l10n.pinToShelf,
                  ),
                  onPressed: () =>
                      db.updateBookMeta(book.id, isPinned: !book.isPinned),
                ),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.accentWarm,
                    side: BorderSide(color: tokens.accentWarm),
                  ),
                  child: Text(l10n.removeBooks),
                  onPressed: () => _removeBook(book),
                ),
              ],
              readLabel: l10n.continueReading,
              onRead: () {
                if (widget.fromReader) {
                  context.pop();
                } else {
                  context.push('/reader/book/${book.id}');
                }
              },
              catalogLabel: l10n.tocChaptersCount(_chapters.length),
              onCatalog: _chapters.isEmpty || _loadingToc
                  ? null
                  : () => _openFullTocSheet(book),
            ),
            if (_loadingToc)
              const LinearProgressIndicator()
            else if (_chapters.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(l10n.noTocFound),
              ),
            const SizedBox(height: 18),
            FloatingCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    localizedChapterTitle(l10n, book.currentChapterTitle),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: 10),
                  LinearProgressIndicator(
                    value: book.progressRatio.clamp(0, 1),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '${l10n.readProgressShort(pct)} · ${l10n.readingMinutesShort(mins)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            if (isTxt) ...[
              const Divider(height: 28),
              Text(
                l10n.txtRuleEncodingMeta(ruleDisplay, encodingDisplay),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  InkPillChip(
                    label: l10n.switchTocRule,
                    onTap: () => _showTocRuleSelector(book),
                  ),
                  InkPillChip(
                    label: l10n.switchEncoding,
                    onTap: () => _showEncodingSelector(book),
                  ),
                  InkPillChip(
                    label: l10n.manageRuleLibrary,
                    onTap: () async {
                      await context.push('/mine/toc-rules');
                      if (!mounted) return;
                      final fresh = await db.findBookById(book.id);
                      if (mounted && fresh != null) {
                        await _loadToc(fresh, refresh: true);
                      }
                    },
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _showEditMetaDialog(
    BuildContext context,
    AppDatabase db,
    Book book,
    List<Shelf> shelves,
  ) async {
    final l10n = context.l10n;
    final titleCtrl = TextEditingController(text: book.title);
    final authorCtrl = TextEditingController(text: book.author);
    final newShelfCtrl = TextEditingController();
    int selectedShelfId = AppDatabase.resolveEffectiveShelfId(
      book.shelfId,
      shelves,
    );
    String selectedStatus = isBookFinished(book) ? '已读完' : '在读';

    final result =
        await showInkModal<
          ({
            String title,
            String author,
            int shelfId,
            String newShelfName,
            String status,
          })
        >(
          context: context,
          title: l10n.editMetadata,
          disposables: [titleCtrl, authorCtrl, newShelfCtrl],
          builder: (ctx) => StatefulBuilder(
            builder: (ctx, setModalState) {
              final muted = InkBoxTokens.of(ctx).inkMuted;
              final ctxL10n = ctx.l10n;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkTextField(
                    controller: titleCtrl,
                    label: ctxL10n.bookTitleLabel,
                  ),
                  const SizedBox(height: 10),
                  InkTextField(
                    controller: authorCtrl,
                    label: ctxL10n.authorLabel,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    ctxL10n.shelfBelongsTo,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: shelves.map((s) {
                      return InkPillChip(
                        label: localizedShelfName(ctxL10n, s, isComic: false),
                        leadingIcon: InkIcon.bookshelf,
                        selected:
                            selectedShelfId == s.id &&
                            newShelfCtrl.text.trim().isEmpty,
                        onTap: () => setModalState(() {
                          selectedShelfId = s.id;
                          newShelfCtrl.clear();
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  InkTextField(
                    controller: newShelfCtrl,
                    label: ctxL10n.orCreateShelf,
                    hintText: ctxL10n.shelfExampleBook,
                    onChanged: (_) => setModalState(() {}),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    ctxL10n.readingStatusLabel,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    children:
                        [
                          ('在读', ctxL10n.shelfGroupReading),
                          ('已读完', ctxL10n.shelfGroupFinished),
                        ].map((pair) {
                          return InkPillChip(
                            label: pair.$2,
                            selected: selectedStatus == pair.$1,
                            onTap: () =>
                                setModalState(() => selectedStatus = pair.$1),
                          );
                        }).toList(),
                  ),
                ],
              );
            },
          ),
          actionsBuilder: (ctx) => [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text(ctx.l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop((
                title: titleCtrl.text.trim(),
                author: authorCtrl.text.trim(),
                shelfId: selectedShelfId,
                newShelfName: newShelfCtrl.text.trim(),
                status: selectedStatus,
              )),
              child: Text(ctx.l10n.save),
            ),
          ],
        );

    if (result == null) return;
    int finalShelfId = result.shelfId;
    if (result.newShelfName.isNotEmpty) {
      final created = await db.createShelf(result.newShelfName, 'book');
      if (created != null) {
        finalShelfId = created.id;
      } else {
        final all = await db.getShelves('book');
        final match = all
            .where((s) => s.name == result.newShelfName)
            .firstOrNull;
        if (match != null) finalShelfId = match.id;
      }
    }
    double? nextProgress;
    if (result.status == '已读完') {
      nextProgress = 1.0;
    } else if (book.progressRatio >= 0.99) {
      nextProgress =
          (book.currentChapterIndex == 0 && book.currentCharOffset == 0)
          ? 0.0
          : (_chapters.isNotEmpty
                ? (book.currentChapterIndex / _chapters.length).clamp(0.0, 0.98)
                : 0.0);
    }
    await db.updateBookMeta(
      book.id,
      title: result.title.isEmpty ? book.title : result.title,
      author: result.author.isEmpty ? book.author : result.author,
      shelfId: finalShelfId,
      shelfGroup: result.status,
      progressRatio: nextProgress,
    );
  }
}

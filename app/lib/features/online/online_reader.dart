import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../data/db/app_database.dart';
import '../../data/ffi/rust_core_bridge.dart';
import '../../core/widgets/ink_wash.dart';
import '../book_reader/book_paginator.dart';
import '../book_reader/book_reader_page.dart';
import '../book_reader/reader_data.dart';
import 'online_detail.dart';
import 'online_library.dart';
import 'online_cached_cover.dart';
import 'online_chapter_status.dart';
import 'source_engine.dart';
import 'source_site_actions.dart';

class OnlineReaderPage extends ConsumerStatefulWidget {
  const OnlineReaderPage({
    super.key,
    required this.workId,
    this.chapter,
    this.charOffset,
  });
  final int workId;
  final int? chapter;
  final int? charOffset;

  @override
  ConsumerState<OnlineReaderPage> createState() => _OnlineReaderPageState();
}

class _OnlineReaderPageState extends ConsumerState<OnlineReaderPage> {
  late final _session = OnlineReaderSession(
    ref.read(onlineLibraryProvider),
    widget.workId,
  );

  Future<void> _refresh(
    BuildContext context,
    Future<void> Function() request,
    Future<void> Function() reload,
  ) async {
    try {
      await request();
      if (context.mounted) await reload();
    } catch (error) {
      if (!context.mounted) return;
      final source = _session._currentSource;
      if (error is SourceVerificationRequired && source != null) {
        await showSourceVerificationDialog(
          context,
          source: source,
          verification: error,
          retry: () => unawaited(_refresh(context, request, reload)),
        );
        return;
      }
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(localizeError(context.l10n, error))),
      );
    }
  }

  @override
  Widget build(BuildContext context) => BookReaderPage(
    bookId: widget.workId,
    initialChapterIndex: widget.chapter,
    initialCharOffset: widget.charOffset,
    data: _session,
    shelfAction: _ShelfAction(workId: widget.workId),
    headerBookActions: (menuContext) {
      final l10n = menuContext.l10n;
      return [
        ReaderBookAction(
          label: l10n.readerRefreshChapter,
          icon: InkIcon.refresh,
          onSelected: (context, chapterIndex, reload) => _refresh(
            context,
            () => _session.refreshChapter(chapterIndex),
            () => reload(reloadChapter: true),
          ),
        ),
        ReaderBookAction(
          label: l10n.readerRefreshCatalog,
          icon: InkIcon.toc,
          onSelected: (context, _, reload) => _refresh(
            context,
            _session.refreshCatalog,
            () => reload(reloadToc: true),
          ),
        ),
        ReaderBookAction(
          label: l10n.sourceWebsiteLogin,
          icon: InkIcon.user,
          onSelected: (ctx, chapterIndex, reload) async {
            final library = ref.read(onlineLibraryProvider);
            final source = await _session.resolveSource();
            if (!ctx.mounted) return;
            final changed = await openSourceLoginAction(
              ctx,
              source,
              library: library,
            );
            if (changed && ctx.mounted) {
              await _refresh(
                ctx,
                () async {
                  await _session.refreshCatalog();
                  await _session.refreshChapter(chapterIndex);
                },
                () => reload(reloadToc: true),
              );
            }
          },
        ),
        ReaderBookAction(
          label: l10n.onlineSwitch,
          icon: InkIcon.online,
          onSelected: (ctx, _, reload) async {
            final library = ref.read(onlineLibraryProvider);
            final work = await library.workById(widget.workId);
            if (!ctx.mounted) return;
            final switched = await switchOnlineWorkSourceInteractive(
              ctx,
              library,
              work,
            );
            if (switched && ctx.mounted) {
              await reload(reloadToc: true);
            }
          },
        ),
        ReaderBookAction(
          label: l10n.bookDetailsTitle,
          icon: InkIcon.info,
          onSelected: (ctx, _, _) {
            if (ctx.canPop() &&
                GoRouterState.of(ctx).extra == 'online-detail') {
              ctx.pop();
            } else {
              ctx.pushReplacement('/online/book/${widget.workId}');
            }
          },
        ),
      ];
    },
    catalogChapterEnabled: (index) => !_session._readable[index].locked,
    catalogChapterTrailing: (index) {
      final chapter = _session._readable[index];
      return OnlineChapterStatus(
        chapter: chapter,
        cached: _session._cached.contains(chapter.id),
      );
    },
    catalogCover: Builder(
      builder: (_) {
        final book = _session._coverBook;
        if (book == null) return const SizedBox.shrink();
        return OnlineCachedCover(
          source: _session._source,
          url: book.cover,
          placeholder: InkThreadCover(title: book.title),
        );
      },
    ),
    sourceErrorActions: (error, retry) => error is SourceVerificationRequired
        ? SourceFailureActions(
            source: _session._source,
            error: error,
            retry: retry,
          )
        : null,
    onSourceError: (error, retry) {
      if (error is SourceVerificationRequired) {
        showSourceVerificationDialog(
          context,
          source: _session._source,
          verification: error,
          retry: retry,
        );
      }
    },
  );
}

class _ShelfAction extends ConsumerStatefulWidget {
  const _ShelfAction({required this.workId});
  final int workId;

  @override
  ConsumerState<_ShelfAction> createState() => _ShelfActionState();
}

class _ShelfActionState extends ConsumerState<_ShelfAction> {
  bool _saving = false;

  Future<void> _setOnShelf(bool value) async {
    setState(() => _saving = true);
    try {
      await ref.read(onlineLibraryProvider).setOnShelf(widget.workId, value);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(localizeError(context.l10n, error))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final onShelf = ref.watch(
      onlineShelfProvider.select(
        (shelf) =>
            shelf.valueOrNull?.any((entry) => entry.work.id == widget.workId),
      ),
    );
    if (onShelf == null) return const SizedBox.shrink();
    return Semantics(
      toggled: onShelf,
      child: IconButton(
        tooltip: onShelf ? context.l10n.onlineRemove : context.l10n.onlineAdd,
        icon: Icon(
          onShelf ? Icons.library_books : Icons.library_add_outlined,
          size: 20,
        ),
        onPressed: _saving ? null : () => _setOnShelf(!onShelf),
      ),
    );
  }
}

class OnlineReaderSession implements ReaderData {
  OnlineReaderSession(this.library, this.id);
  final OnlineLibrary library;
  final int id;
  final _cancel = SearchCancellation();
  final _cached = <String>{};
  late OnlineEdition _edition;
  late OnlineSource _source;
  OnlineEdition? _currentEdition;
  OnlineSource? _currentSource;
  List<SourceChapter> _readable = const [];
  String _sourceName = '';
  SourceBook? _coverBook;
  int? _activeIndex;
  SearchCancellation? _ahead;

  Future<OnlineSource> resolveSource() async {
    if (_currentSource case final source?) return source;
    final work = await library.workById(id);
    final edition = await library.editionById(work.currentEdition!);
    final source = await library.sourceById(edition.sourceId);
    _currentEdition = edition;
    _currentSource = source;
    return source;
  }

  Future<void> refreshCatalog() async {
    final work = await library.workById(id);
    final edition = await library.editionById(work.currentEdition!);
    final source = await library.sourceById(edition.sourceId);
    await library.catalog(edition, source, _cancel, refresh: true);
  }

  Future<void> refreshChapter(int chapterIndex) async {
    if (chapterIndex < 0 || chapterIndex >= _readable.length) return;
    final edition = _currentEdition;
    final source = _currentSource;
    if (edition == null || source == null) return;
    final chapters = _readable;
    await library.chapter(
      edition,
      source,
      chapters,
      chapterIndex,
      _cancel,
      refresh: true,
    );
    if (_currentEdition?.id == edition.id &&
        _currentSource?.revision == source.revision) {
      _cached.add(chapters[chapterIndex].id);
    }
  }

  @override
  String get sourceName => _sourceName;
  @override
  int get cachedCount => _cached.length;

  @override
  Future<({Book book, LoadedTocResult toc})> initialize() async {
    final work = await library.workById(id);
    _edition = await library.editionById(work.currentEdition!);
    _source = await library.sourceById(_edition.sourceId);
    _currentEdition = _edition;
    _currentSource = _source;
    _sourceName = _source.name;
    final catalog = await library.catalog(_edition, _source, _cancel);
    _coverBook = library.editionBook(await library.editionById(_edition.id));
    _readable = catalog.where((chapter) => !chapter.volume).toList();
    if (_readable.isEmpty) {
      throw const SourceException(SourceErrorKind.invalid, 'Empty catalog');
    }
    _cached
      ..clear()
      ..addAll(await library.cachedChapters(_edition, _source));
    final chapter = _readable.indexWhere(
      (chapter) => chapter.id == work.chapterId,
    );
    final first = _readable.indexWhere((chapter) => !chapter.locked);
    final index = chapter >= 0 ? chapter : (first >= 0 ? first : 0);
    return (
      book: Book(
        id: id,
        contentHash: readerNamespace(id, _edition.id, _source.revision),
        title: work.title,
        author: work.author,
        format: 'ONLINE',
        filePath: '',
        shelfGroup: '',
        progressRatio: work.progress,
        currentChapterIndex: index,
        currentCharOffset:
            chapter >= 0 && work.locationRevision == _source.revision
            ? work.charOffset
            : 0,
        currentChapterTitle: _readable[index].title,
        readingTimeSec: 0,
        isPinned: false,
        cloudFileSynced: false,
        isArchived: false,
        addedAtMs: 0,
        lastReadAtMs: 0,
      ),
      toc: LoadedTocResult(
        chapters: [
          for (final (index, chapter) in _readable.indexed)
            BookChapterRef(
              index: index,
              title: chapter.title,
              href: chapter.id,
            ),
        ],
      ),
    );
  }

  @override
  Future<LoadedBookChapter> content(
    BookChapterRef chapter, {
    bool prefetch = false,
  }) async {
    final String value;
    if (prefetch) {
      final count = (await library.sourceOptions()).prefetch;
      final active = _activeIndex;
      final ahead =
          active != null &&
          chapter.index > active &&
          chapter.index <= active + count;
      value = await library.backgroundChapter(
        _edition,
        _source,
        _readable,
        chapter.index,
        _cancel,
        cachedOnly: !ahead,
      );
      if (ahead &&
          _activeIndex == active &&
          chapter.index == active + 1 &&
          count > 1 &&
          !_cancel.cancelled) {
        _ahead?.cancel();
        final token = _ahead = SearchCancellation();
        unawaited(_prefetchAhead(active, count, token));
      }
    } else {
      _activate(chapter.index);
      value = await library.chapter(
        _edition,
        _source,
        _readable,
        chapter.index,
        _cancel,
      );
    }
    _cached.add(chapter.href);
    return LoadedBookChapter(
      index: chapter.index,
      title: chapter.title,
      text: value,
    );
  }

  Future<void> _prefetchAhead(
    int index,
    int count,
    SearchCancellation cancel,
  ) async {
    for (
      var next = index + 2;
      next <= index + count && next < _readable.length;
      next++
    ) {
      if (cancel.cancelled) return;
      if (_readable[next].locked) continue;
      try {
        await library.backgroundChapter(
          _edition,
          _source,
          _readable,
          next,
          cancel,
        );
        _cached.add(_readable[next].id);
      } catch (_) {
        // Background prefetch is optional. Opening the chapter can retry normally.
        return;
      }
    }
  }

  void _activate(int index) {
    if (index == _activeIndex) return;
    _ahead?.cancel();
    _activeIndex = index;
  }

  @override
  Future<void> saveProgress(BookChapterRef chapter, int offset, double ratio) {
    // A page turn can promote an already paginated neighbor without calling content().
    _activate(chapter.index);
    return library.saveProgress(
      id,
      _edition.id,
      _source,
      _readable[chapter.index],
      chapter.index,
      offset,
      ratio,
    );
  }

  @override
  void dispose() {
    _ahead?.cancel();
    _cancel.cancel();
  }
}

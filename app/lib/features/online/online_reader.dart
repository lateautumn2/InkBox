import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/db/app_database.dart';
import '../../data/ffi/rust_core_bridge.dart';
import '../book_reader/book_paginator.dart';
import '../book_reader/book_reader_page.dart';
import '../book_reader/reader_data.dart';
import 'online_library.dart';
import 'source_engine.dart';

class OnlineReaderPage extends ConsumerStatefulWidget {
  const OnlineReaderPage({super.key, required this.workId, this.chapter});
  final int workId;
  final int? chapter;

  @override
  ConsumerState<OnlineReaderPage> createState() => _OnlineReaderPageState();
}

class _OnlineReaderPageState extends ConsumerState<OnlineReaderPage> {
  late final _session = OnlineReaderSession(
    ref.read(onlineLibraryProvider),
    widget.workId,
  );

  @override
  Widget build(BuildContext context) => BookReaderPage(
    bookId: widget.workId,
    initialChapterIndex: widget.chapter,
    data: _session,
  );
}

class OnlineReaderSession implements ReaderData {
  OnlineReaderSession(this.library, this.id);
  final OnlineLibrary library;
  final int id;
  final _cancel = SearchCancellation();
  final _cached = <String>{};
  late OnlineEdition _edition;
  late OnlineSource _source;
  List<SourceChapter> _readable = const [];
  String _sourceName = '';

  @override
  String get sourceName => _sourceName;
  @override
  int get cachedCount => _cached.length;

  @override
  Future<({Book book, LoadedTocResult toc})> initialize() async {
    final work = await library.workById(id);
    _edition = await library.editionById(work.currentEdition!);
    _source = await library.sourceById(_edition.sourceId);
    _sourceName = _source.name;
    final catalog = await library.catalog(_edition, _source, _cancel);
    _readable = catalog.where((chapter) => !chapter.volume).toList();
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
    final value = await library.chapter(
      _edition,
      _source,
      _readable,
      chapter.index,
      _cancel,
      prefetch: prefetch,
    );
    _cached.add(chapter.href);
    return LoadedBookChapter(
      index: chapter.index,
      title: chapter.title,
      text: value,
    );
  }

  @override
  Future<void> saveProgress(BookChapterRef chapter, int offset, double ratio) =>
      library.saveProgress(
        id,
        _edition.id,
        _source,
        _readable[chapter.index],
        chapter.index,
        offset,
        ratio,
      );

  @override
  void dispose() => _cancel.cancel();
}

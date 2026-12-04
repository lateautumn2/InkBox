import '../../data/db/app_database.dart';
import '../../data/ffi/rust_core_bridge.dart';
import 'book_paginator.dart';

/// Supplies an online reader session to the same page layout used by local books.
abstract class ReaderData {
  Future<({Book book, LoadedTocResult toc})> initialize();
  Future<LoadedBookChapter> content(
    BookChapterRef chapter, {
    bool prefetch = false,
  });
  Future<void> saveProgress(BookChapterRef chapter, int offset, double ratio);
  String get sourceName;
  int get cachedCount;
  void dispose();
}

/// Keeping an old numeric chapter index after refresh can open the wrong
/// chapter when a table of contents changes or a new edition is selected.
({int chapter, int offset}) resolveOnlineReloadPosition({
  required bool sameEdition,
  required String? previousChapterId,
  required int previousOffset,
  required List<BookChapterRef> newChapters,
  required int savedChapterIndex,
  required int savedOffset,
}) {
  if (sameEdition &&
      previousChapterId != null &&
      previousChapterId.isNotEmpty) {
    final index = newChapters.indexWhere(
      (chapter) => chapter.href == previousChapterId,
    );
    if (index >= 0) return (chapter: index, offset: previousOffset);
  }
  return (chapter: savedChapterIndex, offset: savedOffset);
}

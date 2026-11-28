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

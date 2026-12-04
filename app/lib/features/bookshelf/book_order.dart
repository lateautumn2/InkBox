import '../../data/db/app_database.dart';

enum BookShelfSort { lastRead, addedAt, title, progress }

/// The current shelf's most recently read book gets the first slot in the
/// default view. Pinning still controls the order of the remaining books.
List<Book> orderShelfBooks(
  Iterable<Book> books,
  BookShelfSort sort, {
  Map<String, int> readingTimes = const {},
}) {
  final ordered = books.toList();
  int readAt(Book book) {
    final recorded = readingTimes[book.contentHash];
    if (recorded != null && recorded > 0) return recorded;
    // Older backups may have a reading position but not a sync row. The
    // import date alone is not evidence that the book was opened.
    if (book.lastReadAtMs > book.addedAtMs &&
        (book.currentChapterIndex > 0 ||
            book.currentCharOffset > 0 ||
            book.readingTimeSec > 0)) {
      return book.lastReadAtMs;
    }
    return 0;
  }

  final scores = sort == BookShelfSort.lastRead
      ? {for (final book in ordered) book.id: readAt(book)}
      : const <int, int>{};
  int recentOrder(Book a, Book b) {
    final date = scores[b.id]!.compareTo(scores[a.id]!);
    return date != 0 ? date : b.id.compareTo(a.id);
  }

  Book? latest;
  if (sort == BookShelfSort.lastRead) {
    for (final book in ordered) {
      if (scores[book.id]! > 0 &&
          (latest == null || recentOrder(book, latest) < 0)) {
        latest = book;
      }
    }
  }
  final firstId = latest?.id;
  ordered.sort((a, b) {
    if (a.id == b.id) return 0;
    if (a.id == firstId || b.id == firstId) return a.id == firstId ? -1 : 1;
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;

    final order = switch (sort) {
      BookShelfSort.lastRead => scores[b.id]!.compareTo(scores[a.id]!),
      BookShelfSort.addedAt => b.addedAtMs.compareTo(a.addedAtMs),
      BookShelfSort.title => a.title.compareTo(b.title),
      BookShelfSort.progress => b.progressRatio.compareTo(a.progressRatio),
    };
    if (order != 0) return order;
    final added = b.addedAtMs.compareTo(a.addedAtMs);
    return added != 0 ? added : b.id.compareTo(a.id);
  });
  return ordered;
}

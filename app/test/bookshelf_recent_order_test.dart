import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/bookshelf/book_order.dart';

Book _book(
  int id, {
  bool pinned = false,
  int added = 100,
  int lastRead = 100,
  int offset = 0,
}) => Book(
  id: id,
  title: 'Book $id',
  contentHash: 'hash-$id',
  author: 'Author',
  format: 'TXT',
  filePath: 'test.txt',
  shelfGroup: '在读',
  progressRatio: 0,
  currentChapterIndex: 0,
  currentCharOffset: offset,
  currentChapterTitle: '',
  readingTimeSec: 0,
  isPinned: pinned,
  cloudFileSynced: false,
  isArchived: false,
  addedAtMs: added,
  lastReadAtMs: lastRead,
);

List<int> _ids(List<Book> books) => books.map((book) => book.id).toList();

void main() {
  test('latest actual checkpoint beats a pinned book and a fresh import', () {
    final books = [
      _book(1, pinned: true),
      _book(2),
      _book(3, added: 900, lastRead: 900),
      _book(4, lastRead: 250, offset: 15),
    ];
    expect(
      _ids(
        orderShelfBooks(
          books,
          BookShelfSort.lastRead,
          readingTimes: {'hash-2': 500},
        ),
      ),
      [2, 1, 4, 3],
    );
    expect(_ids(orderShelfBooks(books, BookShelfSort.addedAt)), [1, 3, 4, 2]);
  });

  test('without checkpoints, pins and import date still determine order', () {
    final books = [
      _book(1, pinned: true),
      _book(2, added: 200, lastRead: 200),
      _book(3, added: 300, lastRead: 300),
    ];
    expect(_ids(orderShelfBooks(books, BookShelfSort.lastRead)), [1, 3, 2]);
  });

  test(
    'only the current shelf can promote a book; timestamp ties are stable',
    () {
      final books = [_book(1), _book(2), _book(3)];
      final result = orderShelfBooks(
        books.where((book) => book.id != 3),
        BookShelfSort.lastRead,
        readingTimes: {'hash-1': 500, 'hash-2': 500, 'hash-3': 900},
      );
      expect(_ids(result), [2, 1]);
    },
  );

  test(
    'a first-page checkpoint counts, archive restore does not rewrite it',
    () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final id = await db.upsertBook(
        BooksCompanion.insert(
          contentHash: 'local-test',
          title: 'Test',
          format: 'TXT',
          filePath: 'test.txt',
          addedAtMs: 1,
          lastReadAtMs: 0,
        ),
      );
      expect(await db.watchBookReadingTimes().first, isEmpty);

      await db.updateBookProgress(
        id: id,
        chapterIndex: 0,
        charOffset: 0,
        chapterTitle: '1',
        progressRatio: 0,
      );
      final before = (await db.findBookById(id))!.lastReadAtMs;
      expect(before, greaterThan(0));
      expect(await db.watchBookReadingTimes().first, {'local-test': before});

      await db.archiveBooksByIds([id]);
      await db.restoreBookToShelf(id);
      expect((await db.findBookById(id))!.lastReadAtMs, before);
      expect(await db.watchBookReadingTimes().first, {'local-test': before});
    },
  );
}

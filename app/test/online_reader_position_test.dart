import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/ffi/rust_core_bridge.dart';
import 'package:inkbox/features/book_reader/reader_data.dart';

void main() {
  const chapters = [
    BookChapterRef(index: 0, title: 'Inserted', href: 'inserted'),
    BookChapterRef(index: 1, title: 'First', href: 'first'),
    BookChapterRef(index: 2, title: 'Previous', href: 'previous'),
  ];

  test('catalog refresh restores the same chapter by ID after insertions', () {
    expect(
      resolveOnlineReloadPosition(
        sameEdition: true,
        previousChapterId: 'previous',
        previousOffset: 180,
        newChapters: chapters,
        savedChapterIndex: 0,
        savedOffset: 0,
      ),
      (chapter: 2, offset: 180),
    );
  });

  test(
    'removed chapters and switched editions use the aligned saved position',
    () {
      for (final (same, previous) in [(true, 'absent'), (false, 'previous')]) {
        expect(
          resolveOnlineReloadPosition(
            sameEdition: same,
            previousChapterId: previous,
            previousOffset: 180,
            newChapters: chapters,
            savedChapterIndex: 1,
            savedOffset: 0,
          ),
          (chapter: 1, offset: 0),
        );
      }
    },
  );
}

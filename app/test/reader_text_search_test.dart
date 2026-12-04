import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/data/ffi/rust_core_bridge.dart';
import 'package:inkbox/features/book_reader/book_paginator.dart';
import 'package:inkbox/features/book_reader/book_reader_settings.dart';
import 'package:inkbox/features/book_reader/reader_text_search.dart';

void main() {
  final nativeLibrary = Platform.environment['INKBOX_TEST_CORE'];
  test(
    'a real EPUB spine is searchable with the native reader and exact anchors',
    () async {
      final rust = RustCoreBridge.tryOpen(explicitLibraryPath: nativeLibrary!);
      expect(
        rust,
        isNotNull,
        reason: 'INKBOX_TEST_CORE must point to a built library',
      );
      final dir = Directory.systemTemp.createTempSync('inkbox-search-epub-');
      addTearDown(() => dir.deleteSync(recursive: true));
      final epub = File('${dir.path}/fixture.epub');
      final data = {
        'mimetype': 'application/epub+zip',
        'META-INF/container.xml': '<container><rootfiles><rootfile full-path="book.opf"/></rootfiles></container>',
        'book.opf':
            '<package><metadata><title>Fixture</title></metadata>'
            '<manifest><item id="c1" href="c1.xhtml" media-type="application/xhtml+xml"/>'
            '<item id="c2" href="c2.xhtml" media-type="application/xhtml+xml"/></manifest>'
            '<spine><itemref idref="c1"/><itemref idref="c2"/></spine></package>',
        'c1.xhtml':
            '<html><head><title>First</title></head><body><p>Opening.'
            '<img src="images/illustration.png"/></p>'
            '<aside><p>Original footnote.</p></aside></body></html>',
        'c2.xhtml': '<html><head><title>Second</title></head><body><p>🌙 这里有墨匣锚点。</p></body></html>',
      };
      final archive = Archive();
      for (final entry in data.entries) {
        final bytes = utf8.encode(entry.value);
        archive.addFile(ArchiveFile(entry.key, bytes.length, bytes));
      }
      final image = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/X2sAAAAASUVORK5CYII=',
      );
      archive.addFile(
        ArchiveFile('images/illustration.png', image.length, image),
      );
      epub.writeAsBytesSync(ZipEncoder().encode(archive));
      final db = AppDatabase.inMemory();
      addTearDown(db.close);
      final id = await db.upsertBook(
        BooksCompanion.insert(
          title: 'Fixture',
          format: 'EPUB',
          contentHash: 'test-epub',
          filePath: epub.path,
          addedAtMs: 0,
          lastReadAtMs: 0,
        ),
      );
      final book = (await db.findBookById(id))!;
      final loader = BookContentLoader(rustCore: rust);
      final chapters = await loader.loadChapterList(book);
      expect(chapters, hasLength(2));
      final extras = await loader.loadChapterContent(
        book,
        chapters.first,
        const BookReaderSettings(),
        requireReadable: true,
      );
      expect(extras.inlineImageHrefs, ['images/illustration.png']);
      expect(extras.footnotes, ['Original footnote.']);
      expect(extras.text.trim(), 'Opening.');
      expect(
        rust!.readEpubResourceBytes(epub.path, extras.inlineImageHrefs.single),
        orderedEquals(image),
      );
      Future<String> load(int index) async {
        final chapter = await loader.loadChapterContent(
          book,
          chapters[index],
          const BookReaderSettings(),
          requireReadable: true,
        );
        return BookPaginator.formatParagraphs(chapter.text, indent: true);
      }

      final result = (await searchReaderText(
        query: '墨匣锚点',
        chapterCount: chapters.length,
        loadChapter: load,
        isCancelled: () => false,
      ))!;
      final hit = result.hits.single;
      expect(hit.chapter, 1);
      final text = await load(1);
      expect(text.substring(hit.offset, hit.offset + hit.match.length), '墨匣锚点');
    },
    skip: nativeLibrary == null
        ? 'Set INKBOX_TEST_CORE to the built Rust library to verify native EPUB.'
        : false,
  );

  test(
    'searches literally, ignoring case without changing source offsets',
    () async {
      const body = '☀️🌙 第一段\n\n关键词 [Ink] 结尾';
      final result = (await searchReaderText(
        query: ' [ink] ',
        chapterCount: 2,
        loadChapter: (chapter) async =>
            chapter == 0 ? 'ink without brackets' : body,
        isCancelled: () => false,
      ))!;
      expect(result.hits, hasLength(1));
      final hit = result.hits.single;
      expect(hit.chapter, 1);
      expect(hit.offset, body.indexOf('[Ink]'));
      expect(hit.match, '[Ink]');
      expect(hit.before, contains('关键词'));
      expect(hit.after, contains('结尾'));
    },
  );

  test('an unavailable chapter does not discard other results', () async {
    final result = (await searchReaderText(
      query: 'needle',
      chapterCount: 3,
      loadChapter: (chapter) async => switch (chapter) {
        0 => throw StateError('unreadable'),
        1 => 'needle needle',
        _ => 'later needle',
      },
      isCancelled: () => false,
      maxResults: 2,
    ))!;
    expect(result.unreadableChapters, 1);
    expect(result.truncated, isTrue);
    expect(result.hits.map((item) => item.chapter), [1, 1]);
  });

  test(
    'cancellation during a chapter discards stale matches and stops I/O',
    () async {
      final started = Completer<void>();
      final pending = Completer<String>();
      final requests = <int>[];
      var cancelled = false;
      final future = searchReaderText(
        query: 'needle',
        chapterCount: 3,
        loadChapter: (chapter) {
          requests.add(chapter);
          started.complete();
          return pending.future;
        },
        isCancelled: () => cancelled,
      );
      await started.future;
      cancelled = true;
      pending.complete('needle');
      expect(await future, isNull);
      expect(requests, [0]);
    },
  );
}

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' as drift;
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/icons/ink_icons.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/navigation/app_router.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/core/widgets/md3_surface.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/data/platform/platform_bridge.dart';
import 'package:inkbox/data/providers/app_providers.dart';
import 'package:inkbox/features/book_reader/book_paginator.dart';
import 'package:inkbox/features/book_reader/book_reader_page.dart';
import 'package:inkbox/features/book_reader/book_reader_settings.dart';
import 'package:inkbox/features/book_reader/bound_book_paper.dart';
import 'package:inkbox/features/book_reader/page_turn_painter.dart';
import 'package:inkbox/features/book_reader/reader_highlight_canvas.dart';
import 'package:inkbox/features/bookshelf/bookshelf_page.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:inkbox/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

class _TestPlatformBridge implements PlatformBridge {
  final StreamController<PlatformEvent> eventCtrl =
      StreamController<PlatformEvent>.broadcast();
  int _uidSeq = 0;
  final List<String> spokenTexts = [];
  String? lastUtteranceId;

  @override
  Stream<PlatformEvent> get events => eventCtrl.stream;
  @override
  Future<List<String>> pickDocuments() async => const [];
  @override
  Future<PickedDocumentsResult> pickDocumentsDetailed() async =>
      const PickedDocumentsResult();
  @override
  Future<PickedDirectory?> pickPersistentDirectory() async => null;
  @override
  Future<List<ScannedTreeFile>> scanPersistentDirectory(String treeUri) async =>
      const [];
  @override
  Future<void> setKeepScreenOn(bool enabled) async {}
  @override
  Future<void> setScreenBrightness(double? brightness) async {}
  @override
  Future<double?> getScreenBrightness() async => 0.55;
  @override
  Future<void> setVolumeKeyPaging(bool enabled) async {}
  @override
  Future<String?> speakText(
    String text, {
    double rate = 1.0,
    double pitch = 1.0,
    String? language,
    String? engine,
    String? voiceName,
  }) async {
    spokenTexts.add(text);
    lastUtteranceId = 'utt_${++_uidSeq}';
    return lastUtteranceId;
  }
  @override
  Future<String?> stageDocumentUri(String uri, {String? fileName}) async =>
      null;
  @override
  Future<void> stopTts() async {}
  @override
  Future<List<TtsEngineOption>> getTtsEngines() async => const [];
  @override
  Future<List<TtsVoiceOption>> getTtsVoices({
    String? engine,
    String? language,
  }) async =>
      const [];
  @override
  Future<void> openSystemTtsSettings() async {}
  @override
  Future<bool> playAudioFile(
    String path, {
    double speed = 1.0,
    String? playbackId,
  }) async =>
      true;
  @override
  Future<void> pauseAudio() async {}
  @override
  Future<void> resumeAudio() async {}
  @override
  Future<void> stopAudio() async {}
  @override
  Future<void> setAudioSpeed(double speed) async {}
  @override
  Future<void> saveSecret(String key, String value) async {}
  @override
  Future<String?> readSecret(String key) async => null;
  @override
  Future<void> deleteSecret(String key) async {}
  @override
  Future<int> getPdfPageCount(String path) async => 0;
  @override
  Future<Uint8List?> renderPdfPage(String path, int pageIndex,
          {double scale = 2.0}) async =>
      null;
}

Future<void> _showReaderMore(WidgetTester tester) async {
  if (find.byTooltip('划线笔记').evaluate().isEmpty) {
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
  }
}

Future<void> _flushRealAsync(WidgetTester tester) async {
  await tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 80)),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
}

Future<void> _waitUntilLoaded(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await _flushRealAsync(tester);
    if (find.byType(CircularProgressIndicator).evaluate().isEmpty) {
      return;
    }
  }
}

Future<int> _insertRealTempNovel(AppDatabase db, Directory tmpDir) async {
  final ch1Paras = List.generate(
    18,
    (i) =>
        '这是第一章第 ${i + 1} 段正文内容，用于在真实文本文件下验证分页引擎、滚动翻页与跨章节顺滑切换能力。夜风掠过青石古道，星光落在窗棂之上。',
  ).join('\r\n\r\n');
  final ch2Paras = List.generate(
    14,
    (i) =>
        '这是第二章第 ${i + 1} 段正文内容，猜疑链与技术爆炸的推演在此展开，每一页都保持精准字符锚点。',
  ).join('\r\n\r\n');
  const ch3Paras = '这是第三章终章正文，全书圆满收尾。';

  final txtFile = File(p.join(tmpDir.path, 'real_novel.txt'))
    ..writeAsStringSync(
      '第一章 启程之夜\r\n$ch1Paras\r\n\r\n第二章 猜疑链与技术爆炸\r\n$ch2Paras\r\n\r\n第三章 终章归途\r\n$ch3Paras',
    );
  final now = DateTime.now().millisecondsSinceEpoch;
  return db.upsertBook(
    BooksCompanion.insert(
      contentHash: 'test_real_novel_hash',
      title: '测试实书',
      author: const drift.Value('测试作者'),
      format: 'TXT',
      filePath: txtFile.path,
      currentChapterTitle: const drift.Value('第一章 启程之夜'),
      addedAtMs: now,
      lastReadAtMs: now,
    ),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'inkbox_app_locale': 'zh'});
  });

  group('Book Page Turn Stage (Simulation / Cover / Slide)', () {
    testWidgets(
        'supports drag, tap-animated, and reverse page turns in all 3 modes',
        (tester) async {
      for (final mode in [
        PageTurnMode.simulation,
        PageTurnMode.cover,
        PageTurnMode.slide,
      ]) {
        var pageIndex = 0;
        final pages = [
          'Chapter 1 - Page 1',
          'Chapter 1 - Page 2',
          'Chapter 2 - Page 1',
        ];
        final ctrl = PageTurnController();

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: InkBoxTheme.light(),
            home: StatefulBuilder(
              builder: (context, setState) {
                return Scaffold(
                  body: PageTurnStage(
                    controller: ctrl,
                    mode: mode,
                    paperColor: BookPaperTheme.parchment.background,
                    currentPage: Center(child: Text(pages[pageIndex])),
                    previousPage: pageIndex > 0
                        ? Center(child: Text(pages[pageIndex - 1]))
                        : null,
                    nextPage: pageIndex + 1 < pages.length
                        ? Center(child: Text(pages[pageIndex + 1]))
                        : null,
                    canTurnPrev: pageIndex > 0,
                    canTurnNext: pageIndex + 1 < pages.length,
                    onTurnNext: () => setState(() => pageIndex++),
                    onTurnPrev: () => setState(() => pageIndex--),
                    onTapNormalized: (nx, ny) {
                      if (nx > 0.66) ctrl.turnNext();
                      if (nx < 0.33) ctrl.turnPrev();
                    },
                  ),
                );
              },
            ),
          ),
        );

        expect(find.text('Chapter 1 - Page 1'), findsOneWidget);

        await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
        await tester.pumpAndSettle();
        expect(pageIndex, 1, reason: 'Drag next failed in $mode');
        expect(find.text('Chapter 1 - Page 2'), findsOneWidget);

        final rect = tester.getRect(find.byType(PageTurnStage));
        await tester.tapAt(Offset(rect.right - 20, rect.center.dy));
        await tester.pumpAndSettle();
        expect(pageIndex, 2, reason: 'Tap next failed in $mode');
        expect(find.text('Chapter 2 - Page 1'), findsOneWidget);

        await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
        await tester.pumpAndSettle();
        expect(pageIndex, 1, reason: 'Drag prev failed in $mode');
        expect(find.text('Chapter 1 - Page 2'), findsOneWidget);
      }
    });
  });

  for (final mode in [PageTurnMode.slide, PageTurnMode.scroll]) {
    testWidgets(
      'body search from the reader in ${mode.name} jumps only when a hit is chosen',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(390, 800);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final tmp = Directory.systemTemp.createTempSync('inkbox_reader_search_');
        final db = AppDatabase.inMemory();
        final bookId = (await tester.runAsync(
          () => _insertRealTempNovel(db, tmp),
        ))!;
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
            rustCoreProvider.overrideWithValue(null),
          ],
        );
        try {
          await container
              .read(bookReaderSettingsProvider.notifier)
              .update(
                (settings) => settings.copyWith(
                  boundBook: false,
                  pageTurnMode: mode,
                ),
              );
          Future<void> openBook() async {
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: const Locale('zh'),
                  localizationsDelegates: kInkBoxLocalizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: InkBoxTheme.light(),
                  home: BookReaderPage(bookId: bookId),
                ),
              ),
            );
            await _waitUntilLoaded(tester);
            await tester.pumpAndSettle();
          }

          await openBook();
          await tester.tapAt(const Offset(195, 400));
          await tester.pumpAndSettle();
          await tester.tap(find.byKey(const ValueKey('reader-header-more-menu')));
          await tester.pumpAndSettle();
          await tester.tap(find.text('搜索正文'));
          await tester.pumpAndSettle();
          const query = '这是第二章第 14 段正文内容';
          await tester.enterText(find.byType(TextField), query);
          await tester.pump();
          await tester.tap(find.byTooltip('搜索'));
          await tester.pumpAndSettle();
          expect(find.text('第二章 猜疑链与技术爆炸'), findsOneWidget);
          final before = await tester.runAsync(() => db.findBookById(bookId));
          expect(before!.currentChapterIndex, 0);
          await tester.tap(find.text('第二章 猜疑链与技术爆炸'));
          await _waitUntilLoaded(tester);
          await tester.pumpAndSettle();
          final after = await tester.runAsync(() => db.findBookById(bookId));
          expect(after!.currentChapterIndex, 1);
          final savedOffset = after.currentCharOffset;
          expect(savedOffset, greaterThan(100));

          await tester.pumpWidget(const SizedBox.shrink());
          await _flushRealAsync(tester);
          tester.view.physicalSize = const Size(480, 730);
          await openBook();
          final reopened = await tester.runAsync(() => db.findBookById(bookId));
          expect(reopened!.currentChapterIndex, 1);
          expect(reopened.currentCharOffset, savedOffset);

          if (mode == PageTurnMode.scroll) {
            final loader = BookContentLoader();
            final toc = await loader.loadChapterList(after);
            final chapter = await loader.loadChapterContent(
              after,
              toc[1],
              const BookReaderSettings(),
            );
            final expected = BookPaginator.formatParagraphs(
              chapter.text,
              indent: true,
            ).indexOf(query);
            expect(expected, greaterThan(100));
            final canvas = tester.state<ReaderHighlightCanvasState>(
              find.byType(ReaderHighlightCanvas).first,
            );
            final hitTop = canvas.scrollOffsetToReveal(expected)!;
            final viewport = tester.state<ScrollableState>(
              find.byType(Scrollable).first,
            ).position;
            expect(hitTop, greaterThanOrEqualTo(viewport.pixels - 1));
            expect(
              hitTop,
              lessThan(viewport.pixels + viewport.viewportDimension),
            );

            final scrolledTo = viewport.maxScrollExtent * 0.37;
            viewport.jumpTo(scrolledTo);
            await tester.pump(const Duration(milliseconds: 400));
            await _flushRealAsync(tester);
            final scrolled = await tester.runAsync(
              () => db.findBookById(bookId),
            );
            final topOffset = canvas.textOffsetAtScrollTop(scrolledTo);
            expect(topOffset, greaterThan(0));
            expect(scrolled!.currentCharOffset, topOffset);

            await tester.pumpWidget(const SizedBox.shrink());
            await _flushRealAsync(tester);
            await openBook();
            final reopenedCanvas = tester.state<ReaderHighlightCanvasState>(
              find.byType(ReaderHighlightCanvas).first,
            );
            final reopenedViewport = tester.state<ScrollableState>(
              find.byType(Scrollable).first,
            ).position;
            expect(
              reopenedViewport.pixels,
              closeTo(reopenedCanvas.scrollOffsetToReveal(topOffset!)!, 1),
            );
          } else {
            final canvases = tester.widgetList<ReaderHighlightCanvas>(
              find.byType(ReaderHighlightCanvas).hitTestable(),
            );
            expect(
              canvases.any(
                (canvas) =>
                    canvas.baseOffset <= savedOffset &&
                    savedOffset < canvas.baseOffset + canvas.text.length,
              ),
              isTrue,
              reason: 'The reopened leaf contains the saved text anchor',
            );
          }
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await _flushRealAsync(tester);
          container.dispose();
          await tester.runAsync(() async {
            await db.close();
            tmp.deleteSync(recursive: true);
          });
        }
      },
    );
  }

  group('BookReaderPage Full Integration (Real Temp Novel)', () {
    for (final (size, scale, fontSize, paragraphSpacing) in [
      (const Size(960, 600), 1.0, 18.0, 12.0),
      (const Size(740, 460), 1.3, 21.0, 17.0),
      (const Size(390, 780), 2.0, 18.0, 15.0),
    ]) {
      testWidgets(
        'Every reading leaf fits its text at ${size.width}dp and ${scale}x',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          final tmp = Directory.systemTemp.createTempSync('inkbox_leaf_fit_');
          final source = List.generate(
            22,
            (i) =>
                '「${i + 1}」松风穿过长廊，灯笼摇曳。河舟载着信札出发，向桥畔驶去……'
                '书上写着“measure twice, cut once”——抄书人以笔记下；紧接着是坐标 31.23°N，'
                '两块石碑间刻着🌙与船帆⛵的记号。',
          ).join('\n\n');
          final formatted = BookPaginator.formatParagraphs(
            source,
            indent: true,
          );
          final file = File(p.join(tmp.path, 'full_lines.txt'))
            ..writeAsStringSync(source);
          final db = AppDatabase.inMemory();
          final bookId = (await tester.runAsync(
            () => db.upsertBook(
              BooksCompanion.insert(
                contentHash: 'leaf-fit',
                title: '江南行记',
                format: 'TXT',
                filePath: file.path,
                addedAtMs: 1,
                lastReadAtMs: 1,
              ),
            ),
          ))!;
          final container = ProviderContainer(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
              rustCoreProvider.overrideWithValue(null),
            ],
          );
          try {
            await container
                .read(bookReaderSettingsProvider.notifier)
                .update(
                  (s) => s.copyWith(
                    boundBook: true,
                    fontSize: fontSize,
                    paragraphSpacing: paragraphSpacing,
                  ),
                );
            await tester.pumpWidget(
              UncontrolledProviderScope(
                container: container,
                child: MaterialApp(
                  locale: const Locale('zh'),
                  localizationsDelegates: kInkBoxLocalizationsDelegates,
                  supportedLocales: AppLocalizations.supportedLocales,
                  theme: InkBoxTheme.light(),
                  builder: (context, child) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(textScaler: TextScaler.linear(scale)),
                    child: child!,
                  ),
                  home: BookReaderPage(bookId: bookId),
                ),
              ),
            );
            await _waitUntilLoaded(tester);
            final stage = find.byType(PageTurnStage);
            final canvases = find.byWidgetPredicate(
              (w) => w is ReaderHighlightCanvas && w.interactive,
            );
            void checkBodyFits(Finder visible, String reason) {
              final richText = find.descendant(
                of: visible,
                matching: find.byType(RichText),
              );
              final paragraph = tester.renderObject<RenderParagraph>(richText);
              expect(
                paragraph.textScaler.scale(fontSize),
                closeTo(fontSize * scale, .01),
              );
              final available =
                  tester.getRect(visible).bottom - tester.getRect(richText).top;
              expect(
                paragraph.getMaxIntrinsicHeight(paragraph.size.width),
                lessThanOrEqualTo(available + .01),
                reason: reason,
              );
            }
            var offset = 0;
            var leafNumber = 0;
            while (true) {
              expect(canvases, findsWidgets);
              for (final leaf in tester.widgetList<ReaderHighlightCanvas>(
                canvases,
              )) {
                leafNumber++;
                checkBodyFits(
                  find.byKey(leaf.key!),
                  'Leaf $leafNumber must show its last line in full',
                );
                expect(leaf.baseOffset, greaterThanOrEqualTo(offset));
                expect(
                  formatted.substring(offset, leaf.baseOffset).trim(),
                  isEmpty,
                );
                offset = leaf.baseOffset + leaf.text.length;
                expect(leaf.text, formatted.substring(leaf.baseOffset, offset));
              }
              if (!tester.widget<PageTurnStage>(stage).effectiveCanTurnNext) {
                break;
              }
              final rect = tester.getRect(stage);
              await tester.tapAt(Offset(rect.right - 20, rect.center.dy));
              if (size.width == 390 && leafNumber == 1) {
                await tester.pump();
                await tester.pump(const Duration(milliseconds: 120));
                final turningPages = find.descendant(
                  of: stage,
                  matching: find.byType(ReaderHighlightCanvas),
                );
                expect(turningPages, findsNWidgets(2));
                for (final face in tester.widgetList<ReaderHighlightCanvas>(
                  turningPages,
                )) {
                  checkBodyFits(
                    find.byWidget(face),
                    'Both pages must keep the last line above the footer during a turn',
                  );
                }
              }
              await tester.pumpAndSettle();
            }
            expect(leafNumber, greaterThanOrEqualTo(6));
            expect(formatted.substring(offset).trim(), isEmpty);
          } finally {
            await tester.pumpWidget(const SizedBox.shrink());
            await _flushRealAsync(tester);
            container.dispose();
            await tester.runAsync(() => db.close());
            if (tmp.existsSync()) tmp.deleteSync(recursive: true);
          }
        },
      );
    }

    testWidgets(
      'Bound tablet spreads turn by two, preserve anchors across rotation and stop at the final leaf',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(900, 560);
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = AppDatabase.inMemory();
        final tmp = Directory.systemTemp.createTempSync(
          'inkbox_reader_spread_',
        );
        final bookId = (await tester.runAsync(
          () => _insertRealTempNovel(db, tmp),
        ))!;
        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
            rustCoreProvider.overrideWithValue(null),
          ],
        );
        await container
            .read(bookReaderSettingsProvider.notifier)
            .update((settings) => settings.copyWith(boundBook: true));
        final stage = find.byType(PageTurnStage);
        final canvases = find.byWidgetPredicate(
          (w) => w is ReaderHighlightCanvas && w.interactive,
        );
        List<ReaderHighlightCanvas> leaves() =>
            tester.widgetList<ReaderHighlightCanvas>(canvases).toList();

        Future<void> open({int? offset}) async {
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: MaterialApp(
                locale: const Locale('zh'),
                localizationsDelegates: kInkBoxLocalizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: InkBoxTheme.light(),
                home: BookReaderPage(
                  key: ValueKey(offset),
                  bookId: bookId,
                  initialChapterIndex: 0,
                  initialCharOffset: offset,
                ),
              ),
            ),
          );
          await _waitUntilLoaded(tester);
          await tester.pumpAndSettle();
        }

        Future<void> tapPage(double fraction) async {
          final rect = tester.getRect(stage);
          await tester.tapAt(
            Offset(rect.left + rect.width * fraction, rect.center.dy),
          );
          await tester.pumpAndSettle();
          await _waitUntilLoaded(tester);
        }

        try {
          await open();
          expect(leaves(), hasLength(2));
          expect(
            tester.getRect(canvases.first).right,
            lessThan(tester.getRect(canvases.last).left),
          );
          final first = leaves();
          expect(first.first.baseOffset, 0);
          expect(first.last.baseOffset, greaterThan(0));
          expect(find.text('测试实书'), findsOneWidget);
          expect(find.text('第一章 启程之夜'), findsOneWidget);
          final openingProgress = tester
              .widget<BoundBookSpread>(find.byType(BoundBookSpread))
              .progress;
          expect(tester.getCenter(find.text('— 一 —')).dx, lessThan(225));
          expect(tester.getCenter(find.text('— 二 —')).dx, greaterThan(675));
          expect(tester.getCenter(find.text('测试实书')).dx, lessThan(450));
          expect(tester.getCenter(find.text('第一章 启程之夜')).dx, greaterThan(450));

          // Start on the right leaf as when returning to an annotation.
          final anchor = first.last.baseOffset + 8;
          await open(offset: anchor);
          expect(leaves().last.baseOffset, first.last.baseOffset);
          final right = tester.getRect(canvases.last);
          await tester.longPressAt(right.topLeft + const Offset(45, 15));
          await tester.pumpAndSettle();
          await tester.tap(find.text('划线'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('保存'));
          await _flushRealAsync(tester);
          await tester.pumpAndSettle();
          final highlights = (await tester.runAsync(
            () => db.getAllAnnotations(),
          ))!;
          final mark = highlights.singleWhere((a) => a.kind == 'highlight');
          final markOffset = ParsedAnnotationLocator.parse(mark.locator)
              .startOffset;
          expect(markOffset, greaterThanOrEqualTo(first.last.baseOffset));
          expect(
            markOffset,
            lessThan(first.last.baseOffset + first.last.text.length),
          );

          // Neither reflow nor rotating back should discard the right-leaf anchor.
          tester.view.physicalSize = const Size(560, 900);
          await tester.pumpAndSettle();
          final portrait = leaves().single;
          expect(portrait.baseOffset, lessThanOrEqualTo(anchor));
          expect(
            portrait.baseOffset + portrait.text.length,
            greaterThan(anchor),
          );
          tester.view.physicalSize = const Size(679, 470);
          await tester.pumpAndSettle();
          expect(leaves(), hasLength(1));
          tester.view.physicalSize = const Size(680, 470);
          await tester.pumpAndSettle();
          expect(leaves(), hasLength(2));
          tester.view.physicalSize = const Size(900, 560);
          await tester.pumpAndSettle();
          expect(leaves().last.baseOffset, first.last.baseOffset);

          await tapPage(.9);
          expect(find.text('— 三 —'), findsOneWidget);
          expect(
            tester
                .widget<BoundBookSpread>(find.byType(BoundBookSpread))
                .progress,
            greaterThan(openingProgress),
          );
          final second = leaves().first;
          expect(
            second.baseOffset,
            greaterThanOrEqualTo(
              first.last.baseOffset + first.last.text.length,
            ),
          );
          await tapPage(.5);
          await _showReaderMore(tester);
          await tester.tap(find.byTooltip('添加书签'));
          await _flushRealAsync(tester);
          await tester.pumpAndSettle();
          final annotated = (await tester.runAsync(
            () => db.getAllAnnotations(),
          ))!;
          final bookmark = annotated.singleWhere((a) => a.kind == 'bookmark');
          expect(
            ParsedAnnotationLocator.parse(bookmark.locator).startOffset,
            second.baseOffset,
          );
          await tester.tap(find.byTooltip('更多'));
          await tester.pumpAndSettle();
          await tapPage(.5);
          await tapPage(.1);
          expect(find.byType(InkBookmarkRibbon), findsNothing);
          expect(
            leaves().map((p) => p.baseOffset),
            first.map((p) => p.baseOffset),
          );
          await tapPage(.9);
          expect(leaves().first.baseOffset, second.baseOffset);
          expect(
            tester.getCenter(find.byType(InkBookmarkRibbon)).dx,
            greaterThan(450),
          );
          await tapPage(.5);
          await _showReaderMore(tester);
          await tester.tap(find.byTooltip('取消书签'));
          await _flushRealAsync(tester);
          await tester.pumpAndSettle();
          expect(find.byType(InkBookmarkRibbon), findsNothing);
          await tester.tap(find.byTooltip('更多'));
          await tester.pumpAndSettle();
          await tapPage(.5);

          for (
            var i = 0;
            i < 20 && tester.widget<PageTurnStage>(stage).effectiveCanTurnNext;
            i++
          ) {
            await tapPage(.9);
          }
          expect(
            tester.widget<PageTurnStage>(stage).effectiveCanTurnNext,
            isFalse,
          );
          expect(leaves().single.text, contains('这是第三章终章正文'));
          expect(leaves().single.baseOffset, 0);
          await tapPage(.1);
          final previous = (await tester.runAsync(
            () => db.findBookById(bookId),
          ))!;
          expect(previous.currentChapterIndex, 1);
          expect(previous.currentCharOffset, leaves().first.baseOffset);
          await tapPage(.9);
          expect(leaves().single.text, contains('这是第三章终章正文'));
          final saved = (await tester.runAsync(() => db.findBookById(bookId)))!;
          expect(saved.currentChapterIndex, 2);
          expect(saved.progressRatio, 1);

          final settings = container.read(bookReaderSettingsProvider.notifier);
          await settings.update(
            (s) => s.copyWith(pageLayoutMode: BookPageLayoutMode.single),
          );
          await tester.pumpAndSettle();
          expect(find.byType(BoundBookSpread), findsNothing);
          expect(leaves().single.text, contains('这是第三章终章正文'));
          tester.view.physicalSize = const Size(600, 750);
          await settings.update(
            (s) => s.copyWith(pageLayoutMode: BookPageLayoutMode.dual),
          );
          await tester.pumpAndSettle();
          expect(find.byType(BoundBookSpread), findsOneWidget);
          await settings.update(
            (s) => s.copyWith(pageTurnMode: PageTurnMode.scroll),
          );
          await tester.pumpAndSettle();
          expect(stage, findsNothing);
          expect(leaves().single.text, contains('这是第三章终章正文'));
        } finally {
          await tester.pumpWidget(const SizedBox.shrink());
          await _flushRealAsync(tester);
          container.dispose();
          await tester.runAsync(() => db.close());
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        }
      },
    );

    testWidgets('Scroll mode turns pages by tap and advances chapter at bottom',
        (tester) async {
      final db = AppDatabase.inMemory();
      final tmp = Directory.systemTemp.createTempSync('inkbox_reader_scroll_');
      late int bookId;
      await tester.runAsync(() async {
        bookId = await _insertRealTempNovel(db, tmp);
      });
      await tester.binding.setSurfaceSize(const Size(390, 780));
      addTearDown(() async {
        await tester.binding.setSurfaceSize(null);
      });

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
          rustCoreProvider.overrideWithValue(null),
        ],
      );

      await container
          .read(bookReaderSettingsProvider.notifier)
          .update((s) => s.copyWith(pageTurnMode: PageTurnMode.scroll));

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: InkBoxTheme.light(),
            home: BookReaderPage(bookId: bookId),
          ),
        ),
      );
      await _waitUntilLoaded(tester);

      expect(find.textContaining('第 1/3 章'), findsOneWidget);

      var reachedCh2 = false;
      for (var i = 0; i < 12; i++) {
        await tester.tapAt(const Offset(360, 400));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 260));
        await _waitUntilLoaded(tester);
        if (find.textContaining('第 2/3 章').evaluate().isNotEmpty) {
          reachedCh2 = true;
          break;
        }
      }
      expect(reachedCh2, isTrue,
          reason: 'Scroll tap paging should reach Chapter 2');

      await tester.tapAt(const Offset(30, 400));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _waitUntilLoaded(tester);
      expect(find.textContaining('第 1/3 章'), findsOneWidget);
      await _flushRealAsync(tester);
      final scrolledBook = await tester.runAsync(() => db.findBookById(bookId));
      expect(scrolledBook!.progressRatio, closeTo(1 / 3, 0.01));
      expect(scrolledBook.currentCharOffset, greaterThan(0));

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.runAsync(() => db.close());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
    });

    testWidgets(
        'Simulation and Cover modes advance pages and seamlessly cross chapter boundaries',
        (tester) async {
      for (final mode in [PageTurnMode.simulation, PageTurnMode.cover]) {
        final db = AppDatabase.inMemory();
        final tmp =
            Directory.systemTemp.createTempSync('inkbox_reader_paged_');
        late int bookId;
        await tester.runAsync(() async {
          bookId = await _insertRealTempNovel(db, tmp);
        });

        await tester.binding.setSurfaceSize(const Size(390, 780));

        final container = ProviderContainer(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
            rustCoreProvider.overrideWithValue(null),
          ],
        );

        await container
            .read(bookReaderSettingsProvider.notifier)
            .update((s) => s.copyWith(pageTurnMode: mode));

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: kInkBoxLocalizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: InkBoxTheme.light(),
              home: BookReaderPage(bookId: bookId),
            ),
          ),
        );
        await _waitUntilLoaded(tester);

        expect(find.byType(PageTurnStage), findsOneWidget);
        expect(find.textContaining('1/'), findsWidgets);

        var reachedChapter2 = false;
        for (var i = 0; i < 10; i++) {
          await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
          await tester.pumpAndSettle();
          await _flushRealAsync(tester);
          if (find.textContaining('猜疑链与技术爆炸').evaluate().isNotEmpty) {
            reachedChapter2 = true;
            break;
          }
        }
        expect(
          reachedChapter2,
          isTrue,
          reason:
              'Expected dragging in $mode to advance across chapter 1 -> chapter 2',
        );

        await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
        await tester.pumpAndSettle();
        await _flushRealAsync(tester);
        expect(find.textContaining('启程之夜'), findsWidgets);

        await tester.pumpWidget(const SizedBox.shrink());
        container.dispose();
        await tester.runAsync(() => db.close());
        await tester.runAsync(() async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        });
      }
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets(
        'supports text underlining (划线), bookmark single-page toggle, clean reader TOC, BookDetail TOC jump, and 3-col MD3 grid',
        (tester) async {
      final db = AppDatabase.inMemory();
      final tmp = Directory.systemTemp.createTempSync('inkbox_reader_hl_bm_');
      await tester.runAsync(() async {
        await _insertRealTempNovel(db, tmp);
      });
      await tester.binding.setSurfaceSize(const Size(390, 780));

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
          rustCoreProvider.overrideWithValue(null),
        ],
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const InkBoxApp(),
        ),
      );
      await _waitUntilLoaded(tester);

      // Adaptive Bookshelf grid uses SliverGridDelegateWithMaxCrossAxisExtent
      final sliverGridFinder = find.byType(SliverGrid);
      expect(sliverGridFinder, findsOneWidget);
      final sliverGrid = tester.widget<SliverGrid>(sliverGridFinder);
      expect(
        sliverGrid.gridDelegate,
        isA<SliverGridDelegateWithMaxCrossAxisExtent>(),
      );
      expect(find.byType(BookshelfPage), findsOneWidget);

      // Open BookDetailPage via long-press -> Details -> verify TOC & TXT controls
      await tester.longPress(find.text('测试实书').last);
      await tester.pumpAndSettle();
      expect(find.text('详情'), findsOneWidget);
      await tester.tap(find.text('详情'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();

      expect(find.text('书籍详情'), findsOneWidget);
      expect(find.textContaining('章节目录 (3)'), findsOneWidget);
      expect(find.text('目录规则'), findsOneWidget);
      expect(find.text('文本编码'), findsOneWidget);
      expect(find.text('移架'), findsOneWidget);
      final catalogCenter = tester.getCenter(find.text('章节目录 (3)'));
      final removeCenter = tester.getCenter(find.text('移除'));
      expect(catalogCenter.dy, closeTo(removeCenter.dy, 2));
      expect(catalogCenter.dx, greaterThan(removeCenter.dx));
      expect(tester.getCenter(find.text('继续阅读')).dy, lessThan(catalogCenter.dy));
      expect(find.text('书签与划线'), findsNothing);
      expect(find.text('本地文件'), findsNothing);
      await tester.tap(find.text('章节目录 (3)'));
      await tester.pumpAndSettle();
      expect(find.text('第二章 猜疑链与技术爆炸'), findsOneWidget);

      // A chapter chosen in the detail catalog opens its reader position.
      await tester.tap(find.text('第二章 猜疑链与技术爆炸'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();
      expect(find.byType(BookReaderPage), findsOneWidget);
      expect(find.textContaining('第二章 猜疑链与技术爆炸'), findsWidgets);

      // Open reader menu (center tap) and expand TOC -> verify NO rule/encoding clutter in reader TOC (Req 6)
      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目录'));
      await tester.pumpAndSettle();
      expect(find.text('共 3 章'), findsOneWidget);
      expect(find.text('测试作者'), findsOneWidget);
      await tester.tap(find.byType(TextField));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '不存在的章节');
      await tester.pumpAndSettle();
      expect(find.text('未找到匹配章节'), findsOneWidget);
      await tester.tap(find.byTooltip('定位当前章'));
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      await tester.tap(find.byTooltip('正序'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('倒序'), findsOneWidget);
      expect(find.text('目录规则'), findsNothing);
      expect(find.text('切换规则'), findsNothing);
      expect(find.text('规则库'), findsNothing);

      await _showReaderMore(tester);
      // Requirement 5: Bookmark toggle on same page -> tap once adds & lights up, tap again cancels!
      expect(find.byTooltip('添加书签'), findsOneWidget);
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      var activeAnns = await tester.runAsync(
        () async => (await db.getAllAnnotations())
            .where((a) => !a.isDeleted && a.kind == 'bookmark')
            .toList(),
      );
      expect(activeAnns!.length, 1);
      expect(find.byTooltip('取消书签'), findsOneWidget);
      expect(
        find.byWidgetPredicate(
          (w) => w is InkIconWidget && w.icon == InkIcon.bookmarkFilled,
        ),
        findsWidgets,
      );

      // Tap bookmark button a second time on the SAME page -> removes bookmark & unlights!
      await tester.tap(find.byTooltip('取消书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      activeAnns = await tester.runAsync(
        () async => (await db.getAllAnnotations())
            .where((a) => !a.isDeleted && a.kind == 'bookmark')
            .toList(),
      );
      expect(activeAnns, isEmpty);
      expect(find.byTooltip('添加书签'), findsOneWidget);

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      // Dismiss menu by tapping center canvas
      await tester.tapAt(const Offset(195, 220));
      await tester.pumpAndSettle();

      // Requirement 4: Long-press text on ReaderHighlightCanvas -> select clause -> tap 划线 -> verify underline!
      final canvasFinder = find.byKey(
        tester
            .widgetList<ReaderHighlightCanvas>(
              find.byType(ReaderHighlightCanvas),
            )
            .firstWhere((w) => w.interactive)
            .key!,
      );
      final canvasRect = tester.getRect(canvasFinder);
      final targetPt = Offset(canvasRect.left + 60, canvasRect.top + 16);
      await tester.longPressAt(targetPt);
      await tester.pumpAndSettle();

      expect(find.text('划线'), findsOneWidget);
      expect(find.text('写想法'), findsOneWidget);
      await tester.tap(find.text('划线'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      // Verify highlight annotation persisted in DB AND visually underlined on the rendered TextSpan!
      final hlAnns = await tester.runAsync(
        () async => (await db.getAllAnnotations())
            .where((a) => !a.isDeleted && a.kind == 'highlight')
            .toList(),
      );
      expect(hlAnns!.length, 1);
      expect(hlAnns.first.excerpt, isNotEmpty);

      bool hasUnderlineSpan = false;
      for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
        final rootSpan = textWidget.textSpan;
        if (rootSpan is TextSpan && rootSpan.children != null) {
          for (final child in rootSpan.children!) {
            if (child is TextSpan &&
                child.style?.decoration == TextDecoration.underline) {
              hasUnderlineSpan = true;
            }
          }
        }
      }
      expect(
        hasUnderlineSpan,
        isTrue,
        reason: 'Saved highlight must render TextDecoration.underline on page text',
      );

      // Tap the underlined text on page -> opens Highlight Inspector -> tap 删除划线 -> removes underline!
      await tester.tapAt(targetPt);
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除划线'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '取消草稿');
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      await tester.tapAt(targetPt);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
      await tester.enterText(find.byType(TextField), '保留笔记');
      await tester.tap(find.text('保存'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      await tester.tapAt(targetPt);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, '保留笔记');
      await tester.tap(find.byTooltip('删除划线'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      final remainingHl = await tester.runAsync(
        () async => (await db.getAllAnnotations())
            .where((a) => !a.isDeleted && (a.kind == 'highlight' || a.kind == 'note'))
            .toList(),
      );
      expect(remainingHl, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets(
        'edge cases: multi-shelf book isolation & move, independent multi-page bookmarks, scroll wavy note highlight, and empty/1-char text safety',
        (tester) async {
      // 1. Unit boundary checks on ReaderHighlightCanvas helpers (empty & 1-char text)
      expect(ReaderHighlightCanvas.selectInitialClause(''), (localStart: 0, localEnd: 0));
      expect(ReaderHighlightCanvas.selectClauseAround('', 5), (localStart: 0, localEnd: 0));
      expect(ReaderHighlightCanvas.selectClauseAround('道', 0), (localStart: 0, localEnd: 1));
      expect(
        ReaderHighlightCanvas.resolveHighlights(
          text: '',
          baseOffset: 0,
          chapterHighlights: const [],
        ),
        isEmpty,
      );

      final db = AppDatabase.inMemory();
      final tmp = Directory.systemTemp.createTempSync('inkbox_edge_cases_');
      late int bookId;
      late int histShelfId;
      late int econShelfId;
      await tester.runAsync(() async {
        final s1 = await db.createShelf('书架1（历史）', 'book');
        final s2 = await db.createShelf('书架2（经济）', 'book');
        histShelfId = s1!.id;
        econShelfId = s2!.id;
        bookId = await _insertRealTempNovel(db, tmp);
        await db.moveBooksToShelf([bookId], histShelfId);
      });
      await tester.binding.setSurfaceSize(const Size(390, 780));

      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          platformBridgeProvider.overrideWithValue(_TestPlatformBridge()),
          rustCoreProvider.overrideWithValue(null),
        ],
      );
      container.read(activeBookShelfIdProvider.notifier).state = histShelfId;
      appRouter.go('/bookshelf');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const InkBoxApp(),
        ),
      );
      await _waitUntilLoaded(tester);

      // Book is visible on 书架1（历史）, hidden on 书架2（经济）
      expect(find.text('书架1（历史）'), findsOneWidget);
      expect(find.text('测试实书'), findsWidgets);

      container.read(activeBookShelfIdProvider.notifier).state = econShelfId;
      await tester.pumpAndSettle();
      expect(find.text('书架2（经济）'), findsOneWidget);
      expect(find.text('测试实书'), findsNothing);

      // Switch back to 书架1（历史）, open BookDetailPage via long-press -> Details, move book to 书架2（经济） via UI
      container.read(activeBookShelfIdProvider.notifier).state = histShelfId;
      await tester.pumpAndSettle();
      await tester.longPress(find.text('测试实书').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('详情'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();

      await tester.tap(find.text('移架'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('书架2（经济）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('书架2（经济）'), findsOneWidget);

      // Enter reader from BookDetailPage -> test independent bookmarks across Page 1 & Page 2
      await tester.tap(find.textContaining('继续阅读'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();

      // Add bookmark on Page 1
      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消书签'), findsOneWidget);

      // Dismiss menu, turn to Page 2 -> Page 2 must NOT show 取消书签
      final turnMode = container
          .read(bookReaderSettingsProvider)
          .pageTurnMode;
      expect(find.text('电子书'), findsNothing);
      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消书签'), findsNothing);
      expect(find.byTooltip('划线笔记'), findsNothing);
      expect(find.byTooltip('书籍详情'), findsNothing);
      final more = find.byTooltip('更多');
      final listen = find.byKey(const ValueKey('reader-edge-listen'));
      expect(tester.getRect(listen).right, greaterThanOrEqualTo(388));
      expect(tester.getCenter(more).dy, greaterThan(tester.getCenter(listen).dy));
      final dock = find.byKey(const ValueKey('reader-action-dock'));
      expect(
        find.descendant(of: dock, matching: more),
        findsOneWidget,
      );
      expect(find.byTooltip('更多操作'), findsOneWidget);
      await tester.tap(find.byTooltip('更多操作'));
      await tester.pumpAndSettle();
      expect(find.text('重新加载目录'), findsOneWidget);
      expect(find.text('导出笔记'), findsOneWidget);
      expect(find.text('书籍详情'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      Finder tab(String label) => find.descendant(of: dock, matching: find.text(label));
      final prefs = container.read(bookReaderSettingsProvider.notifier);
      final originalPaper = container.read(bookReaderSettingsProvider).paperTheme;
      await prefs.update((s) => s.copyWith(paperTheme: BookPaperTheme.xuanInk));
      await tester.pumpAndSettle();
      final listenIcon = find.descendant(of: find.byTooltip('听书'), matching: find.byType(InkIconWidget));
      final iconColor = tester.widget<InkIconWidget>(listenIcon).color!;
      expect(iconColor, InkBoxTokens.of(tester.element(listenIcon)).inkPrimary);
      expect(iconColor.computeLuminance(), greaterThan(.5));
      await prefs.update((s) => s.copyWith(paperTheme: originalPaper));
      await tester.pumpAndSettle();
      await tester.tap(tab('排版'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仿真'));
      await tester.pumpAndSettle();
      expect(container.read(bookReaderSettingsProvider).boundBook, isTrue);
      expect(
        container.read(bookReaderSettingsProvider).pageTurnMode,
        turnMode,
      );
      expect(find.byTooltip('取消书签'), findsNothing);
      await tester.tap(find.text('电子书'));
      await tester.pumpAndSettle();
      expect(container.read(bookReaderSettingsProvider).boundBook, isFalse);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('书签与划线'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byType(AppBar), findsNothing);
      expect(more.hitTestable(), findsOneWidget);
      expect(find.byTooltip('删除'), findsOneWidget);
      await tester.tap(find.text('笔记'));
      await tester.pumpAndSettle();
      expect(find.text('这本书还没有划线或笔记'), findsOneWidget);
      await tester.tap(find.text('书签'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('删除'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.text('这本书还没有书签'), findsOneWidget);
      await _showReaderMore(tester);
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('书签与划线'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('删除'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tab('目录').hitTestable(), findsOneWidget);
      await tester.tap(tab('目录'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('正序'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(740, 300));
      await tester.pumpAndSettle();
      expect(tab('排版').hitTestable(), findsOneWidget);
      await tester.tap(tab('排版'));
      await tester.pumpAndSettle();
      expect(find.text('电子书'), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(280, 530));
      await tester.pumpAndSettle();
      expect(more.hitTestable(), findsOneWidget);
      await tester.binding.setSurfaceSize(const Size(390, 780));
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(195, 220));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
      await tester.pumpAndSettle();

      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      expect(find.byTooltip('添加书签'), findsOneWidget);
      // Add bookmark on Page 2 as well -> now 2 distinct page bookmarks exist
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消书签'), findsOneWidget);

      // Switch to Scroll mode and add a wavy-underline Note via toolbar 划线笔记 button
      await tester.tap(find.text('翻页'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('滚动'));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      await tester.tap(find.byTooltip('划线笔记'));
      await tester.pumpAndSettle();
      expect(find.text('写想法'), findsOneWidget);
      await tester.tap(find.text('写想法'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '核心推演批注');
      await tester.tap(find.text('保存'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      bool hasWavyNoteSpan = false;
      for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
        final rootSpan = textWidget.textSpan;
        if (rootSpan is TextSpan && rootSpan.children != null) {
          for (final child in rootSpan.children!) {
            if (child is TextSpan &&
                child.style?.decoration == TextDecoration.underline &&
                child.style?.decorationStyle == TextDecorationStyle.wavy) {
              hasWavyNoteSpan = true;
            }
          }
        }
      }
      expect(hasWavyNoteSpan, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      await tester.binding.setSurfaceSize(null);
    });

    testWidgets(
        'adversarial regressions: mid-paragraph wrapped page bookmark toggle, Simp/Trad & indent highlight survival, narrow 280dp font-30 swatch highlight, status revert, exact annotation offset jump, and TTS utterance isolation',
        (tester) async {
      // 1. Unit verification: Simplified <-> Traditional & indentFirstLine highlight resolution
      const tradPage = '　　猜疑鏈與技術爆炸的推演在此展開。\n\n　　第二段宇宙社會學公理。';
      const noIndentPage = '猜疑链与技术爆炸的推演在此展开。\n\n第二段宇宙社会学公理。';
      final simpHighlight = Annotation(
        id: 1,
        uuid: 'hl_simp_1',
        contentHash: 'h1',
        mediaKind: 'book',
        kind: 'highlight',
        chapterIndex: 0,
        locator: 'ch:0;off:2;end:10',
        excerpt: '猜疑链与技术爆炸',
        noteText: '',
        colorHex: '#A8D5BA',
        isDeleted: false,
        updatedAtMs: 100,
      );
      final resolvedOnTrad = ReaderHighlightCanvas.resolveHighlights(
        text: tradPage,
        baseOffset: 0,
        chapterHighlights: [simpHighlight],
      );
      expect(resolvedOnTrad.length, 1);
      expect(
        tradPage.substring(
          resolvedOnTrad.first.localStart,
          resolvedOnTrad.first.localEnd,
        ),
        '猜疑鏈與技術爆炸',
      );

      final crossParaHighlight = Annotation(
        id: 2,
        uuid: 'hl_cross_para',
        contentHash: 'h1',
        mediaKind: 'book',
        kind: 'highlight',
        chapterIndex: 0,
        locator: 'ch:0;off:11;end:27',
        excerpt: '推演在此展开。\n\n　　第二段宇宙',
        noteText: '',
        colorHex: '#A2C8EC',
        isDeleted: false,
        updatedAtMs: 101,
      );
      final resolvedNoIndent = ReaderHighlightCanvas.resolveHighlights(
        text: noIndentPage,
        baseOffset: 0,
        chapterHighlights: [crossParaHighlight],
      );
      expect(resolvedNoIndent.length, 1);
      expect(
        noIndentPage.substring(
          resolvedNoIndent.first.localStart,
          resolvedNoIndent.first.localEnd,
        ),
        '推演在此展开。\n\n第二段宇宙',
      );

      // 2. Continuous zero-newline paragraph: every page boundary has pages[k].startOffset == pages[k-1].endOffset
      final zeroBreakPara = List.generate(
        60,
        (i) => '连续无换行长段落第${i + 1}句用于严苛检验跨页半开区间边界偏移与书签点亮取消逻辑绝不错位。',
      ).join();
      final contPages = BookPaginator.paginate(
        text: zeroBreakPara,
        maxWidth: 320,
        maxHeight: 420,
        style: const TextStyle(fontSize: 18, height: 1.8),
      );
      expect(contPages.length, greaterThanOrEqualTo(3));
      expect(contPages[1].startOffset, equals(contPages[0].endOffset));
      for (var k = 0; k < contPages.length; k++) {
        expect(BookPaginator.findPageForOffset(contPages, contPages[k].startOffset), k);
      }

      // 3. Full widget integration on continuous zero-newline novel
      final db = AppDatabase.inMemory();
      final tmp = Directory.systemTemp.createTempSync('inkbox_adv_reg_');
      final platform = _TestPlatformBridge();
      late int bookId;
      await tester.runAsync(() async {
        final f = File(p.join(tmp.path, 'continuous.txt'))
          ..writeAsStringSync('第一章 连绵长段\r\n$zeroBreakPara\r\n第二章 续篇\r\n$zeroBreakPara');
        final now = DateTime.now().millisecondsSinceEpoch;
        bookId = await db.upsertBook(
          BooksCompanion.insert(
            contentHash: 'continuous_hash_1',
            title: '长段测试书',
            author: const drift.Value('测试作者'),
            format: 'TXT',
            filePath: f.path,
            currentChapterTitle: const drift.Value('第一章 连绵长段'),
            addedAtMs: now,
            lastReadAtMs: now,
          ),
        );
      });

      await tester.binding.setSurfaceSize(const Size(390, 780));
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          platformBridgeProvider.overrideWithValue(platform),
          rustCoreProvider.overrideWithValue(null),
        ],
      );
      appRouter.go('/bookshelf');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const InkBoxApp(),
        ),
      );
      await _waitUntilLoaded(tester);

      // Reading status still persists while all books share the same shelf view.
      await tester.longPress(find.text('长段测试书').last);
      await tester.pumpAndSettle();
      expect(find.text('标为读完'), findsOneWidget);
      await tester.tap(find.text('标为读完'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      expect(await tester.runAsync(() async => isBookFinished((await db.findBookById(bookId))!)), isTrue);
      expect(find.text('长段测试书'), findsOneWidget);

      await tester.longPress(find.text('长段测试书').last);
      await tester.pumpAndSettle();
      expect(find.text('标为在读'), findsOneWidget);
      await tester.tap(find.text('标为在读'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() async => isBookFinished((await db.findBookById(bookId))!)), isFalse);
      expect(find.text('长段测试书'), findsOneWidget);

      // Open BookReaderPage and turn to Page 2 (mid-paragraph wrapped page!)
      await tester.tap(find.text('长段测试书').first);
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('1/'), findsWidgets);

      await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('2/'), findsWidgets);

      // Toggle bookmark on Page 2 using More.
      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      expect(find.byTooltip('添加书签'), findsOneWidget);
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消书签'), findsOneWidget);

      // Tap again on Page 2 -> cancels cleanly (0 bookmarks left)
      await tester.tap(find.byTooltip('取消书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('添加书签'), findsOneWidget);

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      // Add bookmark on Page 3 for an exact jump from the index.
      await tester.tapAt(const Offset(195, 220));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('3/'), findsWidgets);

      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      await tester.tap(find.byTooltip('添加书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.byTooltip('取消书签'), findsOneWidget);

      await tester.tap(find.byTooltip('更多'));
      await tester.pumpAndSettle();
      // Open the inline bookmark list on page 1 and jump to the saved offset.
      await tester.tapAt(const Offset(195, 220));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('1/'), findsWidgets);

      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await tester.tap(find.text('目录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('书签'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byType(ListTile).first);
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('3/'), findsWidgets);
      expect(find.byKey(const ValueKey('reader-action-dock')), findsNothing);

      // Returning from book details keeps the exact current reader page.
      await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('2/'), findsWidgets);
      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await _showReaderMore(tester);
      await tester.tap(find.byTooltip('书籍详情'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();

      expect(find.text('书签与划线'), findsNothing);
      expect(find.text('本地文件'), findsNothing);
      await tester.tap(find.text('继续阅读'));
      await tester.pump(const Duration(milliseconds: 350));
      await _waitUntilLoaded(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('2/'), findsWidgets);
      await tester.drag(find.byType(PageTurnStage), const Offset(-260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('3/'), findsWidgets);

      // Test TTS utterance isolation: start TTS on Page 3 -> open TtsSettingsPage -> preview finishes -> Page stays 3!
      await tester.tapAt(const Offset(195, 390));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('听书'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      // Dismiss reader menu so TTS mini dock appears
      await tester.tapAt(const Offset(195, 220));
      await tester.pumpAndSettle();
      expect(find.textContaining('系统 TTS ·'), findsOneWidget);

      await tester.tap(find.byTooltip('TTS 设置'));
      await tester.pumpAndSettle();
      expect(find.text('TTS 语音设置'), findsOneWidget);

      await tester.ensureVisible(find.text('试听效果'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('试听效果'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      final previewUid = platform.lastUtteranceId!;
      platform.eventCtrl.add(
        PlatformEvent(type: 'tts_done', payload: {'utteranceId': previewUid}),
      );
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      // Pop back to reader -> still on Page 3, and reader resumes TTS cleanly!
      await tester.tap(find.byType(InkCircleButton).first);
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(find.textContaining('3/'), findsWidgets);
      for (var i = 0; i < 20 && find.textContaining('4/').evaluate().isEmpty; i++) {
        final resumedReaderUid = platform.lastUtteranceId!;
        platform.eventCtrl.add(
          PlatformEvent(
            type: 'tts_done',
            payload: {'utteranceId': resumedReaderUid},
          ),
        );
        await _flushRealAsync(tester);
        await tester.pumpAndSettle();
      }
      expect(find.textContaining('4/'), findsWidgets);

      final utterancesBeforePause = platform.spokenTexts.length;
      platform.eventCtrl.add(
        PlatformEvent(
          type: 'tts_pause',
          payload: {'utteranceId': platform.lastUtteranceId},
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byTooltip('继续'), findsOneWidget);
      await tester.drag(find.byType(PageTurnStage), const Offset(260, 0));
      await tester.pumpAndSettle();
      expect(find.textContaining('3/'), findsWidgets);
      expect(platform.spokenTexts.length, utterancesBeforePause);
      await tester.tap(find.byTooltip('继续'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();
      expect(platform.spokenTexts.length, utterancesBeforePause + 1);

      // Stop TTS
      await tester.tap(find.text('停止'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      // Confirm a narrow viewport keeps explicit color selection and Save usable.
      await tester.binding.setSurfaceSize(const Size(280, 680));
      await container
          .read(bookReaderSettingsProvider.notifier)
          .update((s) => s.copyWith(fontSize: 30));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      final narrowCanvasFinder = find.byKey(
        tester
            .widgetList<ReaderHighlightCanvas>(
              find.byType(ReaderHighlightCanvas),
            )
            .firstWhere((w) => w.interactive)
            .key!,
      );
      final narrowRect = tester.getRect(narrowCanvasFinder);
      await tester.longPressAt(Offset(narrowRect.left + 40, narrowRect.top + 24));
      await tester.pumpAndSettle();
      expect(find.text('划线'), findsOneWidget);

      await tester.tap(find.text('划线'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('annotation-color-${kReaderHighlightColors[2]}')));
      await tester.pumpAndSettle();
      final unsaved = await tester.runAsync(() => db.getAnnotationsFor('continuous_hash_1'));
      expect(unsaved!.where((a) => a.kind == 'highlight'), isEmpty);
      await tester.tap(find.text('保存'));
      await _flushRealAsync(tester);
      await tester.pumpAndSettle();

      final savedHls = await tester.runAsync(
        () async => (await db.getAnnotationsFor('continuous_hash_1'))
            .where((a) => a.kind == 'highlight')
            .toList(),
      );
      expect(savedHls!.length, 1);
      expect(savedHls.first.colorHex, kReaderHighlightColors[2]);

      await tester.pumpWidget(const SizedBox.shrink());
      container.dispose();
      await platform.eventCtrl.close();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(() => db.close());
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      await tester.binding.setSurfaceSize(null);
      expect(bookId, greaterThan(0));
    });
  });
}

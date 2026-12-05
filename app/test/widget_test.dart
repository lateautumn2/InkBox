import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/icons/ink_icons.dart';
import 'package:inkbox/core/navigation/app_router.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/core/theme/theme_controller.dart';
import 'package:inkbox/core/widgets/md3_surface.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/data/ffi/rust_core_bridge.dart';
import 'package:inkbox/data/platform/library_storage.dart';
import 'package:inkbox/data/platform/platform_bridge.dart';
import 'package:inkbox/data/providers/app_providers.dart';
import 'package:inkbox/features/book_reader/book_reader_page.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_detail.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_pages.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import 'fixtures/online_sources.dart';

class _WidgetTestPlatformBridge implements PlatformBridge {
  int filePicks = 0;
  String? lastSpokenText;
  double? lastSpokenRate;
  double? lastSpokenPitch;
  String? lastSpokenLang;

  @override
  Stream<PlatformEvent> get events => const Stream.empty();
  @override
  Future<List<String>> pickDocuments() async => const [];
  @override
  Future<PickedDocumentsResult> pickDocumentsDetailed() async {
    filePicks++;
    return const PickedDocumentsResult();
  }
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
    lastSpokenText = text;
    lastSpokenRate = rate;
    lastSpokenPitch = pitch;
    lastSpokenLang = language;
    return 'preview_uid';
  }

  @override
  Future<String?> stageDocumentUri(String uri, {String? fileName}) async =>
      null;
  @override
  Future<void> stopTts() async {}
  @override
  Future<List<TtsEngineOption>> getTtsEngines() async => const [
        TtsEngineOption(name: 'com.google.android.tts', label: 'Google 语音服务'),
      ];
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

class _ShelfDirectory extends LibraryStorage {
  PickedDirectory? directory;
  int folderPicks = 0;

  @override
  bool get requiresWorkingDirectory => true;

  @override
  Future<PickedDirectory?> workingDirectory() async => directory;

  @override
  Future<PickedDirectory?> pickWorkingDirectory() async {
    folderPicks++;
    return directory = const PickedDirectory(uri: 'content://test/books', name: 'Books');
  }

  @override
  Future<void> pruneWorkingDirectories(List<String> references, List<String> watched) async {}
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'inkbox_app_locale': 'zh'});
  });

  group('M1 Rust Core FFI Integration', () {
    test('loads native inkbox_core library and executes core + TOC APIs', () {
      final dllPath = p.normalize(
        p.join(
          Directory.current.path,
          '..',
          'rust_core',
          'target',
          'debug',
          Platform.isWindows ? 'inkbox_core.dll' : 'libinkbox_core.so',
        ),
      );
      expect(File(dllPath).existsSync(), isTrue, reason: 'Expected $dllPath');

      final bridge = RustCoreBridge.tryOpen(explicitLibraryPath: dllPath);
      expect(bridge, isNotNull);

      final health = bridge!.healthCheck();
      expect(health.engineName, 'inkbox_core');
      expect(health.supportedBookFormats, contains('epub'));
      expect(health.supportedComicFormats, contains('cbz'));

      expect(bridge.classifyPath('threebody.epub'), 'Book');
      expect(bridge.classifyPath('vagabond.cbz'), 'Comic');
      expect(bridge.classifyPath('unknown.bin'), 'Unknown');

      final rules = bridge.defaultTocRules();
      expect(rules.length, greaterThanOrEqualTo(10));

      final testRes = bridge.testTocRule(
        pattern: r'^第[\d一二三四五六七八九十]+章.{0,20}$',
        sampleText: '第一章 启程\r\n正文\r\n第二章 远航\r\n正文',
      );
      expect(testRes['valid'], isTrue);
      expect(testRes['match_count'], 2);

      final outcome = bridge.evaluateProgressMerge(
        local: {
          'content_hash': 'h1',
          'media_kind': 'book',
          'locator': 'ch:14;off:200',
          'progress_ratio': 0.42,
          'updated_at_epoch_ms': 2000,
          'device_id': 'phone',
          'device_name': 'Android',
        },
        remote: {
          'content_hash': 'h1',
          'media_kind': 'book',
          'locator': 'ch:15;off:100',
          'progress_ratio': 0.48,
          'updated_at_epoch_ms': 2500,
          'device_id': 'tablet',
          'device_name': 'Tablet',
        },
        lastSyncedEpochMs: 1000,
      );
      expect(outcome, 'Conflict');
    });
  });

  group('M1 Drift SQLite Database (Zero Default Demo Data)', () {
    test('starts with empty library, default shelves, and built-in TOC rules',
        () async {
      final db = AppDatabase.inMemory();
      addTearDown(db.close);

      final books = await db.watchAllBooks().first;
      final mangas = await db.watchAllMangas().first;
      final bookShelves = await db.getShelves('book');
      final mangaShelves = await db.getShelves('comic');
      final tocRules = await db.getTocRules();

      expect(books, isEmpty);
      expect(mangas, isEmpty);
      expect(bookShelves.map((s) => s.name), ['默认书架']);
      expect(mangaShelves.map((s) => s.name), ['默认漫画架']);
      expect(tocRules.length, greaterThanOrEqualTo(12));
    });
  });

  group('UI Navigation, Multi-Shelves, TTS Settings, Theme Presets & Overlay Verification', () {
    testWidgets('empty discovery offers explicit import and previews a plain HTTPS link', (tester) async {
      final db = AppDatabase.inMemory();
      await tester.runAsync(() => db.select(db.onlineSources).get());
      final transport = OnlineFixtureTransport();
      final definition = Uri.parse('https://fixture.example/download?channel=a%2Bb');
      final ordinaryPage = Uri.parse('https://fixture.example/about');
      transport.overrides[definition.toString()] = SourceResponse(definition, legadoFixture);
      transport.overrides[ordinaryPage.toString()] = SourceResponse(ordinaryPage, '<html><title>About</title></html>');
      appRouter.go('/discover');
      await tester.pumpWidget(ProviderScope(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sourceTransportProvider.overrideWithValue(transport),
        platformBridgeProvider.overrideWithValue(_WidgetTestPlatformBridge()),
        rustCoreProvider.overrideWithValue(null),
      ], child: const InkBoxApp()));
      await tester.pumpAndSettle();
      final login = find.byTooltip('书源登录');
      expect(tester.getCenter(login).dx, greaterThan(tester.getCenter(find.byTooltip('刷新')).dx));
      expect(find.text('自动识别引擎'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('导入书源'));
      await tester.pumpAndSettle();
      expect(find.text('自动识别引擎'), findsOneWidget);
      final field = find.byType(TextField);
      for (final address in [ordinaryPage, definition]) {
        await tester.enterText(field, address.toString());
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();
        expect(transport.requests.last, address);
        if (address == ordinaryPage) {
          expect(find.textContaining('普通网页'), findsOneWidget);
        }
      }
      expect(find.text('Fixture Legado'), findsOneWidget);
      await tester.tap(find.text('导入书源 (1)'));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(() => db.select(db.onlineSources).get()))!.single.name, 'Fixture Legado');
      expect(tester.takeException(), isNull);
      appRouter.go('/bookshelf');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
    });

    testWidgets('online shelf opens straight into animated reading and retains detail actions', (tester) async {
      final db = AppDatabase.inMemory();
      final transport = OnlineFixtureTransport();
      final library = OnlineLibrary(db, SourceImporter(transport), {
        SourceEngineKind.legado: LegadoEngine(transport, AndroidSourceScriptRuntime()),
      });
      await tester.runAsync(() async {
        final cancel = SearchCancellation();
        final preview = await library.importer.preview(legadoFixture, cancel);
        await library.importSources(preview.sources);
        final source = (await library.sources()).single;
        final matches = await library.engine(source).search(source, 'Alpha', 1, cancel);
        await library.open(matches, addToShelf: true);
      });
      appRouter.go('/online');
      await tester.pumpWidget(ProviderScope(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        platformBridgeProvider.overrideWithValue(_WidgetTestPlatformBridge()),
        rustCoreProvider.overrideWithValue(null),
        onlineLibraryProvider.overrideWithValue(library),
      ], child: const InkBoxApp()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Alpha').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byKey(const ValueKey('reader-opening-cover')), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.byType(BookReaderPage), findsOneWidget);
      expect(find.byType(OnlineDetailPage), findsNothing);
      await tester.tapAt(tester.getCenter(find.byType(BookReaderPage)));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('移出书架'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => library.watchShelf().first), isEmpty);
      await tester.tap(find.byTooltip('加入书架'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => library.watchShelf().first), hasLength(1));
      await tester.tap(find.text('排版'));
      await tester.pumpAndSettle();
      expect(find.text('阅读形态'), findsOneWidget);
      await tester.tap(find.text('纸墨'));
      await tester.pumpAndSettle();
      expect(find.text('玄墨'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(OnlineShelfPage), findsOneWidget);
      await tester.longPress(find.text('Alpha').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('详情'));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineDetailPage), findsOneWidget);
      await tester.tap(find.textContaining('章节目录 ('));
      await tester.pumpAndSettle();
      expect(find.byTooltip('已缓存'), findsWidgets);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(appRouter.routeInformationProvider.value.uri.path, '/online');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
    });

    testWidgets('navigation fits larger text, a short landscape, and the IME', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(390, 780);
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);
      tester.platformDispatcher.textScaleFactorTestValue = 1.25;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      final db = AppDatabase.inMemory();
      appRouter.go('/bookshelf');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            platformBridgeProvider.overrideWithValue(
              _WidgetTestPlatformBridge(),
            ),
            rustCoreProvider.overrideWithValue(null),
          ],
          child: const InkBoxApp(),
        ),
      );
      await tester.runAsync(() => db.getShelves('book'));
      await tester.pumpAndSettle();

      final dock = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_Md3BottomNavBar',
      );
      final shelfTab = find.descendant(of: dock, matching: find.bySemanticsLabel(RegExp(r'^书架$')));
      final onlineTab = find.bySemanticsLabel(RegExp(r'^在线$'));
      expect(tester.getSemantics(shelfTab), isSemantics(isButton: true, isSelected: true));
      expect(tester.getSize(onlineTab).height, greaterThanOrEqualTo(48));
      await tester.tap(onlineTab);
      await tester.pumpAndSettle();
      expect(tester.getSemantics(onlineTab.last), isSemantics(isButton: true, isSelected: true));
      expect(find.text('搜书名或作者'), findsNothing);
      await tester.tap(find.byTooltip('搜索书籍'));
      await tester.pumpAndSettle();
      expect(find.byType(OnlineSearchPage), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(shelfTab);
      await tester.pumpAndSettle();
      final importAction = find.byTooltip('导入本地书籍');
      expect(importAction, findsOneWidget);
      final importOrigin = tester.getTopLeft(importAction);
      expect(importOrigin.dy, lessThan(tester.getTopLeft(dock).dy));
      expect(tester.takeException(), isNull);

      await tester.tap(find.byTooltip('搜索书籍'));
      tester.view.padding = const FakeViewPadding();
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(importAction), importOrigin);
      expect(tester.takeException(), isNull);

      final container = ProviderScope.containerOf(tester.element(importAction));
      expect(find.byType(BackdropFilter), findsNothing);
      tester.view.physicalSize = const Size(800, 260);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      final rail = find.byWidgetPredicate(
        (widget) => widget.runtimeType.toString() == '_AdaptiveSideRail',
      );
      final railTab = find.descendant(of: rail, matching: find.text('设置'));
      await tester.ensureVisible(railTab);
      await tester.tap(railTab);
      await tester.pumpAndSettle();
      final selectedRailTab = find.descendant(
        of: rail,
        matching: find.bySemanticsLabel(RegExp(r'^设置$')),
      );
      expect(
        tester.getSemantics(selectedRailTab),
        isSemantics(isSelected: true, isButton: true, hasTapAction: true),
      );
      final railShelf = find.descendant(of: rail, matching: find.text('书架'));
      await tester.ensureVisible(railShelf);
      await tester.tap(railShelf);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(800, 260);
      tester.view.padding = const FakeViewPadding(left: 44);
      tester.view.viewPadding = const FakeViewPadding(left: 44);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();

      final item = find
          .descendant(of: rail, matching: find.byType(AnimatedContainer))
          .first;
      expect(tester.getSize(item).width, 56);
      expect(tester.getTopLeft(item).dx, greaterThanOrEqualTo(44));
      await tester.tap(importAction);
      await tester.pumpAndSettle();
      expect(appRouter.routeInformationProvider.value.uri.path, '/bookshelf');
      expect((container.read(platformBridgeProvider) as _WidgetTestPlatformBridge).filePicks, 1);

      tester.view.physicalSize = const Size(1120, 740);
      tester.view.padding = const FakeViewPadding();
      tester.view.viewPadding = const FakeViewPadding();
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      await tester.pumpAndSettle();
      final expanded = find.byKey(const ValueKey('expanded-app-navigation'));
      expect(tester.getSize(expanded).width, 190);
      final expandedNav = find.descendant(
        of: expanded,
        matching: find.bySemanticsLabel(RegExp(r'^在线$')),
      );
      expect(tester.getSize(expandedNav).height, greaterThanOrEqualTo(50));
      await tester.tap(expandedNav);
      await tester.pumpAndSettle();
      expect(appRouter.routeInformationProvider.value.uri.path, '/online');
      expect(tester.getSemantics(expandedNav), isSemantics(
        isButton: true,
        isSelected: true,
        hasTapAction: true,
      ));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => db.close());
    });

    testWidgets('shelf import chooses a working folder once and opens the file picker on both shelves', (tester) async {
      final db = AppDatabase.inMemory();
      final platform = _WidgetTestPlatformBridge();
      final storage = _ShelfDirectory();
      appRouter.go('/bookshelf');
      await tester.pumpWidget(ProviderScope(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        platformBridgeProvider.overrideWithValue(platform),
        libraryStorageProvider.overrideWithValue(storage),
        rustCoreProvider.overrideWithValue(null),
      ], child: const InkBoxApp()));
      await tester.runAsync(() => db.getShelves('book'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('导入本地书籍'));
      await tester.pumpAndSettle();
      expect(find.text('选择目录'), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(storage.folderPicks, 0);
      expect(platform.filePicks, 0);
      await tester.tap(find.text('导入本地书籍'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('选择目录'));
      await tester.pumpAndSettle();
      expect(storage.folderPicks, 1);
      expect(platform.filePicks, 1);
      expect(appRouter.routeInformationProvider.value.uri.path, '/bookshelf');
      appRouter.go('/bookshelf?kind=manga');
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('导入本地漫画'));
      await tester.pumpAndSettle();
      expect(storage.folderPicks, 1);
      expect(platform.filePicks, 2);
      expect(appRouter.routeInformationProvider.value.uri.toString(), '/bookshelf?kind=manga');
      appRouter.go('/bookshelf');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => db.close());
    });

    testWidgets(
      'renders clean 4-tab shell, multi-shelves without categories, TTS settings, and unobstructed Theme Presets sheet in MD3 mode',
      (tester) async {
        final db = AppDatabase.inMemory();
        final mockPlatform = _WidgetTestPlatformBridge();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appDatabaseProvider.overrideWithValue(db),
              platformBridgeProvider.overrideWithValue(mockPlatform),
              rustCoreProvider.overrideWithValue(null),
            ],
            child: const InkBoxApp(),
          ),
        );
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pumpAndSettle();

        // The dock has four destinations, and Manga is a shelf segment.
        expect(find.text('书架'), findsWidgets);
        expect(find.text('漫画'), findsWidgets);
        expect(find.text('在线'), findsWidgets);
        expect(find.text('发现'), findsWidgets);
        expect(find.text('设置'), findsWidgets);
        expect(find.text('同步'), findsNothing);
        expect(find.byType(InkIconWidget), findsWidgets);

        // The header names the library. The shelf selector remains available below it.
        expect(find.text('墨匣'), findsNothing);
        expect(find.text('续读'), findsNothing);
        expect(find.text('默认书架'), findsOneWidget);
        expect(find.text('全部'), findsNothing);
        expect(find.text('在读'), findsNothing);
        expect(find.text('已读完'), findsNothing);
        expect(find.text('新建分类'), findsNothing);
        expect(find.text('文学'), findsNothing);
        expect(find.text('技术'), findsNothing);
        expect(find.text('三体 II · 黑暗森林'), findsNothing);

        // Create a second bookshelf "书架1（历史）" via shelf switcher and switch to it
        await tester.tap(find.text('默认书架'));
        await tester.pumpAndSettle();
        expect(find.text('新建书架'), findsOneWidget);
        await tester.tap(find.text('新建书架'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).first, '书架1（历史）');
        await tester.tap(find.text('创建'));
        await tester.pumpAndSettle();
        expect(find.text('书架1（历史）'), findsOneWidget);

        // Theme Presets button MUST NOT appear on Bookshelf
        expect(find.byTooltip('主题预设'), findsNothing);

        // The legacy Manga URL opens the same segment.
        await tester.tap(find.text('漫画').last);
        await tester.pumpAndSettle();
        expect(find.text('默认漫画架'), findsOneWidget);
        expect(find.text('新建分类'), findsNothing);
        expect(find.text('浪客行'), findsNothing);
        expect(find.text('追更中'), findsNothing);
        expect(find.byTooltip('主题预设'), findsNothing);
        appRouter.go('/manga');
        await tester.pumpAndSettle();
        expect(appRouter.routeInformationProvider.value.uri.toString(), '/bookshelf?kind=manga');
        await tester.tap(find.text('书籍'));
        await tester.pumpAndSettle();
        expect(find.text('书架1（历史）'), findsOneWidget);
        appRouter.go('/manga/12345');
        await tester.pumpAndSettle();
        expect(appRouter.routeInformationProvider.value.uri.toString(), '/manga/12345');

        // Deep links from the previous settings tabs open the management pages.
        appRouter.go('/settings?tab=sources');
        await tester.pumpAndSettle();
        expect(find.text('书源管理'), findsOneWidget);
        expect(appRouter.routeInformationProvider.value.uri.path, '/settings/sources');
        appRouter.go('/import');
        await tester.pumpAndSettle();
        expect(appRouter.routeInformationProvider.value.uri.path, '/settings/import');
        expect(find.text('导入管理'), findsOneWidget);
        expect(find.text('导入中心'), findsNothing);
        expect(find.text('导入历史 (0)'), findsOneWidget);
        expect(find.text('工作目录'), findsOneWidget);
        expect(find.text('扫描工作目录'), findsOneWidget);
        expect(find.textContaining('监听目录'), findsNothing);
        expect(find.byTooltip('支持格式'), findsOneWidget);
        expect(find.textContaining('解析内核已就绪'), findsNothing);
        expect(find.textContaining('特性：'), findsNothing);
        expect(find.byTooltip('主题预设'), findsNothing);

        // Settings offers TTS, TOC rules, WebDAV, and appearance.
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(appRouter.routeInformationProvider.value.uri.path, '/settings');
        expect(find.text('通用'), findsNothing);
        expect(find.text('书架管理'), findsOneWidget);
        expect(tester.getTopLeft(find.text('阅读与同步')).dy,
            lessThan(tester.getTopLeft(find.text('书架管理')).dy));
        expect(find.text('缓存管理'), findsOneWidget);
        expect(find.text('书源设置'), findsOneWidget);
        await tester.tap(find.text('书源设置'));
        await tester.pumpAndSettle();
        expect(find.text('预缓存章数'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('书源管理'));
        await tester.pumpAndSettle();
        expect(find.text('检测全部'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        await tester.tap(find.text('导入管理'));
        await tester.pumpAndSettle();
        expect(find.text('导入历史 (0)'), findsOneWidget);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('多书架管理'), findsNothing);
        expect(find.text('TTS 语音朗读'), findsOneWidget);
        expect(find.text('同步与备份'), findsOneWidget);
        expect(find.text('TXT 目录规则'), findsOneWidget);
        expect(find.text('琉璃'), findsNothing);
        expect(find.text('自定义书架分类'), findsNothing);
        expect(find.byTooltip('主题预设'), findsNothing);

        // Enter TTS Settings page -> adjust pitch & test live preview
        await tester.tap(find.text('TTS 语音朗读'));
        await tester.pumpAndSettle();
        expect(find.text('TTS 语音设置'), findsOneWidget);
        expect(find.text('语速'), findsOneWidget);
        expect(find.text('音调'), findsOneWidget);
        await tester.tap(find.text('清亮 1.2'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('试听效果'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('试听效果'));
        await tester.pumpAndSettle();
        expect(mockPlatform.lastSpokenPitch, closeTo(1.25, 0.05));
        expect(mockPlatform.lastSpokenLang, 'zh-CN');
        await tester.tap(find.byType(InkCircleButton).first);
        await tester.pumpAndSettle();

        // Open Appearance / Theme Presets sheet in MD3 mode
        await tester.scrollUntilVisible(find.text('外观与主题'), 160, scrollable: find.byType(Scrollable).last);
        await tester.pumpAndSettle();
        await tester.tap(find.text('外观与主题'));
        await tester.pumpAndSettle();
        expect(find.text('主题预设'), findsOneWidget);
        expect(find.text('悬浮卡片'), findsNothing);
        expect(find.text('经典贴边'), findsNothing);
        expect(find.text('宣纸'), findsOneWidget);
        expect(find.text('琉璃'), findsNothing);
        expect(find.text('Material You 取色'), findsNothing);

        final ctx = tester.element(find.text('主题预设'));
        final container = ProviderScope.containerOf(ctx);
        expect(container.read(appearanceProvider).themePreference, InkBoxThemePreference.xuanWhite);
        await tester.tap(find.text('澄白日间'));
        await tester.pumpAndSettle();
        expect(container.read(appearanceProvider).themePreference, InkBoxThemePreference.crispLight);
        await tester.tap(find.text('宣白'));
        await tester.pumpAndSettle();
        expect(container.read(appearanceProvider).themePreference, InkBoxThemePreference.xuanWhite);

        // Dismiss bottom sheet by tapping barrier at top
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
        expect(find.text('主题预设'), findsNothing);

        // Enter TOC Rules page from Mine -> test malformed JSON rejection, valid Legado JSON import, and live regex test
        await tester.ensureVisible(find.text('TXT 目录规则'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('TXT 目录规则'));
        await tester.pumpAndSettle();
        expect(find.text('TXT 目录规则'), findsOneWidget);
        expect(find.text('粘贴 JSON'), findsOneWidget);

        final beforeCount = (await tester.runAsync(() => db.getTocRules()))!
            .length;
        await tester.tap(find.text('粘贴 JSON'));
        await tester.pumpAndSettle();
        // Verify InkTextField inner TextField has NO double nested border/fill from ThemeData
        final innerTf = tester.widget<TextField>(find.byType(TextField).first);
        expect(innerTf.decoration?.filled, isFalse);
        expect(innerTf.decoration?.enabledBorder, InputBorder.none);
        expect(innerTf.decoration?.focusedBorder, InputBorder.none);

        // Paste malformed JSON -> must NOT import garbage lines
        await tester.enterText(
          find.byType(TextField).first,
          '[{"name":"broken"',
        );
        await tester.tap(find.text('导入').last);
        await tester.pumpAndSettle();
        expect(
          (await tester.runAsync(() => db.getTocRules()))!.length,
          beforeCount,
        );

        // Paste valid Legado JSON -> must import cleanly
        await tester.tap(find.text('粘贴 JSON'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byType(TextField).first,
          r'[{"name":"测试星标规则","rule":"^★\\d+.*$","enable":true}]',
        );
        await tester.tap(find.text('导入').last);
        await tester.pumpAndSettle();
        expect(
          (await tester.runAsync(() => db.getTocRules()))!.length,
          beforeCount + 1,
        );
        await tester.scrollUntilVisible(
          find.text('测试星标规则'),
          300,
          scrollable: find.byType(Scrollable).first,
        );
        expect(find.text('测试星标规则'), findsOneWidget);

        // Creating a rule with invalid regex must be blocked by validation
        await tester.tap(find.byTooltip('新建规则'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).at(0), '坏正则');
        await tester.enterText(find.byType(TextField).at(1), '[unclosed');
        await tester.tap(find.text('保存'));
        await tester.pumpAndSettle();
        expect(
          (await tester.runAsync(() => db.getTocRules()))!.length,
          beforeCount + 1,
        );
        expect(find.textContaining('正则表达式无效'), findsOneWidget);
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(
          tester
              .widget<TextField>(find.byType(TextField).at(1))
              .controller!
              .text,
          '[unclosed',
        );
        await tester.ensureVisible(find.text('取消'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // Navigate back to Mine and enter merged Sync & Backup.
        await tester.tap(find.byType(InkCircleButton).first);
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('同步与备份'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('同步与备份'));
        await tester.pumpAndSettle();
        expect(find.text('同步与备份'), findsWidgets);
        expect(find.text('WebDAV 同步'), findsOneWidget);
        expect(find.text('本地备份'), findsOneWidget);
        expect(find.text('WebDAV 同步中心'), findsOneWidget);
        expect(find.textContaining('体验多端进度冲突决策弹窗'), findsNothing);
        expect(find.byTooltip('主题预设'), findsNothing);
        await tester.tap(find.text('本地备份'));
        await tester.pumpAndSettle();
        expect(find.text('导出备份'), findsOneWidget);

        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 1));
        await tester.runAsync(() => db.close());
      },
    );

    testWidgets('source management splits category/status filters and deletes sources', (tester) async {
      final db = AppDatabase.inMemory();
      final transport = OnlineFixtureTransport();
      final library = OnlineLibrary(db, SourceImporter(transport), {
        SourceEngineKind.legado: LegadoEngine(transport, AndroidSourceScriptRuntime()),
      });
      await tester.runAsync(() async {
        final cancel = SearchCancellation();
        final legadoPreview = await library.importer.preview(legadoFixture, cancel);
        final qingyuePreview = await library.importer.preview(qingyueHtml, cancel);
        await library.importSources([
          ...legadoPreview.sources,
          ...qingyuePreview.sources,
        ]);
        final sources = await library.sources();
        await library.setEnabled(sources.last.id, false);
      });

      appRouter.go('/settings/sources');
      await tester.pumpWidget(ProviderScope(overrides: [
        appDatabaseProvider.overrideWithValue(db),
        sourceTransportProvider.overrideWithValue(transport),
        platformBridgeProvider.overrideWithValue(_WidgetTestPlatformBridge()),
        rustCoreProvider.overrideWithValue(null),
        onlineLibraryProvider.overrideWithValue(library),
      ], child: const InkBoxApp()));
      await tester.pumpAndSettle();

      expect(find.text('书源类别'), findsOneWidget);
      expect(find.text('书源状态'), findsOneWidget);
      expect(find.text('已停用'), findsOneWidget);
      expect(find.text('Fixture Legado'), findsOneWidget);
      expect(find.text('Fixture Qingyue'), findsOneWidget);

      await tester.tap(find.text('Legado').last);
      await tester.pumpAndSettle();
      expect(find.text('Fixture Legado'), findsOneWidget);
      expect(find.text('Fixture Qingyue'), findsNothing);

      await tester.tap(find.text('全部').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('已停用'));
      await tester.pumpAndSettle();
      expect(find.text('Fixture Legado'), findsNothing);
      expect(find.text('Fixture Qingyue'), findsOneWidget);

      await tester.ensureVisible(find.text('删除'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.descendant(of: find.byType(FilledButton), matching: find.text('删除')));
      await tester.pumpAndSettle();
      expect(find.text('Fixture Qingyue'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(() => db.close());
    });
  });
}

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:drift/drift.dart' as drift;
import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_wash.dart';
import '../../core/widgets/md3_surface.dart';
import '../../core/widgets/menu_segments.dart';
import '../../core/widgets/ink_controls.dart';
import '../../data/db/app_database.dart';
import '../../data/ffi/rust_core_bridge.dart';
import '../../data/platform/platform_bridge.dart';
import '../../data/platform/library_storage.dart';
import '../../data/providers/app_providers.dart';
import '../bookshelf/book_annotations_page.dart';
import '../tts/tts_models.dart';
import '../tts/tts_playback_controller.dart';
import '../tts/tts_text_chunker.dart';
import 'book_paginator.dart';
import 'book_reader_settings.dart';
import 'bound_book_paper.dart';
import 'page_turn_painter.dart';
import 'reader_highlight_canvas.dart';
import 'reader_data.dart';
import 'reader_catalog_panel.dart';
import 'reader_highlight_editor.dart';
import 'reader_epub_extras_sheet.dart';
import 'reader_text_search.dart';
import 'reader_text_search_sheet.dart';

typedef ReaderReloadCallback =
    Future<void> Function({bool reloadToc, bool reloadChapter});

class ReaderBookAction {
  const ReaderBookAction({
    required this.label,
    required this.icon,
    required this.onSelected,
  });

  final String label;
  final InkIcon icon;
  final FutureOr<void> Function(
    BuildContext context,
    int chapterIndex,
    ReaderReloadCallback reload,
  ) onSelected;
}

/// Complete V1.0 Book Reader:
/// - Supports EPUB/TXT/PDF (Original + Smart Reflow)/MOBI/AZW3/FB2/MD
/// - 4 Page Turn Modes (Simulation Bezier Curl / Cover / Slide / Continuous Scroll + AutoScroll)
/// - Seamless preloaded cross-chapter page turning & animated tap/volume-key turns
/// - 9-Grid Custom Tap Zones + Volume Key Paging
/// - Interactive Text Highlighting / Underlining (`划线` & `想法`), Color Swatches, Handle Dragging
/// - Toggleable Per-Page Bookmarks (tap once to add & light up, tap again to cancel)
/// - Spacious TOC & Annotations panel (TXT rule/encoding settings live cleanly in BookDetailPage)
/// - Full TTS configuration integration (rate, pitch, language, engine, auto-turn, sleep timer)
class BookReaderPage extends ConsumerStatefulWidget {
  const BookReaderPage({
    super.key,
    required this.bookId,
    this.initialChapterIndex,
    this.initialCharOffset,
    this.data,
    this.catalogCover,
    this.catalogChapterEnabled,
    this.catalogChapterTrailing,
    this.sourceErrorActions,
    this.onSourceError,
    this.shelfAction,
    this.headerBookActions,
  });

  final int bookId;
  final int? initialChapterIndex;
  final int? initialCharOffset;
  final ReaderData? data;
  final Widget? catalogCover;
  final bool Function(int index)? catalogChapterEnabled;
  final Widget? Function(int index)? catalogChapterTrailing;
  final Widget? Function(Object error, VoidCallback? retry)? sourceErrorActions;
  final void Function(Object error, VoidCallback? retry)? onSourceError;
  final Widget? shelfAction;
  final List<ReaderBookAction> Function(BuildContext context)? headerBookActions;

  @override
  ConsumerState<BookReaderPage> createState() => _BookReaderPageState();
}

class _BookReaderPageState extends ConsumerState<BookReaderPage> {
  Book? _book;
  final Map<String, ReadableMedia> _bookFiles = {};
  List<BookChapterRef> _chapters = const [];
  LoadedBookChapter? _loadedChapter;
  List<BookPageSlice> _pages = const [];

  // Preloaded adjacent chapters so dragging/tapping across chapter boundaries is instant
  LoadedBookChapter? _prevChapter;
  List<BookPageSlice> _prevChapterPages = const [];
  LoadedBookChapter? _nextChapter;
  List<BookPageSlice> _nextChapterPages = const [];
  int _preloadGeneration = 0;

  int _chapterIdx = 0;
  int? _scrubChapterIdx;
  int _pageIdx = 0;
  int _anchorCharOffset = 0;
  bool _loading = true;
  Object? _loadError;
  Future<void> Function()? _retryLoad;
  bool _tocReversed = false;
  ReaderCatalogTab _indexTab = ReaderCatalogTab.chapters;

  bool _menuVisible = false;
  int _styleTab = 0;
  final _readerFrame = GlobalKey();
  final _nightControl = GlobalKey();
  ui.Image? _lastPaperFrame;
  Offset _inkOrigin = Offset.zero;
  bool _capturingPaper = false;
  String? _sheetTab; // null | toc | style | anim | more
  bool _ttsPlaying = false;
  bool _ttsExcerptOnly = false;
  bool _ttsPausedForSettings = false;
  bool _ttsNeedsPageSync = false;
  int _ttsScrollOffset = 0;
  int? _ttsPagedChapter;
  int? _ttsPagedEnd;
  late final TtsPlaybackController _ttsCtrl;
  BookPaperTheme _lastLightPaper = BookPaperTheme.white;
  double _readerBrightness = 0.55;
  bool _brightnessOverridden = false;
  bool _showBrightnessIndicator = false;
  Timer? _brightnessHideTimer;

  bool _autoScrolling = false;
  Timer? _autoScrollTimer;
  Timer? _scrollProgressTimer;
  int _autoScrollEndTicks = 0;
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _scrollHeader = GlobalKey();
  final PageTurnController _pageTurnCtrl = PageTurnController();
  final GlobalKey<ReaderHighlightCanvasState> _leftCanvasKey =
      GlobalKey<ReaderHighlightCanvasState>();
  final GlobalKey<ReaderHighlightCanvasState> _rightCanvasKey =
      GlobalKey<ReaderHighlightCanvasState>();
  bool _isDualSpread = false;

  // Interactive Highlight / Underline Selection & Inspection State
  List<Annotation> _annotations = const [];
  ({int start, int end, String text})? _activeSelection;
  Annotation? _inspectedAnnotation;
  bool _selectionActionsAtTop = false;
  String _selectedHighlightColor = kReaderHighlightColors.first;

  DateTime _sessionStart = DateTime.now();
  StreamSubscription<PlatformEvent>? _eventSub;
  Size? _lastViewport;
  EdgeInsets _lastSafePadding = EdgeInsets.zero;
  int _lastSettingsHash = 0;
  bool _scrollJumpingToEnd = false;
  bool _scrollChapterFitsViewport = false;
  bool _lastScrollBookmarked = false;
  late final AppDatabase _db;
  late final PlatformBridge _platform;
  late BookReaderSettings _progressSettings;

  @override
  void initState() {
    super.initState();
    _db = ref.read(appDatabaseProvider);
    _platform = ref.read(platformBridgeProvider);
    ref.listenManual(
      bookReaderSettingsProvider,
      (_, next) => _progressSettings = next,
      fireImmediately: true,
    );
    final initPaper = _progressSettings.paperTheme;
    if (!initPaper.isNight) {
      _lastLightPaper = initPaper;
    }
    _ttsCtrl = TtsPlaybackController(platform: _platform)
      ..addListener(_onTtsControllerChanged)
      ..onPageCompleted = _handleTtsPageCompleted
      ..onFallbackNotice = ((code) {
        if (mounted) _toast(context.l10n.ttsOnlineFallbackNotice);
      })
      ..onErrorNotice = ((code) {
        if (mounted) _toast(localizeError(context.l10n, code));
      })
      ..onSleepTimerExpired = (() {
        if (mounted) {
          setState(() => _ttsPlaying = false);
          _toast(context.l10n.ttsTimerExpiredToast);
        }
      });
    _sessionStart = DateTime.now();
    _scrollCtrl.addListener(_onScrollChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    });
    _initReader();
  }

  void _onTtsControllerChanged() {
    if (!mounted) return;
    setState(() {
      _ttsPlaying = _ttsCtrl.isActive;
      final range = _ttsCtrl.activeHighlightRange;
      if (range != null &&
          !_loading &&
          !_ttsNeedsPageSync &&
          _ttsPagedChapter == _chapterIdx &&
          _progressSettings.pageTurnMode != PageTurnMode.scroll &&
          _pages.isNotEmpty) {
        // A queue can span more leaves after rotating to a smaller viewport.
        final page = BookPaginator.findPageForOffset(_pages, range.start);
        _pageIdx = page ~/ _pageStep * _pageStep;
        _anchorCharOffset = range.start;
      }
    });
  }

  @override
  void dispose() {
    _lastPaperFrame?.dispose();
    _autoScrollTimer?.cancel();
    _scrollProgressTimer?.cancel();
    _brightnessHideTimer?.cancel();
    _scrollCtrl.removeListener(_onScrollChanged);
    _persistProgress(flushTime: true);
    widget.data?.dispose();
    _scrollCtrl.dispose();
    _eventSub?.cancel();
    _platform.setVolumeKeyPaging(false);
    _platform.setKeepScreenOn(false);
    if (_brightnessOverridden) {
      _platform.setScreenBrightness(null);
    }
    _ttsCtrl.removeListener(_onTtsControllerChanged);
    _ttsCtrl.dispose();
    for (final media in _bookFiles.values) {
      unawaited(media.close());
    }
    _bookFiles.clear();
    super.dispose();
  }

  void _onScrollChanged() {
    if (!mounted || _loading || _scrollJumpingToEnd) return;
    final settings = ref.read(bookReaderSettingsProvider);
    if (_isNativePdfBitmapMode ||
        settings.pageTurnMode != PageTurnMode.scroll) {
      return;
    }
    _anchorCharOffset = _currentScrollTextOffset();
    _scrollChapterFitsViewport = _scrollCtrl.position.maxScrollExtent <= 0;
    if (_ttsCtrl.isPaused) _ttsNeedsPageSync = true;
    if (_scrollProgressTimer?.isActive != true) {
      _scrollProgressTimer = Timer(const Duration(milliseconds: 350), () {
        if (mounted && !_loading) unawaited(_persistProgress());
      });
    }
    final hasBm = _bookmarksForPage(
      allAnnotations: _annotations,
      chapterIndex: _chapterIdx,
      scrollOffset: _anchorCharOffset,
    ).isNotEmpty;
    if (hasBm != _lastScrollBookmarked) {
      _lastScrollBookmarked = hasBm;
      setState(() {});
    }
  }

  void _reportLoadError(Object error, VoidCallback? retry) {
    if (widget.onSourceError == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onSourceError?.call(error, retry);
    });
  }

  Future<void> _initReader() async {
    try {
      await _initializeReader();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error;
        _retryLoad = _initReader;
      });
      _reportLoadError(error, _retryLoad);
    }
  }

  Future<void> _initializeReader({
    int? chapterOverride,
    int? offsetOverride,
  }) async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final online = await widget.data?.initialize();
    final entry = online?.book ?? await _db.findBookById(widget.bookId);
    if (!mounted) return;
    if (entry == null) {
      setState(() => _loading = false);
      return;
    }
    final book = await _readableBook(entry);
    if (!mounted) return;

    final settings = ref.read(bookReaderSettingsProvider);
    await _platform.setKeepScreenOn(settings.keepScreenOn);
    await _platform.setVolumeKeyPaging(settings.volumeKeyPaging);
    final initB = await _platform.getScreenBrightness();
    if (!mounted) return;
    if (initB != null && !_brightnessOverridden) {
      setState(() => _readerBrightness = initB.clamp(0.05, 1.0));
    }

    _eventSub ??= _platform.events.listen((ev) {
      if (!mounted) return;
      if (ev.type == 'volume_key') {
        final dir = ev.payload['direction'];
        if (dir == 'down') {
          _triggerTurnNext();
        } else if (dir == 'up') {
          _triggerTurnPrev();
        }
      }
    });

    final tocResult = online?.toc ?? await _loadLocalToc(book);
    if (!mounted) return;
    final chapters = tocResult.chapters;

    var requestedChapter = chapterOverride ?? widget.initialChapterIndex;
    var requestedOffset = offsetOverride ?? widget.initialCharOffset;
    if (online != null && chapterOverride != null) {
      final oldChapter = chapterOverride >= 0 && chapterOverride < _chapters.length
          ? _chapters[chapterOverride]
          : null;
      final aligned = resolveOnlineReloadPosition(
        sameEdition: _book?.contentHash == book.contentHash,
        previousChapterId: oldChapter?.href,
        previousOffset: offsetOverride ?? 0,
        newChapters: chapters,
        savedChapterIndex: book.currentChapterIndex,
        savedOffset: book.currentCharOffset,
      );
      requestedChapter = aligned.chapter;
      requestedOffset = aligned.offset;
    }
    final startCh = (requestedChapter ?? book.currentChapterIndex)
        .clamp(0, chapters.isEmpty ? 0 : chapters.length - 1);
    final startOffset =
        requestedOffset ?? (requestedChapter == null ? book.currentCharOffset : 0);
    _book = book;
    _chapters = chapters;
    _chapterIdx = startCh;
    _anchorCharOffset = startOffset;
    _annotations = await _db.getAnnotationsFor(book.contentHash);
    if (!mounted) return;

    await _loadChapter(startCh, initialOffset: startOffset);
  }

  Future<void> _reloadReader({
    bool reloadToc = false,
    bool reloadChapter = false,
  }) async {
    if (!mounted) return;
    final currentOffset =
        _pages.isNotEmpty && _pageIdx < _pages.length
        ? _pages[_pageIdx].startOffset
        : _anchorCharOffset;
    setState(() {
      _menuVisible = false;
      _sheetTab = null;
    });
    if (reloadToc) {
      try {
        await _initializeReader(
          chapterOverride: _chapterIdx,
          offsetOverride: currentOffset,
        );
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _loadError = error;
          _retryLoad = () => _reloadReader(reloadToc: true);
        });
        _reportLoadError(error, _retryLoad);
      }
      return;
    }
    if (reloadChapter) {
      await _loadChapter(_chapterIdx, initialOffset: currentOffset);
    }
  }

  Future<LoadedTocResult> _loadLocalToc(Book book) async {
    final tocRules = await _db.getTocRules();
    if (!mounted) return const LoadedTocResult(chapters: []);
    final forcedRule = tocRules
        .where((rule) => rule.id == book.tocRuleId)
        .firstOrNull;
    return BookContentLoader(
      rustCore: ref.read(rustCoreProvider),
      l10n: context.l10n,
    ).loadChapterToc(book, tocRules: tocRules, forcedRule: forcedRule);
  }

  Future<Book> _readableBook(Book entry) async {
    if (!LibraryStorage.isDocument(entry.filePath)) return entry;
    final previous = _bookFiles[entry.filePath];
    if (previous != null) return entry.copyWith(filePath: previous.path);
    try {
      final media = await ref
          .read(libraryStorageProvider)
          .open(entry.filePath, extension: entry.format);
      if (!mounted) {
        await media.close();
        return entry;
      }
      _bookFiles[entry.filePath] = media;
      return entry.copyWith(filePath: media.path);
    } catch (_) {
      return entry;
    }
  }

  Future<void> _refreshAnnotations() async {
    final book = _book;
    if (book == null) return;
    try {
      final list = await _db.getAnnotationsFor(book.contentHash);
      if (mounted) {
        setState(() => _annotations = list);
      }
    } catch (_) {}
  }

  Future<void> _openBookDetailFromReader() async {
    if (widget.data != null) {
      if (context.canPop() &&
          GoRouterState.of(context).extra == 'online-detail') {
        context.pop();
      } else {
        context.pushReplacement('/online/book/${widget.bookId}');
      }
      return;
    }
    final book = _book;
    if (book == null) return;
    final prevRuleId = book.tocRuleId;
    final prevEncoding = book.forcedEncoding;
    setState(() {
      _menuVisible = false;
      _sheetTab = null;
    });
    final chosen = await context.push<({int chapterIndex, int charOffset})>(
      '/book/${book.id}?fromReader=1',
    );
    if (!mounted) return;
    final fresh = await _db.findBookById(book.id);
    if (!mounted) return;
    if (fresh == null || fresh.isArchived) {
      _book = null;
      context.pop();
      return;
    }
    await _refreshAnnotations();

    final resolved = await _readableBook(fresh);
    if (!mounted) return;
    final tocChanged =
        fresh.tocRuleId != prevRuleId ||
        fresh.forcedEncoding != prevEncoding ||
        resolved.filePath != book.filePath;
    if (tocChanged) {
      await _reloadTocFromBook(
        resolved,
        targetChapter: chosen?.chapterIndex ?? _chapterIdx,
        initialOffset: chosen?.charOffset ?? 0,
      );
    } else {
      setState(() => _book = resolved);
      if (chosen != null) {
        await _loadChapter(
          chosen.chapterIndex,
          initialOffset: chosen.charOffset,
        );
      }
    }
  }

  Future<void> _reloadTocFromBook(
    Book fresh, {
    int? targetChapter,
    int initialOffset = 0,
  }) async {
    final tocRules = await _db.getTocRules();
    if (!mounted) return;
    final forcedRule = fresh.tocRuleId != null
        ? tocRules.where((r) => r.id == fresh.tocRuleId).firstOrNull
        : null;
    final loader = BookContentLoader(
      rustCore: ref.read(rustCoreProvider),
      l10n: context.l10n,
    );
    final tocResult = await loader.loadChapterToc(
      fresh,
      tocRules: tocRules,
      forcedRule: forcedRule,
    );
    if (!mounted) return;
    final nextIdx = (targetChapter ?? _chapterIdx).clamp(
      0,
      tocResult.chapters.isEmpty ? 0 : tocResult.chapters.length - 1,
    );
    setState(() {
      _book = fresh;
      _chapters = tocResult.chapters;
    });
    await _loadChapter(nextIdx, initialOffset: initialOffset);
  }

  void _clearSelectionAndInspector() {
    if (_activeSelection != null || _inspectedAnnotation != null) {
      setState(() {
        _activeSelection = null;
        _inspectedAnnotation = null;
      });
    }
  }

  Future<void> _loadChapter(
    int idx, {
    int initialOffset = 0,
    bool jumpEnd = false,
    bool alignScrollText = false,
  }) async {
    if (_book == null || _chapters.isEmpty) return;
    final clamped = idx.clamp(0, _chapters.length - 1);
    final gen = ++_preloadGeneration;
    setState(() {
      _loading = true;
      _loadError = null;
      _activeSelection = null;
      _inspectedAnnotation = null;
    });

    final settings = ref.read(bookReaderSettingsProvider);
    final LoadedBookChapter loaded;
    try {
      loaded = await _chapterContent(_book!, _chapters[clamped], settings);
    } catch (error) {
      if (!mounted || gen != _preloadGeneration) return;
      setState(() {
        _loading = false;
        _loadError = error;
        _retryLoad = () => _loadChapter(
          idx,
          initialOffset: initialOffset,
          jumpEnd: jumpEnd,
          alignScrollText: alignScrollText,
        );
      });
      _reportLoadError(error, _retryLoad);
      return;
    }
    if (!mounted || gen != _preloadGeneration) return;

    setState(() {
      _chapterIdx = clamped;
      _loadedChapter = loaded;
      _anchorCharOffset = jumpEnd
          ? BookPaginator.formatParagraphs(
              loaded.text,
              indent: settings.indentFirstLine,
            ).length
          : initialOffset;
      _pages = const [];
      _prevChapter = null;
      _prevChapterPages = const [];
      _nextChapter = null;
      _nextChapterPages = const [];
      _pageIdx = 0;
      _loading = false;
      _scrollJumpingToEnd =
          !_isNativePdfBitmapMode &&
          ref.read(bookReaderSettingsProvider).pageTurnMode ==
              PageTurnMode.scroll;
      _scrollChapterFitsViewport = false;
      _autoScrollEndTicks = 0;
    });
    if (_ttsCtrl.isPaused) _ttsNeedsPageSync = true;

    _resetScrollPositionAfterChapterLoad(
      jumpEnd: jumpEnd,
      initialOffset: initialOffset,
      alignScrollText: alignScrollText,
    );
    _persistProgress();
    unawaited(_preloadAdjacentChapters(gen));
  }

  void _resetScrollPositionAfterChapterLoad({
    required bool jumpEnd,
    int initialOffset = 0,
    bool alignScrollText = false,
  }) {
    final generation = _preloadGeneration;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _preloadGeneration) return;
      if (!_scrollCtrl.hasClients ||
          _progressSettings.pageTurnMode != PageTurnMode.scroll) {
        _scrollJumpingToEnd = false;
        return;
      }
      final maxExt = _scrollCtrl.position.maxScrollExtent;
      _scrollChapterFitsViewport = maxExt <= 0;
      double target = 0.0;
      final exactTarget = (alignScrollText || widget.data == null) &&
              initialOffset > 0 &&
              !jumpEnd
          ? _leftCanvasKey.currentState?.scrollOffsetToReveal(initialOffset)
          : null;
      if (jumpEnd) {
        target = maxExt;
      } else if (exactTarget != null) {
        target = exactTarget;
      } else if (initialOffset > 0 && maxExt > 0) {
        final settings = ref.read(bookReaderSettingsProvider);
        final formatted = BookPaginator.formatParagraphs(
          _loadedChapter?.text ?? '',
          indent: settings.indentFirstLine,
        );
        if (formatted.isNotEmpty) {
          target = (initialOffset / formatted.length) * maxExt;
        }
      }
      _scrollCtrl.jumpTo(target.clamp(0.0, maxExt));
      _scrollJumpingToEnd = false;
      _anchorCharOffset = exactTarget != null
          ? initialOffset
          : _currentScrollTextOffset();
      unawaited(_persistProgress());
    });
  }

  Future<void> _preloadAdjacentChapters(int gen) async {
    final book = _book;
    if (book == null || _chapters.isEmpty) return;
    final settings = ref.read(bookReaderSettingsProvider);

    LoadedBookChapter? loadedNext;
    LoadedBookChapter? loadedPrev;

    if (_chapterIdx + 1 < _chapters.length &&
        (_nextChapter == null || _nextChapter!.index != _chapterIdx + 1)) {
      try {
        loadedNext = await _chapterContent(
          book,
          _chapters[_chapterIdx + 1],
          settings,
          prefetch: true,
        );
      } catch (_) {}
    }
    if (!mounted || gen != _preloadGeneration) return;

    if (_chapterIdx > 0 &&
        (_prevChapter == null || _prevChapter!.index != _chapterIdx - 1)) {
      try {
        loadedPrev = await _chapterContent(
          book,
          _chapters[_chapterIdx - 1],
          settings,
          prefetch: true,
        );
      } catch (_) {}
    }
    if (!mounted || gen != _preloadGeneration) return;

    if (loadedNext != null || loadedPrev != null) {
      // A rotation or a change of binding can repaginate while a source is loading.
      final layoutSettings = ref.read(bookReaderSettingsProvider);
      setState(() {
        if (loadedNext != null) {
          _nextChapter = loadedNext;
          _nextChapterPages = _lastViewport != null
              ? _paginateText(
                  loadedNext.text,
                  _lastViewport!,
                  _lastSafePadding,
                  layoutSettings,
                )
              : const [];
        }
        if (loadedPrev != null) {
          _prevChapter = loadedPrev;
          _prevChapterPages = _lastViewport != null
              ? _paginateText(
                  loadedPrev.text,
                  _lastViewport!,
                  _lastSafePadding,
                  layoutSettings,
                )
              : const [];
        }
      });
    }
  }

  Future<LoadedBookChapter> _chapterContent(
    Book book,
    BookChapterRef chapter,
    BookReaderSettings settings, {
    bool prefetch = false,
  }) =>
      widget.data?.content(chapter, prefetch: prefetch) ??
      BookContentLoader(
        rustCore: ref.read(rustCoreProvider),
        l10n: context.l10n,
      ).loadChapterContent(book, chapter, settings);

  bool _computeIsDualSpread(Size viewport, BookReaderSettings settings) {
    if (_isNativePdfBitmapMode ||
        settings.pageTurnMode == PageTurnMode.scroll) {
      return false;
    }
    return switch (settings.pageLayoutMode) {
      BookPageLayoutMode.single => false,
      BookPageLayoutMode.dual => viewport.width >= kForcedDualMinWidth,
      BookPageLayoutMode.auto =>
        viewport.width >= kDualPageMinWidth && viewport.width > viewport.height,
    };
  }

  int get _pageStep => _isDualSpread ? 2 : 1;

  TextStyle _bodyStyle(BookReaderSettings settings) {
    final base = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    return base.copyWith(
      inherit: false,
      fontSize: settings.fontSize,
      fontWeight: MediaQuery.boldTextOf(context)
          ? FontWeight.bold
          : base.fontWeight,
      height: settings.lineHeight,
      color: settings.paperTheme.foreground,
    );
  }

  List<BookPageSlice> _paginateText(
    String text,
    Size viewport,
    EdgeInsets safePadding,
    BookReaderSettings settings,
  ) {
    final pageArea = safePadding.deflateSize(viewport);
    final dual = _computeIsDualSpread(viewport, settings);
    final double usableWidth;
    final double usableHeight;
    if (dual) {
      final layout = _SpreadLayout(
        pageArea,
        settings,
        MediaQuery.textScalerOf(context),
      );
      usableWidth = layout.textWidth;
      usableHeight = layout.textHeight;
    } else {
      final colWidth = math.min(pageArea.width, kMaxSingleReaderWidth);
      final bookWidth = settings.boundBook
          ? BoundBookPaper.horizontalMargin * 2 + 5
          : 0;
      final bookHeight = settings.boundBook
          ? BoundBookPaper.verticalMargin * 2 + 5
          : 0;
      usableWidth = math.max(
        1,
        colWidth - settings.horizontalPadding * 2 - bookWidth,
      );
      final leaf = _SingleLeafLayout(MediaQuery.textScalerOf(context));
      usableHeight = math.max(
        1,
        pageArea.height - leaf.reservedHeight - bookHeight,
      );
    }
    return BookPaginator.paginate(
      text: text,
      maxWidth: usableWidth,
      maxHeight: usableHeight,
      style: _bodyStyle(settings),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      indentParagraphs: settings.indentFirstLine,
      paragraphSpacing: settings.paragraphSpacing,
    );
  }

  void _ensurePaginated(
    Size viewport,
    EdgeInsets safePadding,
    BookReaderSettings settings,
  ) {
    final chapter = _loadedChapter;
    if (chapter == null) return;
    final dual = _computeIsDualSpread(viewport, settings);
    _isDualSpread = dual;
    final hash = Object.hash(
      chapter.index,
      chapter.text.length,
      settings.fontSize,
      settings.lineHeight,
      settings.paragraphSpacing,
      settings.horizontalPadding,
      settings.indentFirstLine,
      settings.pageLayoutMode,
      settings.boundBook,
      MediaQuery.textScalerOf(context),
      Localizations.maybeLocaleOf(context),
      _bodyStyle(settings),
      dual,
      viewport.width.round(),
      viewport.height.round(),
      safePadding.top.round(),
      safePadding.bottom.round(),
    );
    if (_pages.isNotEmpty &&
        _lastViewport == viewport &&
        _lastSafePadding == safePadding &&
        _lastSettingsHash == hash) {
      return;
    }
    _lastViewport = viewport;
    _lastSafePadding = safePadding;
    _lastSettingsHash = hash;
    final slices = _paginateText(chapter.text, viewport, safePadding, settings);
    // Keep the selected or spoken passage visible if it was on the far leaf.
    if (_pages.isNotEmpty) {
      final focus =
          _activeSelection?.start ??
          (_ttsPagedChapter == _chapterIdx && !_ttsNeedsPageSync
              ? _ttsCtrl.activeHighlightRange?.start
              : null);
      if (focus != null) _anchorCharOffset = focus;
    }
    _pages = slices;
    final rawIdx = BookPaginator.findPageForOffset(slices, _anchorCharOffset);
    _pageIdx = dual ? (rawIdx ~/ 2) * 2 : rawIdx;

    if (_prevChapter != null) {
      _prevChapterPages = _paginateText(
        _prevChapter!.text,
        viewport,
        safePadding,
        settings,
      );
    }
    if (_nextChapter != null) {
      _nextChapterPages = _paginateText(
        _nextChapter!.text,
        viewport,
        safePadding,
        settings,
      );
    }
  }

  Future<void> _persistProgress({bool flushTime = false}) async {
    final book = _book;
    if (book == null || _chapters.isEmpty) return;
    if (widget.data != null && (_loadError != null || _loadedChapter == null)) {
      return;
    }
    final settings = _progressSettings;
    final double chProgress;
    if (_isNativePdfBitmapMode) {
      chProgress = 1.0;
    } else if (settings.pageTurnMode == PageTurnMode.scroll) {
      final formatted = BookPaginator.formatParagraphs(
        _loadedChapter?.text ?? '',
        indent: settings.indentFirstLine,
      );
      if (_scrollChapterFitsViewport ||
          (widget.data == null &&
              !_scrollJumpingToEnd &&
              _scrollCtrl.hasClients &&
              _scrollCtrl.position.extentAfter <= 0.5)) {
        chProgress = 1.0;
      } else {
        chProgress = formatted.isEmpty
            ? 0.0
            : (_anchorCharOffset / formatted.length).clamp(0.0, 1.0);
      }
    } else {
      chProgress = _pages.isEmpty
          ? 0.0
          : (_pageIdx + _pageStep).clamp(0, _pages.length) / _pages.length;
    }
    final totalRatio = ((_chapterIdx + chProgress) / _chapters.length).clamp(
      0.0,
      1.0,
    );
    final deltaSec = flushTime
        ? DateTime.now().difference(_sessionStart).inSeconds.clamp(0, 7200)
        : 0;
    if (flushTime) _sessionStart = DateTime.now();

    try {
      final data = widget.data;
      if (data != null) {
        await data.saveProgress(
          _chapters[_chapterIdx],
          _anchorCharOffset,
          totalRatio,
        );
        return;
      }
      await _db.updateBookProgress(
        id: book.id,
        chapterIndex: _chapterIdx,
        charOffset: _anchorCharOffset,
        chapterTitle: _chapters[_chapterIdx].title,
        progressRatio: totalRatio,
        readingTimeDeltaSec: deltaSec,
      );
    } catch (_) {}
  }

  bool get _isNativePdfBitmapMode {
    return _book != null &&
        _book!.format.toUpperCase() == 'PDF' &&
        File(_book!.filePath).existsSync() &&
        !_progressSettings.pdfReflowMode;
  }

  bool get _canTurnNext {
    if (_isNativePdfBitmapMode) {
      return _chapterIdx + 1 < _chapters.length;
    }
    if (_pages.isEmpty) return _chapterIdx + 1 < _chapters.length;
    return _pageIdx + _pageStep < _pages.length ||
        _chapterIdx + 1 < _chapters.length;
  }

  bool get _canTurnPrev {
    if (_isNativePdfBitmapMode) {
      return _chapterIdx > 0;
    }
    if (_pages.isEmpty) return _chapterIdx > 0;
    return _pageIdx > 0 || _chapterIdx > 0;
  }

  void _triggerTurnNext() {
    if (_loading) return;
    _clearSelectionAndInspector();
    final settings = ref.read(bookReaderSettingsProvider);

    if (_isNativePdfBitmapMode) {
      if (_chapterIdx + 1 < _chapters.length) {
        _loadChapter(_chapterIdx + 1);
      } else {
        _toast(context.l10n.lastPageToast);
      }
      return;
    }

    if (settings.pageTurnMode == PageTurnMode.scroll) {
      _scrollPageBy(forward: true);
      return;
    }

    if (!_pageTurnCtrl.turnNext()) {
      if (!_pageTurnCtrl.isAnimating) {
        _commitTurnNext();
      }
    }
  }

  void _triggerTurnPrev() {
    if (_loading) return;
    _clearSelectionAndInspector();
    final settings = ref.read(bookReaderSettingsProvider);

    if (_isNativePdfBitmapMode) {
      if (_chapterIdx > 0) {
        _loadChapter(_chapterIdx - 1);
      } else {
        _toast(context.l10n.firstPageToast);
      }
      return;
    }

    if (settings.pageTurnMode == PageTurnMode.scroll) {
      _scrollPageBy(forward: false);
      return;
    }

    if (!_pageTurnCtrl.turnPrev()) {
      if (!_pageTurnCtrl.isAnimating) {
        _commitTurnPrev();
      }
    }
  }

  void _scrollPageBy({required bool forward}) {
    if (!_scrollCtrl.hasClients) {
      if (forward && _chapterIdx + 1 < _chapters.length) {
        _loadChapter(_chapterIdx + 1);
      } else if (!forward && _chapterIdx > 0) {
        _loadChapter(_chapterIdx - 1, jumpEnd: true);
      } else {
        _toast(
          forward ? context.l10n.lastPageToast : context.l10n.firstPageToast,
        );
      }
      return;
    }

    final pos = _scrollCtrl.position;
    final step = (pos.viewportDimension * 0.82).clamp(160.0, 900.0);
    if (forward) {
      if (pos.pixels >= pos.maxScrollExtent - 10) {
        if (_chapterIdx + 1 < _chapters.length) {
          _loadChapter(_chapterIdx + 1);
        } else {
          _toast(context.l10n.lastPageToast);
        }
      } else {
        final target = (pos.pixels + step).clamp(0.0, pos.maxScrollExtent);
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      if (pos.pixels <= 10) {
        if (_chapterIdx > 0) {
          _loadChapter(_chapterIdx - 1, jumpEnd: true);
        } else {
          _toast(context.l10n.firstPageToast);
        }
      } else {
        final target = (pos.pixels - step).clamp(0.0, pos.maxScrollExtent);
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _commitTurnNext() {
    final nextIdx = _pageIdx + _pageStep;
    if (_pages.isNotEmpty && nextIdx < _pages.length) {
      setState(() {
        _pageIdx = _isDualSpread ? (nextIdx ~/ 2) * 2 : nextIdx;
        _anchorCharOffset = _pages[_pageIdx].startOffset;
        _menuVisible = false;
        _sheetTab = null;
        _activeSelection = null;
        _inspectedAnnotation = null;
      });
      _persistProgress();
      _syncTtsAfterPageTurn();
      return;
    }

    if (_chapterIdx + 1 < _chapters.length) {
      if (_nextChapter != null &&
          _nextChapter!.index == _chapterIdx + 1 &&
          _nextChapterPages.isNotEmpty) {
        final gen = ++_preloadGeneration;
        setState(() {
          _prevChapter = _loadedChapter;
          _prevChapterPages = _pages;
          _chapterIdx++;
          _loadedChapter = _nextChapter;
          _pages = _nextChapterPages;
          _pageIdx = 0;
          _anchorCharOffset = _pages.first.startOffset;
          _nextChapter = null;
          _nextChapterPages = const [];
          _menuVisible = false;
          _sheetTab = null;
          _activeSelection = null;
          _inspectedAnnotation = null;
        });
        _persistProgress();
        unawaited(_preloadAdjacentChapters(gen));
        _syncTtsAfterPageTurn();
      } else {
        _loadChapter(_chapterIdx + 1).then((_) {
          if (mounted) _syncTtsAfterPageTurn();
        });
      }
      return;
    }

    _toast(context.l10n.lastPageToast);
  }

  void _commitTurnPrev() {
    if (_pages.isNotEmpty && _pageIdx > 0) {
      final rawPrev = (_pageIdx - _pageStep).clamp(0, _pages.length - 1);
      final targetIdx = _isDualSpread ? (rawPrev ~/ 2) * 2 : rawPrev;
      setState(() {
        _pageIdx = targetIdx;
        _anchorCharOffset = _pages[_pageIdx].startOffset;
        _menuVisible = false;
        _sheetTab = null;
        _activeSelection = null;
        _inspectedAnnotation = null;
      });
      _persistProgress();
      _syncTtsAfterPageTurn();
      return;
    }

    if (_chapterIdx > 0) {
      if (_prevChapter != null &&
          _prevChapter!.index == _chapterIdx - 1 &&
          _prevChapterPages.isNotEmpty) {
        final gen = ++_preloadGeneration;
        final rawLast = _prevChapterPages.length - 1;
        final targetLast = _isDualSpread ? (rawLast ~/ 2) * 2 : rawLast;
        setState(() {
          _nextChapter = _loadedChapter;
          _nextChapterPages = _pages;
          _chapterIdx--;
          _loadedChapter = _prevChapter;
          _pages = _prevChapterPages;
          _pageIdx = targetLast;
          _anchorCharOffset = _pages[_pageIdx].startOffset;
          _prevChapter = null;
          _prevChapterPages = const [];
          _menuVisible = false;
          _sheetTab = null;
          _activeSelection = null;
          _inspectedAnnotation = null;
        });
        _persistProgress();
        unawaited(_preloadAdjacentChapters(gen));
        _syncTtsAfterPageTurn();
      } else {
        _loadChapter(_chapterIdx - 1, jumpEnd: true).then((_) {
          if (mounted) _syncTtsAfterPageTurn();
        });
      }
      return;
    }

    _toast(context.l10n.firstPageToast);
  }

  bool _tryInterceptCanvasTap(Offset globalPosition) {
    if (_menuVisible) return false;
    if (_activeSelection != null) {
      setState(() => _activeSelection = null);
      return true;
    }
    if (_leftCanvasKey.currentState?.tryHandleTapAtGlobal(globalPosition) ==
            true ||
        _rightCanvasKey.currentState?.tryHandleTapAtGlobal(globalPosition) ==
            true) {
      return true;
    }
    if (_inspectedAnnotation != null) {
      setState(() => _inspectedAnnotation = null);
      return true;
    }
    return false;
  }

  void _handleTapNormalized(double nx, double ny) {
    if (_menuVisible) {
      setState(() {
        _menuVisible = false;
        _sheetTab = null;
      });
      return;
    }
    if (_activeSelection != null || _inspectedAnnotation != null) {
      _clearSelectionAndInspector();
      return;
    }
    final settings = ref.read(bookReaderSettingsProvider);
    final action = settings.resolveTapAction(nx, ny);
    switch (action) {
      case TapZoneAction.prevPage:
        _triggerTurnPrev();
      case TapZoneAction.nextPage:
        _triggerTurnNext();
      case TapZoneAction.toggleMenu:
        setState(() {
          _menuVisible = true;
          _sheetTab = null;
        });
      case TapZoneAction.bookmark:
        _togglePageBookmark();
      case TapZoneAction.tts:
        _toggleTts();
    }
  }

  // --- Per-Page Toggleable Bookmarks ---

  int _currentScrollTextOffset() {
    if (widget.data == null && _scrollCtrl.hasClients) {
      final offset = _leftCanvasKey.currentState?.textOffsetAtScrollTop(
        _scrollCtrl.offset,
      );
      if (offset != null) return offset;
    }
    final settings = ref.read(bookReaderSettingsProvider);
    final formatted = BookPaginator.formatParagraphs(
      _loadedChapter?.text ?? '',
      indent: settings.indentFirstLine,
    );
    if (formatted.isEmpty || !_scrollCtrl.hasClients) return _anchorCharOffset;
    final maxExt = _scrollCtrl.position.maxScrollExtent;
    if (maxExt <= 0) return 0;
    final ratio = (_scrollCtrl.offset / maxExt).clamp(0.0, 1.0);
    return (ratio * formatted.length).round().clamp(0, formatted.length);
  }

  bool _canStartScrollBookmarkPull(Offset pointer) {
    if (_scrollCtrl.hasClients && _scrollCtrl.position.extentBefore == 0) {
      return true;
    }
    final header =
        _scrollHeader.currentContext?.findRenderObject() as RenderBox?;
    return header != null &&
        header.size.contains(header.globalToLocal(pointer));
  }

  List<Annotation> _bookmarksForPage({
    required List<Annotation> allAnnotations,
    required int chapterIndex,
    List<BookPageSlice>? pages,
    int? pageIndex,
    int? scrollOffset,
    int pageCount = 1,
  }) {
    final chBookmarks = allAnnotations
        .where(
          (a) =>
              !a.isDeleted &&
              a.kind == 'bookmark' &&
              a.chapterIndex == chapterIndex,
        )
        .toList();
    if (chBookmarks.isEmpty) return const [];

    if (scrollOffset != null) {
      return chBookmarks.where((a) {
        final off = ParsedAnnotationLocator.parse(a.locator).startOffset;
        return (off - scrollOffset).abs() <= 320;
      }).toList();
    }
    if (pages != null && pages.isNotEmpty && pageIndex != null) {
      return chBookmarks.where((a) {
        final off = ParsedAnnotationLocator.parse(a.locator).startOffset;
        final bmPage = BookPaginator.findPageForOffset(pages, off);
        return bmPage >= pageIndex && bmPage < pageIndex + pageCount;
      }).toList();
    }
    return chBookmarks;
  }

  Future<void> _togglePageBookmark() async {
    final book = _book;
    if (book == null || _loading || _chapters.isEmpty) return;
    final chapter = _chapterIdx;
    final settings = ref.read(bookReaderSettingsProvider);
    final pdf = _isNativePdfBitmapMode;
    final pages = pdf ? null : _pages;
    final pageIndex = _pageIdx;
    final pageCount = _pageStep;
    final isScroll = !pdf && settings.pageTurnMode == PageTurnMode.scroll;

    final int targetOffset;
    final String rawPageText;
    if (isScroll) {
      final formatted = BookPaginator.formatParagraphs(
        _loadedChapter?.text ?? '',
        indent: settings.indentFirstLine,
      );
      targetOffset = _currentScrollTextOffset();
      final subStart = targetOffset.clamp(0, formatted.length);
      final subEnd = (subStart + 60).clamp(subStart, formatted.length);
      rawPageText = formatted.substring(subStart, subEnd);
    } else if (pages != null && pages.isNotEmpty) {
      targetOffset = pages[pageIndex].startOffset;
      rawPageText = pages[pageIndex].text;
    } else {
      targetOffset = _anchorCharOffset;
      rawPageText = _loadedChapter?.text ?? '';
    }

    final cleaned = rawPageText.replaceAll('\n', ' ').trim();
    final snippet = cleaned.length > 48
        ? '${cleaned.substring(0, 48)}...'
        : (cleaned.isEmpty ? _chapters[chapter].title : cleaned);
    final mediaKind = widget.data == null ? 'book' : 'online';
    final added = await _db.transaction(() async {
      final existing = _bookmarksForPage(
        allAnnotations: await _db.getAnnotationsFor(book.contentHash),
        chapterIndex: chapter,
        pages: pages,
        pageIndex: pageIndex,
        scrollOffset: isScroll ? targetOffset : null,
        pageCount: pageCount,
      );
      if (existing.isNotEmpty) {
        for (final annotation in existing) {
          await _db.softDeleteAnnotation(annotation.uuid);
        }
        return false;
      }
      await _db.upsertAnnotation(
        AnnotationsCompanion.insert(
          uuid: 'bm_${book.contentHash}_${chapter}_$targetOffset',
          contentHash: book.contentHash,
          mediaKind: mediaKind,
          kind: 'bookmark',
          chapterIndex: drift.Value(chapter),
          locator: 'ch:$chapter;off:$targetOffset',
          excerpt: drift.Value(snippet),
          noteText: const drift.Value(''),
          isDeleted: const drift.Value(false),
          updatedAtMs: DateTime.now().millisecondsSinceEpoch,
        ),
      );
      return true;
    });
    if (!mounted) return;
    await _refreshAnnotations();
    if (mounted) {
      _toast(
        added
            ? context.l10n.bookmarkAddedToast
            : context.l10n.bookmarkRemovedToast,
      );
    }
  }

  // --- Interactive Highlight / Underline (`划线`) & Notes ---

  void _startToolbarHighlightSelection() {
    if (_isNativePdfBitmapMode) {
      _toast(context.l10n.pdfBitmapNoHighlightToast);
      return;
    }
    final settings = ref.read(bookReaderSettingsProvider);
    final isScroll = settings.pageTurnMode == PageTurnMode.scroll;

    String targetText = '';
    int baseOff = 0;
    if (isScroll) {
      final formatted = BookPaginator.formatParagraphs(
        _loadedChapter?.text ?? '',
        indent: settings.indentFirstLine,
      );
      baseOff = _currentScrollTextOffset().clamp(
        0,
        formatted.isEmpty ? 0 : formatted.length - 1,
      );
      final endWindow = (baseOff + 240).clamp(baseOff, formatted.length);
      targetText = formatted.substring(baseOff, endWindow);
    } else if (_pages.isNotEmpty) {
      final slice = !_pages[_pageIdx].isPlaceholder
          ? _pages[_pageIdx]
          : (_isDualSpread &&
                    _pageIdx + 1 < _pages.length &&
                    !_pages[_pageIdx + 1].isPlaceholder
                ? _pages[_pageIdx + 1]
                : null);
      if (slice != null) {
        baseOff = slice.startOffset;
        targetText = slice.text;
      }
    }

    if (targetText.trim().isEmpty) {
      _toast(context.l10n.noHighlightableTextToast);
      return;
    }

    final initial = ReaderHighlightCanvas.selectInitialClause(targetText);
    var ls = initial.localStart;
    var le = initial.localEnd;
    while (ls < le - 1 && targetText[ls].trim().isEmpty) {
      ls++;
    }
    while (le > ls + 1 && targetText[le - 1].trim().isEmpty) {
      le--;
    }
    final excerpt = targetText.substring(ls, le);
    _selectionActionsAtTop = false;
    _activateSelection(baseOff + ls, baseOff + le, excerpt);
  }

  void _positionSelectionActions(Offset point) {
    final surface = _readerFrame.currentContext?.findRenderObject();
    if (surface is RenderBox && surface.hasSize) {
      _selectionActionsAtTop =
          surface.globalToLocal(point).dy > surface.size.height * .65;
    }
  }

  void _activateSelection(int s, int e, String txt) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _menuVisible = false;
      _sheetTab = null;
      _inspectedAnnotation = null;
      _activeSelection = (start: s, end: e, text: txt);
    });
  }

  void _activateHighlightInspector(Annotation ann) {
    if (!mounted || _inspectedAnnotation != null) return;
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _menuVisible = false;
      _sheetTab = null;
      _activeSelection = null;
      _inspectedAnnotation = ann;
    });
    unawaited(_editHighlight());
  }

  Future<void> _editHighlight({bool focusNote = false}) async {
    final book = _book;
    final chapter = _chapterIdx;
    final selection = _activeSelection;
    if (book == null || (selection == null && _inspectedAnnotation == null)) {
      return;
    }
    final existing =
        _inspectedAnnotation ??
        _annotations.where((a) {
          if (a.isDeleted ||
              a.chapterIndex != chapter ||
              a.kind == 'bookmark') {
            return false;
          }
          final loc = ParsedAnnotationLocator.parse(a.locator);
          return loc.startOffset == selection!.start &&
              loc.endOffset == selection.end;
        }).firstOrNull;
    final excerpt = selection?.text.trim() ?? existing!.excerpt;
    final result = await editReaderHighlight(
      _readerFrame.currentContext ?? context,
      excerpt: excerpt,
      color: existing?.colorHex ?? _selectedHighlightColor,
      note: existing?.noteText ?? '',
      existing: existing != null,
      focusNote: focusNote,
    );
    if (!mounted) return;
    _clearSelectionAndInspector();
    if (result == null) return;
    final l10n = context.l10n;
    try {
      switch (result.action) {
        case HighlightAction.copy:
          await Clipboard.setData(ClipboardData(text: excerpt));
          if (mounted) _toast(l10n.copiedToast);
          return;
        case HighlightAction.listen:
          await _speakArbitraryText(excerpt);
          return;
        case HighlightAction.delete:
          if (existing == null) return;
          await _db.softDeleteAnnotation(existing.uuid);
          await _refreshAnnotations();
          if (mounted) _toast(l10n.highlightDeletedToast);
        case HighlightAction.save:
          final now = DateTime.now().millisecondsSinceEpoch;
          final locator =
              existing?.locator ??
              'ch:$chapter;off:${selection!.start};end:${selection.end}';
          await _db.upsertAnnotation(
            AnnotationsCompanion.insert(
              uuid:
                  existing?.uuid ??
                  'hl_${book.id}_${now}_${selection!.start}_${selection.end}',
              contentHash: book.contentHash,
              mediaKind: widget.data == null ? 'book' : 'online',
              kind: result.note.isEmpty ? 'highlight' : 'note',
              chapterIndex: drift.Value(chapter),
              locator: locator,
              excerpt: drift.Value(excerpt),
              noteText: drift.Value(result.note),
              colorHex: drift.Value(result.color),
              updatedAtMs: now,
              isDeleted: const drift.Value(false),
            ),
          );
          _selectedHighlightColor = result.color;
          await _refreshAnnotations();
          if (mounted) {
            _toast(
              result.note.isEmpty
                  ? l10n.highlightSavedToast
                  : l10n.noteSavedToast,
            );
          }
      }
    } catch (error) {
      if (mounted) _toast(localizeError(l10n, error));
    }
  }

  // --- TTS Voice Reading & Sleep Timer ---

  Future<void> _stopTtsPlayback({String? message}) async {
    _ttsExcerptOnly = false;
    _ttsPausedForSettings = false;
    _ttsPagedChapter = null;
    _ttsPagedEnd = null;
    await _ttsCtrl.stop();
    if (mounted) {
      setState(() => _ttsPlaying = false);
      if (message != null) _toast(message);
    }
  }

  void _handleTtsPageCompleted() {
    if (!mounted ||
        !_ttsPlaying ||
        _ttsCtrl.isPaused ||
        _ttsPausedForSettings) {
      return;
    }
    if (_ttsExcerptOnly) {
      unawaited(_stopTtsPlayback());
      return;
    }
    final curSettings = ref.read(bookReaderSettingsProvider);
    final ttsCfg = ref.read(ttsConfigProvider);
    final isScroll =
        !_isNativePdfBitmapMode &&
        curSettings.pageTurnMode == PageTurnMode.scroll;

    final end = _ttsPagedEnd;
    if (!isScroll &&
        _ttsPagedChapter == _chapterIdx &&
        end != null &&
        _pages.isNotEmpty &&
        curSettings.ttsAutoTurnPage) {
      final lastVisible = math.min(_pageIdx + _pageStep, _pages.length) - 1;
      if (end < _pages.last.endOffset && end != _pages[lastVisible].endOffset) {
        // The former queue ended inside a newly sized leaf. Continue at its
        // first unread character instead of repeating or skipping that leaf.
        final page = _pages.indexWhere(
          (slice) => slice.startOffset + slice.text.length > end,
        );
        if (page >= 0) {
          setState(() {
            _pageIdx = page ~/ _pageStep * _pageStep;
            _anchorCharOffset = end;
          });
          unawaited(_speakCurrentPage(fromOffset: end));
          return;
        }
      }
    }

    if (ttsCfg.sleepAtChapterEnd) {
      if (isScroll) {
        final formatted = BookPaginator.formatParagraphs(
          _loadedChapter?.text ?? '',
          indent: curSettings.indentFirstLine,
        );
        if (_nextScrollChunkEnd(formatted, _ttsScrollOffset) >=
            formatted.length) {
          unawaited(
            _stopTtsPlayback(message: context.l10n.ttsSleepChapterDoneToast),
          );
          return;
        }
      } else if (_pageIdx + _pageStep >= _pages.length) {
        unawaited(
          _stopTtsPlayback(message: context.l10n.ttsSleepChapterDoneToast),
        );
        return;
      }
    }

    if (isScroll) {
      unawaited(_advanceScrollTts(curSettings));
    } else if (curSettings.ttsAutoTurnPage && _canTurnNext) {
      _commitTurnNext();
    } else {
      unawaited(_stopTtsPlayback());
    }
  }

  Future<void> _openTtsSettingsFromReader() async {
    final wasPlaying = _ttsPlaying && !_ttsCtrl.isPaused;
    if (wasPlaying) {
      _ttsPausedForSettings = true;
      await _ttsCtrl.pause();
    }
    if (!mounted) return;
    await context.push('/mine/tts-settings');
    if (!mounted) return;
    _ttsPausedForSettings = false;
    if (wasPlaying && _ttsPlaying) {
      final settings = ref.read(bookReaderSettingsProvider);
      _ttsCtrl.armSleepTimer(settings.ttsSleepTimerMinutes);
      if (!_ttsExcerptOnly) {
        await _speakCurrentPage();
      } else {
        await _stopTtsPlayback();
      }
    }
  }

  void _syncTtsAfterPageTurn() {
    if (!_ttsPlaying || _ttsExcerptOnly) return;
    if (_ttsCtrl.isPaused) {
      _ttsNeedsPageSync = true;
    } else {
      unawaited(_speakCurrentPage());
    }
  }

  Future<void> _toggleTtsPause() async {
    if (!_ttsCtrl.isPaused) {
      await _ttsCtrl.pause();
    } else if (_ttsNeedsPageSync && !_ttsExcerptOnly) {
      final settings = ref.read(bookReaderSettingsProvider);
      if (settings.pageTurnMode == PageTurnMode.scroll) {
        _ttsScrollOffset = _currentScrollTextOffset();
      }
      await _speakCurrentPage();
    } else {
      await _ttsCtrl.resume();
    }
  }

  Future<void> _toggleTts() async {
    if (_ttsPlaying || _ttsCtrl.isActive) {
      await _stopTtsPlayback(message: context.l10n.ttsStoppedToast);
    } else {
      final settings = ref.read(bookReaderSettingsProvider);
      final l10n = context.l10n;
      final isScroll =
          !_isNativePdfBitmapMode &&
          settings.pageTurnMode == PageTurnMode.scroll;
      if (isScroll) {
        _ttsScrollOffset = _currentScrollTextOffset();
      }
      setState(() {
        _ttsPlaying = true;
        _ttsExcerptOnly = false;
      });
      _ttsCtrl.armSleepTimer(settings.ttsSleepTimerMinutes);
      final ok = await _speakCurrentPage();
      if (!mounted) return;
      if (ok) {
        _toast(l10n.ttsStartedToast);
      } else {
        await _stopTtsPlayback(message: l10n.ttsUnavailableToast);
      }
    }
  }

  Future<void> _speakArbitraryText(String rawText) async {
    final chunks = TtsTextChunker.split(rawText.replaceAll('\n', ' ').trim());
    if (chunks.isEmpty) return;
    final settings = ref.read(bookReaderSettingsProvider);
    final ttsCfg = ref.read(ttsConfigProvider);
    setState(() {
      _ttsPlaying = true;
      _ttsExcerptOnly = true;
    });
    _ttsCtrl.armSleepTimer(settings.ttsSleepTimerMinutes);
    final ok = await _ttsCtrl.startChunks(
      chunks,
      readerSettings: settings,
      ttsConfig: ttsCfg,
      excerptOnly: true,
    );
    if (!mounted) return;
    if (!ok) {
      await _stopTtsPlayback(message: context.l10n.ttsUnavailableToast);
    }
  }

  int _nextScrollChunkEnd(String formatted, int from) {
    if (from >= formatted.length) return formatted.length;
    final maxEnd = (from + 700).clamp(from, formatted.length);
    if (maxEnd >= formatted.length) return formatted.length;
    final slice = formatted.substring(from, maxEnd);
    final idx = slice.lastIndexOf(RegExp(r'[。！？\n]'));
    if (idx >= 120) return from + idx + 1;
    return maxEnd;
  }

  Future<void> _advanceScrollTts(BookReaderSettings curSettings) async {
    final formatted = BookPaginator.formatParagraphs(
      _loadedChapter?.text ?? '',
      indent: curSettings.indentFirstLine,
    );
    final nextStart = _nextScrollChunkEnd(formatted, _ttsScrollOffset);
    if (nextStart < formatted.length) {
      _ttsScrollOffset = nextStart;
      if (_scrollCtrl.hasClients && formatted.isNotEmpty) {
        final maxExt = _scrollCtrl.position.maxScrollExtent;
        if (maxExt > 0) {
          final target = ((_ttsScrollOffset / formatted.length) * maxExt).clamp(
            0.0,
            maxExt,
          );
          unawaited(
            _scrollCtrl.animateTo(
              target,
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
            ),
          );
        }
      }
      if (!_ttsCtrl.isPaused) await _speakCurrentPage();
    } else if (curSettings.ttsAutoTurnPage &&
        _chapterIdx + 1 < _chapters.length) {
      _ttsScrollOffset = 0;
      await _loadChapter(_chapterIdx + 1);
      if (mounted && _ttsPlaying && !_ttsCtrl.isPaused) {
        await _speakCurrentPage();
      }
    } else {
      await _stopTtsPlayback();
    }
  }

  List<TtsSentenceChunk> _buildCurrentPageChunks(
    BookReaderSettings settings, {
    int fromOffset = 0,
  }) {
    final isScroll =
        !_isNativePdfBitmapMode && settings.pageTurnMode == PageTurnMode.scroll;
    if (isScroll) {
      final formatted = BookPaginator.formatParagraphs(
        _loadedChapter?.text ?? '',
        indent: settings.indentFirstLine,
      );
      if (formatted.isEmpty) return const [];
      final s = _ttsScrollOffset.clamp(0, formatted.length - 1);
      final e = _nextScrollChunkEnd(formatted, s);
      return TtsTextChunker.split(formatted.substring(s, e), baseOffset: s);
    }
    if (_pages.isNotEmpty) {
      final chunks = <TtsSentenceChunk>[];
      final limit = math.min(_pageIdx + _pageStep, _pages.length);
      for (final leaf in _pages.getRange(_pageIdx, limit)) {
        final start = (fromOffset - leaf.startOffset).clamp(
          0,
          leaf.text.length,
        );
        if (leaf.isPlaceholder || start == leaf.text.length) continue;
        final speech = TtsTextChunker.split(
          leaf.text.substring(start),
          baseOffset: leaf.startOffset + start,
        );
        for (final part in speech) {
          chunks.add(
            TtsSentenceChunk(
              index: chunks.length,
              startOffset: part.startOffset,
              endOffset: part.endOffset,
              text: part.text,
            ),
          );
        }
      }
      return chunks;
    }
    final raw = _loadedChapter?.text ?? '';
    return TtsTextChunker.split(raw);
  }

  Future<bool> _speakCurrentPage({int fromOffset = 0}) async {
    final settings = ref.read(bookReaderSettingsProvider);
    final paged =
        !_isNativePdfBitmapMode && settings.pageTurnMode != PageTurnMode.scroll;
    if (paged && _pages.isEmpty) {
      final generation = _preloadGeneration;
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted ||
          generation != _preloadGeneration ||
          !_ttsPlaying ||
          _pages.isEmpty) {
        return false;
      }
    }
    final ttsCfg = ref.read(ttsConfigProvider);
    final chunks = _buildCurrentPageChunks(settings, fromOffset: fromOffset);
    if (chunks.isEmpty) return false;
    _ttsPagedChapter = paged ? _chapterIdx : null;
    _ttsPagedEnd = paged
        ? _pages[math.min(_pageIdx + _pageStep, _pages.length) - 1].endOffset
        : null;
    _ttsNeedsPageSync = false;
    return _ttsCtrl.startChunks(
      chunks,
      readerSettings: settings,
      ttsConfig: ttsCfg,
    );
  }

  void _toggleAutoScroll() {
    if (_autoScrolling) {
      _autoScrollTimer?.cancel();
      setState(() => _autoScrolling = false);
    } else {
      _setPageTurnMode(PageTurnMode.scroll);
      setState(() {
        _autoScrolling = true;
        _autoScrollEndTicks = 0;
        _menuVisible = false;
        _sheetTab = null;
      });
      _autoScrollTimer = Timer.periodic(const Duration(milliseconds: 50), (_) {
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        if (!_scrollCtrl.hasClients ||
            _loading ||
            _scrollJumpingToEnd ||
            _menuVisible ||
            _activeSelection != null ||
            _inspectedAnnotation != null ||
            ModalRoute.of(context)?.isCurrent == false ||
            (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
          return;
        }
        final speed = ref.read(bookReaderSettingsProvider).autoScrollSpeed;
        final position = _scrollCtrl.position;
        final end = position.maxScrollExtent;
        if (position.pixels < end) {
          _autoScrollEndTicks = 0;
          _scrollCtrl.jumpTo((position.pixels + speed * 0.05).clamp(0.0, end));
        } else {
          final holdDistance = end <= 0 ? position.viewportDimension : 0.0;
          if (++_autoScrollEndTicks * speed * 0.05 < holdDistance) return;
          if (_chapterIdx + 1 < _chapters.length) {
            unawaited(_loadChapter(_chapterIdx + 1));
          } else {
            _autoScrollTimer?.cancel();
            setState(() => _autoScrolling = false);
            _toast(context.l10n.autoScrollReachedEnd);
          }
        }
      });
    }
  }

  void _setPageTurnMode(PageTurnMode mode) {
    final previous = ref.read(bookReaderSettingsProvider).pageTurnMode;
    if (mode == previous) return;
    if (mode == PageTurnMode.scroll) {
      _scrollJumpingToEnd = true;
      _resetScrollPositionAfterChapterLoad(
        jumpEnd: false,
        initialOffset: _anchorCharOffset,
      );
    } else if (previous == PageTurnMode.scroll) {
      _pages = const [];
      if (_autoScrolling) {
        _autoScrollTimer?.cancel();
        setState(() => _autoScrolling = false);
      }
    }
    unawaited(
      ref
          .read(bookReaderSettingsProvider.notifier)
          .update((settings) => settings.copyWith(pageTurnMode: mode)),
    );
  }

  Future<void> _exportNotesMarkdown() async {
    final book = _book;
    if (book == null) return;
    final l10n = context.l10n;
    final notes = await _db.getAnnotationsFor(book.contentHash);
    final buf = StringBuffer()
      ..writeln('# ${book.title}')
      ..writeln('> ${localizedAuthor(l10n, book.author)}\n');
    for (final n in notes) {
      buf.writeln(
        '- **${l10n.chapterLabelShort(n.chapterIndex + 1)}**：${n.excerpt}',
      );
      if (n.noteText.isNotEmpty) {
        buf.writeln('  - ${l10n.notePrefix(n.noteText)}');
      }
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    _toast(l10n.exportNotesSuccess(notes.length));
  }

  void _handleBrightnessDelta(double deltaY, double viewportHeight) {
    _brightnessHideTimer?.cancel();
    final span = (viewportHeight * 0.65).clamp(240.0, 520.0);
    final next = (_readerBrightness - deltaY / span).clamp(0.02, 1.0);
    setState(() {
      _readerBrightness = next;
      _brightnessOverridden = true;
      _showBrightnessIndicator = true;
    });
    unawaited(_platform.setScreenBrightness(next));
  }

  void _scheduleHideBrightnessHud() {
    _brightnessHideTimer?.cancel();
    _brightnessHideTimer = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) {
        setState(() => _showBrightnessIndicator = false);
      }
    });
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
          shape: const StadiumBorder(),
          margin: EdgeInsets.fromLTRB(24, 0, 24, _menuVisible ? 168 : 112),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  Widget _buildPageWidget(
    BookPageSlice slice,
    BookReaderSettings settings,
    int totalPages,
    List<Annotation> allAnnotations, {
    required List<BookPageSlice> chapterPages,
    required Color accentColor,
    int? chapterIndexOverride,
    String? chapterTitleOverride,
    bool interactive = false,
    GlobalKey<ReaderHighlightCanvasState>? canvasKey,
    _SpreadLayout? spread,
    bool leftLeaf = true,
  }) {
    final l10n = context.l10n;
    final paper = settings.paperTheme;
    final isDarkPaper = paper.background.computeLuminance() < 0.25;
    final chIdx = chapterIndexOverride ?? _chapterIdx;
    final chapterTitle =
        chapterTitleOverride ??
        (_chapters.isNotEmpty ? _chapters[chIdx].title : '');
    final safeTotal = totalPages <= 0 ? 1 : totalPages;
    final overallPct = _chapters.isEmpty
        ? 0.0
        : ((chIdx + (slice.pageIndex + 1) / safeTotal) / _chapters.length * 100)
              .clamp(0.0, 100.0);

    final chapterHighlights = allAnnotations
        .where(
          (a) =>
              !a.isDeleted &&
              a.chapterIndex == chIdx &&
              (a.kind == 'highlight' || a.kind == 'note'),
        )
        .toList();
    final pageHasBookmark = _bookmarksForPage(
      allAnnotations: allAnnotations,
      chapterIndex: chIdx,
      pages: chapterPages,
      pageIndex: slice.pageIndex,
    ).isNotEmpty;

    final bound = settings.boundBook;
    final boundSpread = bound && spread != null;
    final single = _SingleLeafLayout(MediaQuery.textScalerOf(context));
    final heading = !bound
        ? chapterTitle
        : boundSpread
        ? (leftLeaf ? _book?.title ?? '' : chapterTitle)
        : [
            _book?.title,
            chapterTitle,
          ].whereType<String>().where((text) => text.isNotEmpty).join(' · ');
    final headingText = Text(
      heading,
      textAlign: bound ? TextAlign.center : null,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontFamily: bound ? inkTitleFont : null,
        fontSize: boundSpread ? 12 : 11,
        color: paper.secondary,
      ),
    );
    final folio = boundFolio(
      slice.pageIndex + 1,
      Localizations.localeOf(context),
    );
    final folioStyle = TextStyle(
      fontFamily: inkTitleFont,
      fontSize: 12,
      color: paper.secondary,
    );
    final colWidget = Stack(
      children: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              height: spread?.headHeight ?? single.headHeight,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: boundSpread
                        ? Row(
                            children: [
                              Expanded(
                                child: Divider(
                                  thickness: .5,
                                  endIndent: 8,
                                  color: paper.secondary.withValues(alpha: .35),
                                ),
                              ),
                              ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: spread.textWidth * .68,
                                ),
                                child: headingText,
                              ),
                              Expanded(
                                child: Divider(
                                  thickness: .5,
                                  indent: 8,
                                  color: paper.secondary.withValues(alpha: .35),
                                ),
                              ),
                            ],
                          )
                        : headingText,
                  ),
                  if (_ttsPlaying && interactive)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkIconWidget(
                        InkIcon.tts,
                        size: 13,
                        color: accentColor,
                      ),
                    ),
                  if (pageHasBookmark && !bound)
                    InkIconWidget(
                      InkIcon.bookmarkFilled,
                      size: 14,
                      color: accentColor,
                    ),
                ],
              ),
            ),
            SizedBox(height: spread?.headGap ?? _SingleLeafLayout.headGap),
            Expanded(
              child: slice.isPlaceholder
                  ? Center(
                      child: Text(
                        l10n.emptyChapterPlaceholder,
                        style: TextStyle(fontSize: 14, color: paper.secondary),
                      ),
                    )
                  : ReaderHighlightCanvas(
                      key: canvasKey,
                      text: slice.text,
                      baseOffset: slice.startOffset,
                      style: _bodyStyle(settings),
                      paragraphSpacing: settings.paragraphSpacing,
                      isDarkPaper: isDarkPaper,
                      accentColor: accentColor,
                      selectedColorHex: _selectedHighlightColor,
                      chapterHighlights: chapterHighlights,
                      activeSelectionGlobal:
                          interactive && _activeSelection != null
                          ? (
                              start: _activeSelection!.start,
                              end: _activeSelection!.end,
                            )
                          : null,
                      ttsHighlightGlobal: interactive
                          ? _ttsCtrl.activeHighlightRange
                          : null,
                      interactive: interactive && !slice.isPlaceholder,
                      onSelectionPosition: interactive
                          ? _positionSelectionActions
                          : null,
                      onSelectionChanged: interactive
                          ? _activateSelection
                          : null,
                      onHighlightTapped: interactive
                          ? _activateHighlightInspector
                          : null,
                      onDismissSelection: interactive
                          ? () => setState(() => _activeSelection = null)
                          : null,
                    ),
            ),
            SizedBox(height: spread?.footGap ?? _SingleLeafLayout.footGap),
            SizedBox(
              height: spread?.footHeight ?? single.footHeight,
              child: boundSpread
                  ? Align(
                      alignment: leftLeaf
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Text(
                        folio,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: folioStyle,
                      ),
                    )
                  : Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          flex: 5,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              '${overallPct.toStringAsFixed(1)}% · ${slice.pageIndex + 1}/$safeTotal',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                color: paper.secondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (bound)
                          Expanded(
                            flex: 3,
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                folio,
                                maxLines: 1,
                                style: folioStyle,
                              ),
                            ),
                          ),
                        Flexible(
                          flex: 2,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: Text(
                              _book?.format ?? 'EPUB',
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 11,
                                color: paper.secondary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
        if (bound && !boundSpread && pageHasBookmark)
          PositionedDirectional(
            end: 5,
            top: 0,
            child: IgnorePointer(
              child: InkBookmarkRibbon(
                color: InkBoxTokens.of(context).accentWarm,
              ),
            ),
          ),
      ],
    );

    if (spread != null) return colWidget;

    final content = Padding(
      padding: EdgeInsets.symmetric(
        horizontal: settings.horizontalPadding,
        vertical: _SingleLeafLayout.verticalInset,
      ),
      child: colWidget,
    );
    return ColoredBox(
      color: paper.background,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: kMaxSingleReaderWidth),
            child: bound
                ? BoundBookPaper(
                    paper: paper.background,
                    remaining: (1 - (slice.pageIndex + 1) / safeTotal).clamp(
                      0.0,
                      1.0,
                    ),
                    child: content,
                  )
                : content,
          ),
        ),
      ),
    );
  }

  Widget _buildSpreadOrSingleWidget({
    required int startPageIdx,
    required BookReaderSettings settings,
    required List<BookPageSlice> chapterPages,
    required List<Annotation> allAnnotations,
    required Color accentColor,
    required bool dual,
    int? chapterIndexOverride,
    String? chapterTitleOverride,
    bool interactive = false,
  }) {
    if (chapterPages.isEmpty) {
      return ColoredBox(color: settings.paperTheme.background);
    }
    final clampedIdx = startPageIdx.clamp(0, chapterPages.length - 1);
    if (!dual) {
      return _buildPageWidget(
        chapterPages[clampedIdx],
        settings,
        chapterPages.length,
        allAnnotations,
        chapterPages: chapterPages,
        accentColor: accentColor,
        chapterIndexOverride: chapterIndexOverride,
        chapterTitleOverride: chapterTitleOverride,
        interactive: interactive,
        canvasKey: interactive ? _leftCanvasKey : null,
      );
    }

    final paper = settings.paperTheme;
    final leftSlice = chapterPages[clampedIdx];
    final rightSlice = clampedIdx + 1 < chapterPages.length
        ? chapterPages[clampedIdx + 1]
        : null;
    final chIdx = chapterIndexOverride ?? _chapterIdx;
    final nextChapterTitle = chIdx + 1 < _chapters.length
        ? _chapters[chIdx + 1].title
        : null;
    final pagesRead = math.min(clampedIdx + 2, chapterPages.length);
    final progress =
        (chIdx + pagesRead / chapterPages.length) / _chapters.length;
    final bookmarked =
        settings.boundBook &&
        _bookmarksForPage(
          allAnnotations: allAnnotations,
          chapterIndex: chIdx,
          pages: chapterPages,
          pageIndex: clampedIdx,
          pageCount: _pageStep,
        ).isNotEmpty;

    return ColoredBox(
      color: settings.boundBook
          ? BoundBookSpread.deskColor(paper.background)
          : paper.background,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final layout = _SpreadLayout(
              constraints.biggest,
              settings,
              MediaQuery.textScalerOf(context),
            );

            Widget leaf(BookPageSlice? slice, {required bool left}) {
              final content = slice == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            context.l10n.endOfChapterHint,
                            style: TextStyle(
                              fontFamily: settings.boundBook
                                  ? inkTitleFont
                                  : null,
                              fontSize: 13,
                              color: paper.secondary,
                            ),
                          ),
                          if (nextChapterTitle != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              context.l10n.nextChapterHint(nextChapterTitle),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: paper.secondary.withValues(alpha: .8),
                              ),
                            ),
                          ],
                        ],
                      ),
                    )
                  : _buildPageWidget(
                      slice,
                      settings,
                      chapterPages.length,
                      allAnnotations,
                      chapterPages: chapterPages,
                      accentColor: accentColor,
                      chapterIndexOverride: chapterIndexOverride,
                      chapterTitleOverride: chapterTitleOverride,
                      interactive: interactive,
                      canvasKey: interactive
                          ? (left ? _leftCanvasKey : _rightCanvasKey)
                          : null,
                      spread: layout,
                      leftLeaf: left,
                    );
              return Expanded(
                child: Padding(
                  padding: layout.leafPadding(left: left),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints.tightFor(
                        width: layout.textWidth,
                        height: double.infinity,
                      ),
                      child: content,
                    ),
                  ),
                ),
              );
            }

            final leaves = Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              textDirection: TextDirection.ltr,
              children: [
                leaf(leftSlice, left: true),
                leaf(rightSlice, left: false),
              ],
            );
            if (settings.boundBook) {
              return BoundBookSpread(
                paper: paper.background,
                progress: progress,
                bookmarked: bookmarked,
                child: leaves,
              );
            }
            return Stack(
              fit: StackFit.expand,
              children: [
                leaves,
                Center(
                  child: VerticalDivider(
                    width: 1,
                    thickness: .5,
                    indent: layout.verticalInset,
                    endIndent: layout.verticalInset,
                    color: paper.secondary.withValues(alpha: .20),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTransitionPlaceholderPage(
    BookReaderSettings settings,
    String chapterTitle,
  ) {
    final paper = settings.paperTheme;
    return ColoredBox(
      color: paper.background,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: settings.horizontalPadding,
            vertical: 12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                chapterTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: paper.secondary),
              ),
              Expanded(
                child: Center(
                  child: Text(
                    chapterTitle,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: settings.fontSize + 1,
                      fontWeight: FontWeight.w600,
                      color: paper.secondary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(bookReaderSettingsProvider);
    final ambient = Theme.of(context);
    final tokens = InkBoxTokens.of(context);
    final dark = settings.paperTheme.isNight;
    final readerTheme =
        !tokens.inkMenu || dark == (ambient.brightness == Brightness.dark)
        ? ambient
        : dark
        ? InkBoxTheme.dark(xuan: true)
        : InkBoxTheme.light(xuan: true);
    return Theme(
      data: readerTheme,
      child: Builder(
        builder: (context) => AnnotatedRegion<SystemUiOverlayStyle>(
          value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
          child: Stack(
            fit: StackFit.expand,
            children: [
              RepaintBoundary(
                key: _readerFrame,
                child: _buildReader(context, settings),
              ),
              if (_lastPaperFrame case final frame?)
                IgnorePointer(
                  child: TweenAnimationBuilder<double>(
                    key: ObjectKey(frame),
                    tween: Tween(begin: 0, end: 1),
                    duration: const Duration(milliseconds: 600),
                    curve: const Cubic(.22, .61, .36, 1),
                    onEnd: () {
                      if (!mounted || _lastPaperFrame != frame) return;
                      setState(() => _lastPaperFrame = null);
                      WidgetsBinding.instance.addPostFrameCallback(
                        (_) => frame.dispose(),
                      );
                    },
                    child: RawImage(image: frame, fit: BoxFit.fill),
                    builder: (_, value, child) => ClipPath(
                      clipper: _InkRevealClip(_inkOrigin, value),
                      child: child,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _toggleReaderSheet(String tab) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    setState(() {
      _sheetTab = _sheetTab == tab ? null : tab;
      if (_sheetTab == 'toc') _indexTab = ReaderCatalogTab.chapters;
    });
  }

  Future<void> _toggleReaderPaper(
    BuildContext viewContext,
    BookPaperTheme paper,
    BookReaderSettingsController ctrl,
  ) async {
    if (_capturingPaper || _lastPaperFrame != null) return;
    final tokens = InkBoxTokens.of(viewContext);
    final next = paper.isNight
        ? _lastLightPaper
        : tokens.inkMenu
        ? BookPaperTheme.xuanInk
        : BookPaperTheme.dark;
    final surface = _readerFrame.currentContext?.findRenderObject();
    final trigger = _nightControl.currentContext?.findRenderObject();
    if (tokens.inkMenu &&
        !MediaQuery.disableAnimationsOf(viewContext) &&
        surface is RenderRepaintBoundary &&
        trigger is RenderBox &&
        trigger.hasSize) {
      final origin = surface.globalToLocal(
        trigger.localToGlobal(trigger.size.center(Offset.zero)),
      );
      _capturingPaper = true;
      ui.Image? image;
      try {
        image = await surface.toImage();
      } catch (_) {
        // The paper still changes if the platform cannot capture a frame.
      } finally {
        _capturingPaper = false;
      }
      if (!mounted) {
        image?.dispose();
        return;
      }
      if (image != null) {
        setState(() {
          _inkOrigin = origin;
          _lastPaperFrame = image;
        });
      }
    }
    await ctrl.update((settings) => settings.copyWith(paperTheme: next));
  }

  Widget _buildReader(BuildContext context, BookReaderSettings settings) {
    final l10n = context.l10n;
    final failureActions = _loadError == null
        ? null
        : widget.sourceErrorActions?.call(_loadError!, _retryLoad);
    final settingsCtrl = ref.read(bookReaderSettingsProvider.notifier);
    final ttsCfg = ref.watch(ttsConfigProvider);
    final tokens = InkBoxTokens.of(context);
    final paper = settings.paperTheme;
    if (!paper.isNight) {
      _lastLightPaper = paper;
    }
    final isDarkPaper = paper.background.computeLuminance() < 0.25;
    final safePadding = MediaQuery.paddingOf(context);
    final isRealPdf =
        _book != null &&
        _book!.format.toUpperCase() == 'PDF' &&
        File(_book!.filePath).existsSync();

    final annotations = _annotations;
    final onBookmarkSwipe =
        !_menuVisible &&
            _activeSelection == null &&
            _inspectedAnnotation == null
        ? _togglePageBookmark
        : null;

    final isScrollMode =
        !(isRealPdf && !settings.pdfReflowMode) &&
        settings.pageTurnMode == PageTurnMode.scroll;
    return Scaffold(
      backgroundColor: paper.background,
      body: LayoutBuilder(
        builder: (context, outerConstraints) {
          if (!_loading &&
              !(isRealPdf && !settings.pdfReflowMode) &&
              settings.pageTurnMode != PageTurnMode.scroll) {
            _ensurePaginated(outerConstraints.biggest, safePadding, settings);
          } else {
            _isDualSpread = false;
          }

          final dual = _isDualSpread;
          final step = _pageStep;
          final wideScreen = outerConstraints.maxWidth > 720;

          final currentPageBookmarked =
              !_loading &&
              _bookmarksForPage(
                allAnnotations: annotations,
                chapterIndex: _chapterIdx,
                pages: _isNativePdfBitmapMode ? null : _pages,
                pageIndex: _pageIdx,
                scrollOffset: isScrollMode ? _anchorCharOffset : null,
                pageCount: step,
              ).isNotEmpty;

          final scrollChapterHighlights = annotations
              .where(
                (a) =>
                    !a.isDeleted &&
                    a.chapterIndex == _chapterIdx &&
                    (a.kind == 'highlight' || a.kind == 'note'),
              )
              .toList();

          return Stack(
            children: [
              if (_loading)
                Center(
                  child: CircularProgressIndicator(color: tokens.accentPrimary),
                )
              else if (_loadError != null)
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => setState(() => _menuVisible = !_menuVisible),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (failureActions != null)
                            Text(
                              l10n.sourceVerification,
                              textAlign: TextAlign.center,
                            ),
                          if (failureActions == null && widget.data != null)
                            Text(l10n.onlineOffline, textAlign: TextAlign.center),
                          Text(
                            _loadError.toString(),
                            textAlign: TextAlign.center,
                          ),
                          Wrap(
                            spacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: () => context.canPop()
                                    ? context.pop()
                                    : context.go('/online'),
                                child: Text(l10n.close),
                              ),
                              failureActions ??
                                  FilledButton(
                                    onPressed: _retryLoad,
                                    child: Text(l10n.retry),
                                  ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              else if (isRealPdf && !settings.pdfReflowMode)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) {
                    final sz = MediaQuery.sizeOf(context);
                    _handleTapNormalized(
                      (d.globalPosition.dx / sz.width).clamp(0.0, 1.0),
                      (d.globalPosition.dy / sz.height).clamp(0.0, 1.0),
                    );
                  },
                  child: _NativePdfPageCanvas(
                    pdfPath: _book!.filePath,
                    pageIndex: _chapterIdx,
                    platform: ref.read(platformBridgeProvider),
                    onBookmarkPull: onBookmarkSwipe,
                  ),
                )
              else if (settings.pageTurnMode == PageTurnMode.scroll)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) {
                    if (_tryInterceptCanvasTap(d.globalPosition)) return;
                    final sz = MediaQuery.sizeOf(context);
                    _handleTapNormalized(
                      (d.globalPosition.dx / sz.width).clamp(0.0, 1.0),
                      (d.globalPosition.dy / sz.height).clamp(0.0, 1.0),
                    );
                  },
                  child: SafeArea(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(
                          maxWidth: kMaxSingleReaderWidth,
                        ),
                        child: BoundBookPaper.wrap(
                          bound: settings.boundBook,
                          paper: paper.background,
                          child: _BookmarkPullRegion(
                            onPull: onBookmarkSwipe,
                            canStart: _canStartScrollBookmarkPull,
                            child: Column(
                              children: [
                                Padding(
                                  key: _scrollHeader,
                                  padding: EdgeInsets.fromLTRB(
                                    settings.horizontalPadding,
                                    10,
                                    settings.horizontalPadding,
                                    4,
                                  ),
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Expanded(
                                        child: Text(
                                          _loadedChapter?.title ?? '',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: paper.secondary,
                                          ),
                                        ),
                                      ),
                                      if (currentPageBookmarked)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 6,
                                          ),
                                          child: InkIconWidget(
                                            InkIcon.bookmarkFilled,
                                            size: 13,
                                            color: tokens.accentPrimary,
                                          ),
                                        ),
                                      Text(
                                        l10n.scrollModeLabel(
                                          _chapterIdx + 1,
                                          _chapters.isEmpty
                                              ? 1
                                              : _chapters.length,
                                        ),
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: paper.secondary,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Expanded(
                                  child: ListView(
                                    controller: _scrollCtrl,
                                    physics: _activeSelection != null
                                        ? const NeverScrollableScrollPhysics()
                                        : const AlwaysScrollableScrollPhysics(),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: settings.horizontalPadding,
                                      vertical: 14,
                                    ),
                                    children: [
                                      Text(
                                        _loadedChapter?.title ?? '',
                                        style: TextStyle(
                                          fontSize: settings.fontSize + 4,
                                          fontWeight: FontWeight.w700,
                                          color: paper.foreground,
                                        ),
                                      ),
                                      const SizedBox(height: 18),
                                      ReaderHighlightCanvas(
                                        key: _leftCanvasKey,
                                        text: BookPaginator.formatParagraphs(
                                          _loadedChapter?.text ?? '',
                                          indent: settings.indentFirstLine,
                                        ),
                                        baseOffset: 0,
                                        style: _bodyStyle(settings),
                                        paragraphSpacing:
                                            settings.paragraphSpacing,
                                        isDarkPaper: isDarkPaper,
                                        accentColor: tokens.accentPrimary,
                                        selectedColorHex:
                                            _selectedHighlightColor,
                                        chapterHighlights:
                                            scrollChapterHighlights,
                                        activeSelectionGlobal:
                                            _activeSelection != null
                                            ? (
                                                start: _activeSelection!.start,
                                                end: _activeSelection!.end,
                                              )
                                            : null,
                                        ttsHighlightGlobal:
                                            _ttsCtrl.activeHighlightRange,
                                        interactive:
                                            (_loadedChapter?.text
                                                .trim()
                                                .isNotEmpty ??
                                            false),
                                        onSelectionPosition:
                                            _positionSelectionActions,
                                        onSelectionChanged: _activateSelection,
                                        onHighlightTapped:
                                            _activateHighlightInspector,
                                        onDismissSelection: () => setState(
                                          () => _activeSelection = null,
                                        ),
                                      ),
                                      const SizedBox(height: 32),
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          if (_chapterIdx > 0)
                                            OutlinedButton(
                                              onPressed: () =>
                                                  _loadChapter(_chapterIdx - 1),
                                              child: Text(l10n.prevChapter),
                                            )
                                          else
                                            const SizedBox.shrink(),
                                          if (_chapterIdx + 1 <
                                              _chapters.length)
                                            FilledButton(
                                              onPressed: () =>
                                                  _loadChapter(_chapterIdx + 1),
                                              child: Text(l10n.nextChapter),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 24),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else if (_pages.isNotEmpty)
                Builder(
                  builder: (context) {
                    Widget? prev;
                    if (_pageIdx > 0) {
                      final prevStart = dual
                          ? ((_pageIdx - step) ~/ 2) * 2
                          : _pageIdx - 1;
                      prev = _buildSpreadOrSingleWidget(
                        startPageIdx: prevStart.clamp(0, _pages.length - 1),
                        settings: settings,
                        chapterPages: _pages,
                        allAnnotations: annotations,
                        accentColor: tokens.accentPrimary,
                        dual: dual,
                      );
                    } else if (_chapterIdx > 0) {
                      if (_prevChapter != null &&
                          _prevChapter!.index == _chapterIdx - 1 &&
                          _prevChapterPages.isNotEmpty) {
                        final rawLast = _prevChapterPages.length - 1;
                        final prevLastStart = dual
                            ? (rawLast ~/ 2) * 2
                            : rawLast;
                        prev = _buildSpreadOrSingleWidget(
                          startPageIdx: prevLastStart,
                          settings: settings,
                          chapterPages: _prevChapterPages,
                          allAnnotations: annotations,
                          accentColor: tokens.accentPrimary,
                          dual: dual,
                          chapterIndexOverride: _chapterIdx - 1,
                          chapterTitleOverride: _prevChapter!.title,
                        );
                      } else {
                        prev = _buildTransitionPlaceholderPage(
                          settings,
                          _chapters[_chapterIdx - 1].title,
                        );
                      }
                    }

                    Widget? next;
                    if (_pageIdx + step < _pages.length) {
                      final nextStart = dual
                          ? ((_pageIdx + step) ~/ 2) * 2
                          : _pageIdx + 1;
                      next = _buildSpreadOrSingleWidget(
                        startPageIdx: nextStart,
                        settings: settings,
                        chapterPages: _pages,
                        allAnnotations: annotations,
                        accentColor: tokens.accentPrimary,
                        dual: dual,
                      );
                    } else if (_chapterIdx + 1 < _chapters.length) {
                      if (_nextChapter != null &&
                          _nextChapter!.index == _chapterIdx + 1 &&
                          _nextChapterPages.isNotEmpty) {
                        next = _buildSpreadOrSingleWidget(
                          startPageIdx: 0,
                          settings: settings,
                          chapterPages: _nextChapterPages,
                          allAnnotations: annotations,
                          accentColor: tokens.accentPrimary,
                          dual: dual,
                          chapterIndexOverride: _chapterIdx + 1,
                          chapterTitleOverride: _nextChapter!.title,
                        );
                      } else {
                        next = _buildTransitionPlaceholderPage(
                          settings,
                          _chapters[_chapterIdx + 1].title,
                        );
                      }
                    }

                    return BoundSpreadGesture(
                      enabled:
                          settings.boundBook &&
                          dual &&
                          !_menuVisible &&
                          _activeSelection == null &&
                          _inspectedAnnotation == null,
                      onExit: () => settingsCtrl.update(
                        (s) => s.copyWith(boundBook: false),
                      ),
                      child: PageTurnStage(
                        controller: _pageTurnCtrl,
                        mode: settings.pageTurnMode,
                        isDualSpread: dual,
                        boundSpread: dual && settings.boundBook,
                        currentPage: _buildSpreadOrSingleWidget(
                          startPageIdx: _pageIdx,
                          settings: settings,
                          chapterPages: _pages,
                          allAnnotations: annotations,
                          accentColor: tokens.accentPrimary,
                          dual: dual,
                          interactive: true,
                        ),
                        previousPage: prev,
                        nextPage: next,
                        canTurnPrev: _canTurnPrev,
                        canTurnNext: _canTurnNext,
                        paperColor: paper.background,
                        selectionActive: _activeSelection != null,
                        enableEdgeVerticalDrag:
                            settings.edgeBrightnessGesture &&
                            !_menuVisible &&
                            _activeSelection == null &&
                            _inspectedAnnotation == null,
                        edgeZoneWidth: 56.0,
                        onEdgeVerticalDragUpdate: _handleBrightnessDelta,
                        onEdgeVerticalDragEnd: _scheduleHideBrightnessHud,
                        onBookmarkSwipe: onBookmarkSwipe,
                        onInterceptTap: _tryInterceptCanvasTap,
                        onTurnNext: _commitTurnNext,
                        onTurnPrev: _commitTurnPrev,
                        onBoundaryReached: (isEnd) => _toast(
                          isEnd ? l10n.lastPageToast : l10n.firstPageToast,
                        ),
                        onTapNormalized: _handleTapNormalized,
                      ),
                    );
                  },
                ),

              // Left-edge vertical brightness gesture strip (Scroll & PDF bitmap modes)
              if (settings.edgeBrightnessGesture &&
                  (isScrollMode || (isRealPdf && !settings.pdfReflowMode)) &&
                  !_loading &&
                  !_menuVisible &&
                  _activeSelection == null &&
                  _inspectedAnnotation == null)
                Positioned(
                  left: MediaQuery.systemGestureInsetsOf(context).left,
                  top: safePadding.top + 36,
                  bottom: safePadding.bottom + 36,
                  width: 56,
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onVerticalDragUpdate: (d) => _handleBrightnessDelta(
                      d.delta.dy,
                      outerConstraints.maxHeight,
                    ),
                    onVerticalDragEnd: (_) => _scheduleHideBrightnessHud(),
                    onVerticalDragCancel: _scheduleHideBrightnessHud,
                  ),
                ),

              if (_showBrightnessIndicator)
                Positioned.fill(
                  child: IgnorePointer(
                    child: Center(
                      child: InkCard(
                        elevation: 2,
                        radius: 12,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 11,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkIconWidget(
                                  InkIcon.brightness,
                                  size: 16,
                                  color: tokens.accentPrimary,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  l10n.brightnessIndicator(
                                    (_readerBrightness * 100).round(),
                                  ),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: 120,
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(
                                  value: _readerBrightness,
                                  minHeight: 4,
                                  backgroundColor: tokens.subtleBorder,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    tokens.accentPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

              if (_activeSelection != null && !_menuVisible)
                Positioned(
                  left: 12,
                  right: 12,
                  top: _selectionActionsAtTop ? safePadding.top + 12 : null,
                  bottom: _selectionActionsAtTop
                      ? null
                      : safePadding.bottom + 12,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: kMaxModalWidth,
                      ),
                      child: _buildSelectionActions(),
                    ),
                  ),
                ),

              // MD3 Docked TTS Mini Bar
              if (_ttsPlaying &&
                  !_menuVisible &&
                  _activeSelection == null &&
                  _inspectedAnnotation == null)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: Material(
                    color: tokens.cardSurface,
                    surfaceTintColor: Colors.transparent,
                    shape: Border(top: BorderSide(color: tokens.subtleBorder)),
                    child: SafeArea(
                      top: false,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 560),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 6,
                            ),
                            child: Row(
                          children: [
                            InkIconWidget(
                              InkIcon.tts,
                              size: 17,
                              color: tokens.accentPrimary,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.ttsPlayingStatus(
                                      ttsCfg.mode == TtsEngineMode.online &&
                                              !_ttsCtrl.usingFallbackLocal
                                          ? (ttsCfg.activeProfile.hasDefaultName
                                                ? ttsCfg.activeProfile.kind
                                                      .labelOf(l10n)
                                                : ttsCfg.activeProfile.name)
                                          : l10n.ttsModeLocal,
                                      settings.ttsRate.toStringAsFixed(1),
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                  if (_ttsCtrl.remainingSleepLabel != null)
                                    Text(
                                      _ttsCtrl.remainingSleepLabel!,
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: tokens.inkMuted,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: l10n.ttsPrevSentence,
                              onPressed: () =>
                                  unawaited(_ttsCtrl.prevSentence()),
                              icon: InkIconWidget(
                                InkIcon.skipPrev,
                                size: 16,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: _ttsCtrl.isPaused
                                  ? l10n.ttsResume
                                  : l10n.ttsPause,
                              onPressed: () => unawaited(_toggleTtsPause()),
                              icon: InkIconWidget(
                                _ttsCtrl.isPaused
                                    ? InkIcon.play
                                    : InkIcon.pause,
                                size: 17,
                                color: tokens.accentPrimary,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: l10n.ttsNextSentence,
                              onPressed: () =>
                                  unawaited(_ttsCtrl.nextSentence()),
                              icon: InkIconWidget(
                                InkIcon.skipNext,
                                size: 16,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              tooltip: l10n.ttsSettingsBtn,
                              onPressed: _openTtsSettingsFromReader,
                              icon: InkIconWidget(
                                InkIcon.gear,
                                size: 16,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                visualDensity: VisualDensity.compact,
                                minimumSize: Size.zero,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 6,
                                ),
                              ),
                              onPressed: _toggleTts,
                              child: Text(
                                l10n.ttsStop,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tokens.accentWarm,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

              if (_menuVisible && _sheetTab == 'toc')
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: .18),
                    ),
                  ),
                ),
              if (_menuVisible)
                Positioned.fill(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (MediaQuery.viewInsetsOf(context).bottom == 0 ||
                          _sheetTab != 'toc')
                        Material(
                          color: tokens.cardSurface,
                          surfaceTintColor: Colors.transparent,
                          shape: Border(
                            bottom: BorderSide(color: tokens.subtleBorder),
                          ),
                          child: SafeArea(
                            bottom: false,
                            child: Center(
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: wideScreen ? 680 : double.infinity,
                                ),
                                child: _buildReaderTopBar(
                                  context,
                                  settings,
                                  settingsCtrl,
                                  isRealPdf,
                                ),
                              ),
                            ),
                          ),
                        ),
                      Expanded(
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Material(
                            color: tokens.cardSurface,
                            surfaceTintColor: Colors.transparent,
                            shape: _sheetTab == null
                                ? Border(
                                    top: BorderSide(color: tokens.subtleBorder),
                                  )
                                : RoundedRectangleBorder(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(28),
                                    ),
                                    side: BorderSide(color: tokens.subtleBorder),
                                  ),
                            clipBehavior: Clip.antiAlias,
                            child: SafeArea(
                              top: false,
                              child: Center(
                                heightFactor: 1.0,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    maxWidth: wideScreen
                                        ? 680
                                        : double.infinity,
                                  ),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      if (_sheetTab == null)
                                        Flexible(
                                          child: SingleChildScrollView(
                                            child: _buildChapterProgress(
                                              context,
                                              settings,
                                            ),
                                          ),
                                        )
                                      else
                                        Flexible(
                                          child: _buildReaderSheet(
                                            context,
                                            settings,
                                            settingsCtrl,
                                            outerConstraints.maxHeight,
                                            currentPageBookmarked,
                                          ),
                                        ),
                                      Divider(
                                        height: 1,
                                        color: tokens.subtleBorder,
                                      ),
                                      _buildReaderDock(
                                        context,
                                        paper,
                                        settingsCtrl,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_menuVisible && _sheetTab == null && !_loading)
                Positioned(
                  right: safePadding.right,
                  top: (outerConstraints.maxHeight * .52).clamp(
                    0.0,
                    math.max(0.0, outerConstraints.maxHeight - 66.0),
                  ),
                  child: Material(
                    color: tokens.cardSurface,
                    elevation: 2,
                    surfaceTintColor: Colors.transparent,
                    shape: RoundedRectangleBorder(
                      borderRadius: const BorderRadius.horizontal(
                        left: Radius.circular(22),
                      ),
                      side: BorderSide(color: tokens.subtleBorder),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: IconButton(
                      key: const ValueKey('reader-edge-listen'),
                      tooltip: _ttsPlaying
                          ? l10n.ttsStop
                          : l10n.ttsListenTooltip,
                      icon: InkIconWidget(
                        InkIcon.tts,
                        size: 21,
                        color: _ttsPlaying
                            ? tokens.accentWarm
                            : tokens.inkPrimary,
                      ),
                      onPressed: _toggleTts,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildChapterProgress(
    BuildContext context,
    BookReaderSettings settings,
  ) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final lastVisiblePage = math.min(_pageIdx + _pageStep, _pages.length);
    final pageRange = lastVisiblePage > _pageIdx + 1
        ? '${_pageIdx + 1}–$lastVisiblePage'
        : '$lastVisiblePage';
    final progressPercent = _pages.isEmpty || _chapters.isEmpty
        ? 0.0
        : (_chapterIdx + lastVisiblePage / _pages.length) /
              _chapters.length *
              100;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_isDualSpread &&
              settings.boundBook &&
              _pages.isNotEmpty &&
              _scrubChapterIdx == null)
            Text(
              '${progressPercent.toStringAsFixed(1)}% · $pageRange/${_pages.length} · ${_book?.format ?? ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11, color: tokens.inkMuted),
            ),
          if (_scrubChapterIdx != null && _chapters.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '${_chapters[_scrubChapterIdx!.clamp(0, _chapters.length - 1)].title} (${_scrubChapterIdx! + 1}/${_chapters.length})',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: tokens.accentPrimary,
                ),
              ),
            ),
          Row(
            children: [
              TextButton(
                onPressed: _chapterIdx > 0
                    ? () => _loadChapter(_chapterIdx - 1)
                    : null,
                child: Text(
                  l10n.prevChapter,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              Expanded(
                child: Slider(
                  min: 0,
                  max: (_chapters.length - 1).clamp(1, 1000000).toDouble(),
                  value: (_scrubChapterIdx ?? _chapterIdx)
                      .clamp(0, (_chapters.length - 1).clamp(1, 1000000))
                      .toDouble(),
                  onChanged: _chapters.length > 1
                      ? (v) => setState(() => _scrubChapterIdx = v.round())
                      : null,
                  onChangeEnd: _chapters.length > 1
                      ? (v) {
                          final target = v.round();
                          setState(() => _scrubChapterIdx = null);
                          if (target != _chapterIdx) {
                            _loadChapter(target);
                          }
                        }
                      : null,
                ),
              ),
              TextButton(
                onPressed: _chapterIdx + 1 < _chapters.length
                    ? () => _loadChapter(_chapterIdx + 1)
                    : null,
                child: Text(
                  l10n.nextChapter,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildReaderSheet(
    BuildContext context,
    BookReaderSettings settings,
    BookReaderSettingsController settingsCtrl,
    double availableHeight,
    bool bookmarked,
  ) {
    final tokens = InkBoxTokens.of(context);
    return Padding(
      key: ValueKey(_sheetTab),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 32,
            height: 4,
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              color: tokens.inkMuted.withValues(alpha: .35),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Flexible(
            child: _sheetTab == 'toc'
                ? _buildTocPanel()
                : ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: math.min(460.0, availableHeight * .56),
                    ),
                    child: SingleChildScrollView(
                      primary: false,
                      child: _sheetTab == 'style'
                          ? _buildTypesettingSheet(
                              tokens,
                              settings,
                              settingsCtrl,
                            )
                          : _sheetTab == 'anim'
                          ? _buildAnimPanel(tokens, settings, settingsCtrl)
                          : _buildMorePanel(
                              tokens,
                              settings,
                              settingsCtrl,
                              bookmarked,
                            ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildReaderDock(
    BuildContext context,
    BookPaperTheme paper,
    BookReaderSettingsController settingsCtrl,
  ) {
    final l10n = context.l10n;
    return Padding(
      key: const ValueKey('reader-action-dock'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      child: Row(
        children: [
          for (final control in [
            _ReaderTabBtn(
              icon: InkIcon.toc,
              label: l10n.readerTabToc,
              active: _sheetTab == 'toc',
              onTap: () => _toggleReaderSheet('toc'),
            ),
            _ReaderTabBtn(
              icon: InkIcon.typography,
              label: l10n.readerTabStyle,
              active: _sheetTab == 'style',
              onTap: () => _toggleReaderSheet('style'),
            ),
            _ReaderTabBtn(
              icon: InkIcon.pageCurl,
              label: l10n.readerTabTurn,
              active: _sheetTab == 'anim',
              onTap: () => _toggleReaderSheet('anim'),
            ),
            _ReaderTabBtn(
              key: _nightControl,
              icon: paper.isNight ? InkIcon.sun : InkIcon.moon,
              label: paper.isNight ? l10n.readerTabLight : l10n.readerTabDark,
              active: false,
              onTap: () => _toggleReaderPaper(context, paper, settingsCtrl),
            ),
            Tooltip(
              message: l10n.readerTabMore,
              child: _ReaderTabBtn(
                icon: InkIcon.more,
                label: l10n.readerTabMore,
                active: _sheetTab == 'more',
                onTap: () => _toggleReaderSheet('more'),
              ),
            ),
          ])
            Expanded(child: control),
        ],
      ),
    );
  }

  Widget _buildReaderTopBar(
    BuildContext context,
    BookReaderSettings settings,
    BookReaderSettingsController settingsCtrl,
    bool isRealPdf,
  ) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final back = IconButton(
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      icon: const InkIconWidget(InkIcon.back, size: 18),
      onPressed: () => context.canPop()
          ? context.pop()
          : context.go(widget.data == null ? '/bookshelf' : '/online'),
    );
    final title = Expanded(
      child: InkWell(
        onTap: _openBookDetailFromReader,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _book?.title ?? l10n.bookDetailsTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: tokens.inkMenu ? inkTitleFont : null,
                fontSize: tokens.inkMenu ? 17 : 14,
                fontWeight: FontWeight.w700,
                color: tokens.inkPrimary,
              ),
            ),
            if (_loadedChapter case final chapter?)
              Text(
                chapter.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
    final defaultActions =
        widget.headerBookActions?.call(context) ??
        [
          ReaderBookAction(
            label: l10n.readerReloadToc,
            icon: InkIcon.refresh,
            onSelected: (_, _, reload) => reload(reloadToc: true),
          ),
          ReaderBookAction(
            label: l10n.exportNotesBtn,
            icon: InkIcon.note,
            onSelected: (_, _, _) => _exportNotesMarkdown(),
          ),
          ReaderBookAction(
            label: l10n.bookDetailsTitle,
            icon: InkIcon.info,
            onSelected: (_, _, _) => _openBookDetailFromReader(),
          ),
        ];
    final localFormat = _book?.format.toUpperCase();
    final canSearch =
        widget.data == null &&
        !_loading &&
        _chapters.isNotEmpty &&
        (localFormat == 'TXT' ||
            localFormat == 'MD' ||
            (localFormat == 'EPUB' && ref.read(rustCoreProvider) != null));
    final chapter = _loadedChapter;
    final core = localFormat == 'EPUB' ? ref.read(rustCoreProvider) : null;
    final bookPath = _book?.filePath;
    final bookActions = [
      if (!_loading &&
          _loadError == null &&
          widget.data == null &&
          core != null &&
          bookPath != null &&
          chapter != null &&
          (chapter.inlineImageHrefs.isNotEmpty || chapter.footnotes.isNotEmpty))
        ReaderBookAction(
          label: l10n.readerEpubExtras,
          icon: InkIcon.note,
          onSelected: (context, _, _) => showInkBottomSheet<void>(
            context: context,
            builder: (_) => ReaderEpubExtrasSheet(
              chapterTitle: chapter.title,
              illustrations: chapter.inlineImageHrefs,
              footnotes: chapter.footnotes,
              loadIllustration: (href) =>
                  Future(() => core.readEpubResourceBytes(bookPath, href)),
            ),
          ),
        ),
      if (canSearch)
        ReaderBookAction(
          label: l10n.readerSearchBody,
          icon: InkIcon.search,
          onSelected: (_, _, _) => _openTextSearch(),
        ),
      ...defaultActions,
    ];
    final more = PopupMenuButton<int>(
      key: const ValueKey('reader-header-more-menu'),
      tooltip: l10n.moreActionsTooltip,
      position: PopupMenuPosition.under,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: tokens.cardSurface,
      elevation: 6,
      icon: const InkIconWidget(InkIcon.more, size: 21),
      onSelected: (index) {
        if (index < 0 || index >= bookActions.length) return;
        unawaited(
          Future.sync(
            () => bookActions[index].onSelected(
              context,
              _chapterIdx,
              _reloadReader,
            ),
          ),
        );
      },
      itemBuilder: (_) => [
        for (final (index, action) in bookActions.indexed)
          PopupMenuItem<int>(
            value: index,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                InkIconWidget(action.icon, size: 17, color: tokens.inkPrimary),
                const SizedBox(width: 10),
                Text(
                  action.label,
                  style: TextStyle(color: tokens.inkPrimary, fontSize: 13.5),
                ),
              ],
            ),
          ),
      ],
    );
    final source = widget.data;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              back,
              title,
              if (_book != null && widget.shelfAction != null)
                widget.shelfAction!,
              more,
            ],
          ),
          if (source != null || isRealPdf)
            Padding(
              padding: const EdgeInsetsDirectional.only(start: 12, end: 8),
              child: Row(
                children: [
                  if (source != null)
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: InkTag(
                          '${source.sourceName} · ${l10n.onlineCached} ${source.cachedCount}/${_chapters.length}',
                        ),
                      ),
                    ),
                  if (isRealPdf)
                    TextButton(
                      onPressed: () => settingsCtrl.update(
                        (s) => s.copyWith(pdfReflowMode: !s.pdfReflowMode),
                      ),
                      child: Text(
                        settings.pdfReflowMode
                            ? l10n.originalPdf
                            : l10n.textReflow,
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSelectionActions() {
    final l10n = context.l10n;
    final excerpt = _activeSelection!.text;
    return InkCard(
      elevation: 2,
      radius: 12,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Wrap(
        alignment: WrapAlignment.center,
        children: [
          TextButton(
            onPressed: _editHighlight,
            child: Text(l10n.highlightAction),
          ),
          TextButton(
            onPressed: () => _editHighlight(focusNote: true),
            child: Text(l10n.writeNoteAction),
          ),
          IconButton(
            tooltip: l10n.copy,
            icon: const Icon(Icons.copy_outlined, size: 18),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: excerpt));
              if (!mounted) return;
              _clearSelectionAndInspector();
              _toast(l10n.copiedToast);
            },
          ),
          IconButton(
            tooltip: l10n.readAloudLabel,
            icon: const InkIconWidget(InkIcon.tts, size: 18),
            onPressed: () {
              _clearSelectionAndInspector();
              _speakArbitraryText(excerpt);
            },
          ),
          IconButton(
            tooltip: l10n.cancel,
            icon: const InkIconWidget(InkIcon.close, size: 16),
            onPressed: _clearSelectionAndInspector,
          ),
        ],
      ),
    );
  }

  Future<void> _openTextSearch() async {
    final book = _book;
    if (book == null || _chapters.isEmpty || widget.data != null) return;
    final chapters = _chapters;
    final settings = ref.read(bookReaderSettingsProvider);
    final loader = BookContentLoader(
      rustCore: ref.read(rustCoreProvider),
      l10n: context.l10n,
    );
    final hit = await showInkBottomSheet<ReaderTextSearchHit>(
      context: context,
      builder: (_) => ReaderTextSearchSheet(
        chapters: [for (final chapter in chapters) chapter.title],
        loadChapter: (index) async {
          final chapter = await loader.loadChapterContent(
            book,
            chapters[index],
            settings,
            requireReadable: true,
          );
          return BookPaginator.formatParagraphs(
            chapter.text,
            indent: settings.indentFirstLine,
          );
        },
      ),
    );
    if (mounted && hit != null && identical(_chapters, chapters)) {
      _jumpFromIndex(hit.chapter, offset: hit.offset, alignScrollText: true);
    }
  }

  void _jumpFromIndex(
    int chapterIndex, {
    int offset = 0,
    bool alignScrollText = false,
  }) {
    setState(() {
      _menuVisible = false;
      _sheetTab = null;
    });
    _loadChapter(
      chapterIndex,
      initialOffset: offset,
      alignScrollText: alignScrollText,
    );
  }

  Widget _buildTocPanel() {
    final book = _book;
    if (book == null) return const SizedBox.shrink();
    final fallback = InkThreadCover(title: book.title);
    final localCover = book.coverPath;
    final cover =
        widget.catalogCover ??
        (localCover == null || localCover.isEmpty
            ? fallback
            : Image.file(
                File(localCover),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ));
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _sheetTab = null);
      },
      child: SizedBox(
        height: math.min(MediaQuery.sizeOf(context).height * .82, 680.0),
        child: ReaderCatalogPanel(
          title: book.title,
          author: book.author,
          cover: cover,
          chapters: [for (final chapter in _chapters) chapter.title],
          currentChapter: _chapterIdx,
          onChapter: _jumpFromIndex,
          chapterEnabled: widget.catalogChapterEnabled,
          chapterTrailing: widget.catalogChapterTrailing,
          onClose: () => setState(() => _sheetTab = null),
          initialTab: _indexTab,
          initialReversed: _tocReversed,
          onOrderChanged: (value) => _tocReversed = value,
          annotationList: (highlights) => BookAnnotationList(
            contentHash: book.contentHash,
            highlights: highlights,
            onDeleted: _refreshAnnotations,
            onSelected: (mark) =>
                _jumpFromIndex(mark.chapterIndex, offset: mark.charOffset),
          ),
        ),
      ),
    );
  }

  Widget _buildTypesettingSheet(
    InkBoxTokens tokens,
    BookReaderSettings settings,
    BookReaderSettingsController ctrl,
  ) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_book?.format.toUpperCase() != 'PDF' || settings.pdfReflowMode)
          ReaderFormCards(
            bound: settings.boundBook,
            onChanged: (bound) =>
                ctrl.update((s) => s.copyWith(boundBook: bound)),
          ),
        const SizedBox(height: 8),
        MenuSegments(
          labels: [
            l10n.readerTabStyle,
            l10n.readerPaperLabel,
            l10n.readerTabTurn,
            l10n.readerGestureLabel,
          ],
          selected: _styleTab,
          onSelected: (tab) => setState(() => _styleTab = tab),
          underlined: true,
        ),
        const Divider(height: 14),
        switch (_styleTab) {
          1 => _paperSwatches(tokens, settings, ctrl),
          2 => _buildAnimPanel(tokens, settings, ctrl, showGestures: false),
          3 => _buildAnimPanel(tokens, settings, ctrl, showModes: false),
          _ => _buildStylePanel(tokens, settings, ctrl),
        },
      ],
    );
  }

  Widget _buildStylePanel(
    InkBoxTokens tokens,
    BookReaderSettings settings,
    BookReaderSettingsController ctrl,
  ) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          children: [
            Text(
              l10n.fontSizeLabel,
              style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: () => ctrl.update(
                (s) => s.copyWith(fontSize: (s.fontSize - 1).clamp(12, 30)),
              ),
              child: const Text('A-'),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('${settings.fontSize.round()}'),
            ),
            OutlinedButton(
              onPressed: () => ctrl.update(
                (s) => s.copyWith(fontSize: (s.fontSize + 1).clamp(12, 30)),
              ),
              child: const Text('A+'),
            ),
            InkFilterChip(
              label: settings.chineseConversion == 'None'
                  ? l10n.chineseOriginal
                  : settings.chineseConversion == 'ToTraditional'
                  ? l10n.chineseTrad
                  : l10n.chineseSimp,
              selected: settings.chineseConversion != 'None',
              onTap: () {
                const order = ['None', 'ToTraditional', 'ToSimplified'];
                final next =
                    order[(order.indexOf(settings.chineseConversion) + 1) % 3];
                ctrl.update((s) => s.copyWith(chineseConversion: next));
                _loadChapter(_chapterIdx, initialOffset: _anchorCharOffset);
              },
            ),
          ],
        ),
        Row(
          children: [
            Text(
              l10n.readerMarginLabel,
              style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
            Expanded(
              child: Slider(
                min: 10,
                max: 42,
                value: settings.horizontalPadding.clamp(10.0, 42.0),
                onChanged: (value) =>
                    ctrl.update((s) => s.copyWith(horizontalPadding: value)),
              ),
            ),
            Text(
              '${settings.horizontalPadding.round()}',
              style: const TextStyle(fontSize: 11.5),
            ),
          ],
        ),
        Row(
          children: [
            Text(
              l10n.lineHeightLabel,
              style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
            Expanded(
              child: Slider(
                min: 1.3,
                max: 2.4,
                value: settings.lineHeight,
                onChanged: (v) => ctrl.update((s) => s.copyWith(lineHeight: v)),
              ),
            ),
            Text(
              settings.lineHeight.toStringAsFixed(1),
              style: const TextStyle(fontSize: 11.5),
            ),
          ],
        ),
        Row(
          children: [
            Text(
              l10n.paragraphSpacingLabel,
              style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
            Expanded(
              child: Slider(
                min: 0.0,
                max: 28.0,
                value: settings.paragraphSpacing.clamp(0.0, 28.0),
                onChanged: (v) =>
                    ctrl.update((s) => s.copyWith(paragraphSpacing: v)),
              ),
            ),
            Text(
              '${settings.paragraphSpacing.round()}',
              style: const TextStyle(fontSize: 11.5),
            ),
          ],
        ),
        Row(
          children: [
            Text(
              l10n.layoutModeLabel,
              style: TextStyle(fontSize: 12, color: tokens.inkMuted),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Wrap(
                spacing: 6,
                runSpacing: 4,
                children: BookPageLayoutMode.values.map((lm) {
                  return InkFilterChip(
                    label: lm.labelOf(l10n),
                    selected: settings.pageLayoutMode == lm,
                    onTap: () =>
                        ctrl.update((s) => s.copyWith(pageLayoutMode: lm)),
                  );
                }).toList(),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.firstLineIndentLabel,
                style: TextStyle(fontSize: 12, color: tokens.inkMuted),
              ),
              InkSwitch(
                value: settings.indentFirstLine,
                onChanged: (v) =>
                    ctrl.update((s) => s.copyWith(indentFirstLine: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _paperSwatches(
    InkBoxTokens tokens,
    BookReaderSettings settings,
    BookReaderSettingsController ctrl,
  ) {
    final l10n = context.l10n;
    return Wrap(
      spacing: 6,
      runSpacing: 7,
      children: [
        for (final paper in BookPaperTheme.values)
          Semantics(
            selected: settings.paperTheme == paper,
            button: true,
            child: InkWell(
              onTap: () {
                if (!paper.isNight) _lastLightPaper = paper;
                ctrl.update((s) => s.copyWith(paperTheme: paper));
              },
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(6, 3, 6, 6),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: settings.paperTheme == paper
                              ? tokens.inkPrimary
                              : Colors.transparent,
                        ),
                      ),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: paper.background,
                          border: Border.all(
                            color: tokens.inkMuted.withValues(alpha: .4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      paper.labelOf(l10n),
                      style: TextStyle(fontSize: 11, color: tokens.inkMuted),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildAnimPanel(
    InkBoxTokens tokens,
    BookReaderSettings settings,
    BookReaderSettingsController ctrl, {
    bool showModes = true,
    bool showGestures = true,
  }) {
    final l10n = context.l10n;
    final grid = settings.effectiveTapGrid;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showModes)
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: PageTurnMode.values.map((m) {
              final active = settings.pageTurnMode == m;
              return InkFilterChip(
                label: tokens.inkMenu && m == PageTurnMode.simulation
                    ? l10n.readerTurnCurl
                    : m.labelOf(l10n),
                selected: active,
                onTap: () => _setPageTurnMode(m),
              );
            }).toList(),
          ),
        if (showGestures) ...[
          const SizedBox(height: 10),
          Text(
            l10n.tapZoneSectionLabel,
            style: TextStyle(fontSize: 11.5, color: tokens.inkMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: TapZonePreset.values.map((p) {
              final active = settings.tapZonePreset == p;
              return InkPillChip(
                label: p.labelOf(l10n),
                selected: active,
                onTap: () => ctrl.update((s) => s.copyWith(tapZonePreset: p)),
              );
            }).toList(),
          ),
          const SizedBox(height: 8),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: tokens.subtleBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, (r) {
                return Row(
                  children: List.generate(3, (c) {
                    final cellIdx = r * 3 + c;
                    final action = grid[cellIdx];
                    final tint = switch (action) {
                      TapZoneAction.prevPage => tokens.accentPrimary.withValues(
                        alpha: 0.08,
                      ),
                      TapZoneAction.nextPage => tokens.accentPrimary.withValues(
                        alpha: 0.16,
                      ),
                      TapZoneAction.toggleMenu => tokens.accentWarm.withValues(
                        alpha: 0.14,
                      ),
                      TapZoneAction.bookmark =>
                        tokens.inkMenu
                            ? tokens.accentWarm.withValues(alpha: .18)
                            : const Color(0xFF4A8B6F).withValues(alpha: .16),
                      TapZoneAction.tts =>
                        tokens.inkMenu
                            ? tokens.inkPrimary.withValues(alpha: .20)
                            : const Color(0xFF7B61AA).withValues(alpha: .16),
                    };
                    return Expanded(
                      child: InkWell(
                        key: ValueKey('tap_grid_cell_$cellIdx'),
                        onTap: () {
                          final nextAction =
                              TapZoneAction.values[(action.index + 1) %
                                  TapZoneAction.values.length];
                          final updated = List<TapZoneAction>.of(grid);
                          updated[cellIdx] = nextAction;
                          ctrl.update(
                            (s) => s.copyWith(
                              tapZonePreset: TapZonePreset.custom,
                              customTapGrid: updated,
                            ),
                          );
                        },
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: tint,
                            border: Border(
                              right: c < 2
                                  ? BorderSide(
                                      color: tokens.subtleBorder,
                                      width: 0.5,
                                    )
                                  : BorderSide.none,
                              bottom: r < 2
                                  ? BorderSide(
                                      color: tokens.subtleBorder,
                                      width: 0.5,
                                    )
                                  : BorderSide.none,
                            ),
                          ),
                          child: Text(
                            action.labelOf(l10n),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
                );
              }),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.autoScrollLabel,
                style: TextStyle(fontSize: 12, color: tokens.inkMuted),
              ),
              FilledButton.tonal(
                onPressed: _toggleAutoScroll,
                child: Text(
                  _autoScrolling ? l10n.stopAutoScroll : l10n.startAutoScroll,
                ),
              ),
            ],
          ),
          Row(
            children: [
              Text(
                l10n.autoScrollSpeedLabel,
                style: TextStyle(fontSize: 12, color: tokens.inkMuted),
              ),
              Expanded(
                child: Slider(
                  min: 16.0,
                  max: 140.0,
                  value: settings.autoScrollSpeed.clamp(16.0, 140.0),
                  onChanged: (v) =>
                      ctrl.update((s) => s.copyWith(autoScrollSpeed: v)),
                ),
              ),
              Text(
                '${settings.autoScrollSpeed.round()}',
                style: TextStyle(
                  fontSize: 11.5,
                  color: tokens.inkMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildMorePanel(
    InkBoxTokens tokens,
    BookReaderSettings settings,
    BookReaderSettingsController ctrl,
    bool bookmarked,
  ) {
    final l10n = context.l10n;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.center,
          children: [
            IconButton(
              tooltip: bookmarked
                  ? l10n.removeBookmarkTooltip
                  : l10n.addBookmarkTooltip,
              onPressed: _togglePageBookmark,
              icon: InkIconWidget(
                bookmarked ? InkIcon.bookmarkFilled : InkIcon.bookmark,
                size: 20,
              ),
            ),
            IconButton(
              tooltip: l10n.highlightNotesTooltip,
              onPressed: _startToolbarHighlightSelection,
              icon: const InkIconWidget(InkIcon.highlight, size: 20),
            ),
            IconButton(
              tooltip: l10n.bookDetailsTitle,
              onPressed: _openBookDetailFromReader,
              icon: const InkIconWidget(InkIcon.info, size: 20),
            ),
          ],
        ),
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const InkIconWidget(InkIcon.note, size: 18),
          title: Text(l10n.annotationsTitle),
          trailing: const InkIconWidget(InkIcon.chevronRight, size: 16),
          onTap: () => setState(() {
            _indexTab = ReaderCatalogTab.bookmarks;
            _sheetTab = 'toc';
          }),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.volumeKeyPaging,
                style: TextStyle(fontSize: 13, color: tokens.inkPrimary),
              ),
              InkSwitch(
                value: settings.volumeKeyPaging,
                onChanged: (v) {
                  ctrl.update((s) => s.copyWith(volumeKeyPaging: v));
                  ref.read(platformBridgeProvider).setVolumeKeyPaging(v);
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.keepScreenOn,
                style: TextStyle(fontSize: 13, color: tokens.inkPrimary),
              ),
              InkSwitch(
                value: settings.keepScreenOn,
                onChanged: (v) {
                  ctrl.update((s) => s.copyWith(keepScreenOn: v));
                  ref.read(platformBridgeProvider).setKeepScreenOn(v);
                },
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                l10n.edgeBrightnessGesture,
                style: TextStyle(fontSize: 13, color: tokens.inkPrimary),
              ),
              InkSwitch(
                value: settings.edgeBrightnessGesture,
                onChanged: (v) =>
                    ctrl.update((s) => s.copyWith(edgeBrightnessGesture: v)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _openTtsSettingsFromReader,
                child: Text(
                  l10n.ttsSettingsBtn,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: () => _showPurificationDialog(settings, ctrl),
                child: Text(
                  l10n.purificationBtn,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton(
                onPressed: _exportNotesMarkdown,
                child: Text(
                  l10n.exportNotesBtn,
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Future<void> _showPurificationDialog(
    BookReaderSettings settings,
    BookReaderSettingsController ctrl,
  ) async {
    final l10n = context.l10n;
    final patCtrl = TextEditingController();
    final repCtrl = TextEditingController();
    final result = await showInkModal<({String pat, String rep})>(
      context: context,
      title: l10n.purificationDialogTitle,
      disposables: [patCtrl, repCtrl],
      builder: (ctx) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkTextField(
            controller: patCtrl,
            label: l10n.purificationPatternLabel,
            hintText: l10n.purificationPatternHint,
            monospace: true,
          ),
          const SizedBox(height: 10),
          InkTextField(
            controller: repCtrl,
            label: l10n.purificationReplacementLabel,
            hintText: l10n.purificationReplacementHint,
          ),
        ],
      ),
      actionsBuilder: (ctx) => [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(ctx)
                  .pop((pat: patCtrl.text.trim(), rep: repCtrl.text)),
          child: Text(l10n.addAndApply),
        ),
      ],
    );
    if (result != null && result.pat.isNotEmpty) {
      await ctrl.update(
        (s) => s.copyWith(
          replaceRules: [
            ...s.replaceRules,
            ReplaceRuleConfig(
              name: l10n.purificationBtn,
              pattern: result.pat,
              replacement: result.rep,
              isRegex: true,
            ),
          ],
        ),
      );
      await _loadChapter(_chapterIdx, initialOffset: _anchorCharOffset);
    }
  }
}

/// The paginator and the rendered leaves share one measure of the paper,
/// the margins and the space reserved for each running head and folio.
class _SingleLeafLayout {
  const _SingleLeafLayout(this.scaler);

  final TextScaler scaler;
  static const verticalInset = 12.0;
  static const headGap = 14.0;
  static const footGap = 8.0;

  double get headHeight => math.max(18, scaler.scale(11) * 1.65);
  double get footHeight => math.max(18, scaler.scale(12) * 1.65);
  double get reservedHeight =>
      2 * verticalInset + headGap + footGap + headHeight + footHeight;
}

class _SpreadLayout {
  _SpreadLayout(Size viewport, this.settings, this.scaler)
    : paperSize = settings.boundBook
          ? BoundBookSpread.insetsFor(viewport).deflateSize(viewport)
          : viewport;

  final Size paperSize;
  final BookReaderSettings settings;
  final TextScaler scaler;

  double get outerMargin => settings.boundBook
      ? settings.horizontalPadding * (paperSize.width / 920).clamp(.57, 1.0)
      : settings.horizontalPadding;
  double get innerMargin => settings.boundBook ? outerMargin * 2 + 6 : 22;
  double get verticalInset =>
      settings.boundBook ? (paperSize.height * .013).clamp(3.0, 9.0) : 12;
  double get headGap =>
      settings.boundBook ? (paperSize.height * .035).clamp(8.0, 22.0) : 14;
  double get footGap => settings.boundBook ? headGap : 8;
  double get headHeight => math.max(16, scaler.scale(12) * 1.5);
  double get footHeight => headHeight;
  double get textWidth => (paperSize.width / 2 - outerMargin - innerMargin)
      .clamp(1.0, kMaxSingleReaderWidth);
  double get textHeight => math.max(
    1,
    paperSize.height -
        2 * verticalInset -
        headGap -
        footGap -
        headHeight -
        footHeight,
  );

  EdgeInsets leafPadding({required bool left}) => EdgeInsets.fromLTRB(
    left ? outerMargin : innerMargin,
    verticalInset,
    left ? innerMargin : outerMargin,
    verticalInset,
  );
}

/// Observes a one-finger pull without claiming scroll or PDF zoom gestures.
class _BookmarkPullRegion extends StatefulWidget {
  const _BookmarkPullRegion({
    required this.onPull,
    required this.child,
    this.canStart,
  });

  final VoidCallback? onPull;
  final bool Function(Offset globalPosition)? canStart;
  final Widget child;

  @override
  State<_BookmarkPullRegion> createState() => _BookmarkPullRegionState();
}

class _BookmarkPullRegionState extends State<_BookmarkPullRegion> {
  final _pointers = <int>{};
  Offset? _origin;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        _pointers.add(event.pointer);
        _origin =
            _pointers.length == 1 &&
                widget.onPull != null &&
                (widget.canStart?.call(event.position) ?? true)
            ? event.position
            : null;
      },
      onPointerUp: (event) {
        _pointers.remove(event.pointer);
        final origin = _origin;
        _origin = null;
        if (origin == null) return;
        final delta = event.position - origin;
        if (delta.dy > 0 && isReaderBookmarkSwipe(delta)) {
          widget.onPull?.call();
        }
      },
      onPointerCancel: (event) {
        _pointers.remove(event.pointer);
        _origin = null;
      },
      child: widget.child,
    );
  }
}

class _NativePdfPageCanvas extends StatefulWidget {
  const _NativePdfPageCanvas({
    required this.pdfPath,
    required this.pageIndex,
    required this.platform,
    required this.onBookmarkPull,
  });

  final String pdfPath;
  final int pageIndex;
  final PlatformBridge platform;
  final VoidCallback? onBookmarkPull;

  @override
  State<_NativePdfPageCanvas> createState() => _NativePdfPageCanvasState();
}

class _NativePdfPageCanvasState extends State<_NativePdfPageCanvas> {
  late Future<Uint8List?> _renderedPage;
  final _transform = TransformationController();

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _loadPage();
  }

  @override
  void didUpdateWidget(covariant _NativePdfPageCanvas oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pdfPath != widget.pdfPath ||
        oldWidget.pageIndex != widget.pageIndex ||
        oldWidget.platform != widget.platform) {
      _loadPage();
    }
  }

  void _loadPage() {
    _transform.value = Matrix4.identity();
    _renderedPage = widget.platform.renderPdfPage(
      widget.pdfPath,
      widget.pageIndex,
      scale: 2.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return FutureBuilder<Uint8List?>(
      future: _renderedPage,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        final bytes = snap.data;
        if (bytes == null) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                l10n.pdfUnsupportedPlatform,
                textAlign: TextAlign.center,
              ),
            ),
          );
        }
        return _BookmarkPullRegion(
          onPull: () {
            if (_transform.value.getMaxScaleOnAxis() <= 1.001) {
              widget.onBookmarkPull?.call();
            }
          },
          child: InteractiveViewer(
            key: ValueKey((widget.pdfPath, widget.pageIndex)),
            transformationController: _transform,
            minScale: 1.0,
            maxScale: 4.5,
            child: Center(child: Image.memory(bytes, fit: BoxFit.contain)),
          ),
        );
      },
    );
  }
}

class _ReaderTabBtn extends StatelessWidget {
  const _ReaderTabBtn({
    super.key,
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final InkIcon icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final color = active ? tokens.accentPrimary : tokens.inkMuted;
    return Semantics(
      selected: active,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              AnimatedContainer(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                decoration: BoxDecoration(
                  color: active ? tokens.accentSoft : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: InkIconWidget(icon, size: 19, color: color),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InkRevealClip extends CustomClipper<Path> {
  const _InkRevealClip(this.origin, this.progress);
  final Offset origin;
  final double progress;

  @override
  Path getClip(Size size) {
    final distance = math.max(
      math.max(origin.distance, (origin - Offset(size.width, 0)).distance),
      math.max(
        (origin - Offset(0, size.height)).distance,
        (origin - size.bottomRight(Offset.zero)).distance,
      ),
    );
    return Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()
        ..addOval(Rect.fromCircle(center: origin, radius: distance * progress)),
    );
  }

  @override
  bool shouldReclip(_InkRevealClip oldClipper) =>
      oldClipper.origin != origin || oldClipper.progress != progress;
}

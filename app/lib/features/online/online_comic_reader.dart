import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../data/db/app_database.dart';
import 'online_comic_pages.dart';
import 'online_library.dart';
import 'source_engine.dart';
import 'source_site_actions.dart';

typedef _ComicReading = ({
  OnlineEdition edition,
  List<SourceChapter> chapters,
  int index,
  int page,
  OnlineComicChapter manifest,
});

class OnlineComicReaderPage extends ConsumerStatefulWidget {
  const OnlineComicReaderPage({super.key, required this.workId});

  final int workId;

  @override
  ConsumerState<OnlineComicReaderPage> createState() =>
      _OnlineComicReaderPageState();
}

class _OnlineComicReaderPageState extends ConsumerState<OnlineComicReaderPage> {
  late Future<_ComicReading> _reading;
  SearchCancellation? _operation;
  Future<void> _writes = Future.value();

  OnlineLibrary get _library => ref.read(onlineLibraryProvider);

  @override
  void initState() {
    super.initState();
    _reading = _load();
  }

  @override
  void dispose() {
    _operation?.cancel();
    super.dispose();
  }

  Future<_ComicReading> _load([String? selectedId]) async {
    _operation?.cancel();
    final cancel = _operation = SearchCancellation();
    final library = _library;
    await _writes;
    cancel.check();
    final work = await library.workById(widget.workId);
    final edition = await library.editionById(work.currentEdition!);
    if (library.editionBook(edition).mediaKind != SourceMediaKind.comic) {
      throw const SourceException(SourceErrorKind.unsupported, 'Not a comic');
    }
    final source = await library.sourceById(edition.sourceId);
    try {
      final catalog = await library.catalog(edition, source, cancel);
      final chapters = catalog.where((chapter) => !chapter.volume).toList();
      final saved = await library.mediaPosition(edition, SourceMediaKind.comic);
      final target = selectedId ?? saved?.chapterId;
      final found = chapters.indexWhere(
        (chapter) => chapter.id == target && !chapter.locked,
      );
      final index = found >= 0 ? found : chapters.indexWhere((c) => !c.locked);
      if (index < 0) {
        throw const SourceException(
          SourceErrorKind.locked,
          'No unlocked chapters',
        );
      }
      final chapter = chapters[index];
      final manifest = await library.loadComicChapter(
        edition,
        source,
        chapter,
        index + 1 < chapters.length ? chapters[index + 1] : null,
        cancel,
      );
      final page =
          ((saved?.chapterId == chapter.id ? saved?.position : null) ?? 0)
              .clamp(0, manifest.pageCount - 1);
      cancel.check();
      _record(edition, chapter.id, page);
      return (
        edition: edition,
        chapters: chapters,
        index: index,
        page: page,
        manifest: manifest,
      );
    } on SourceVerificationRequired catch (verification) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || cancel.cancelled) return;
        unawaited(
          showSourceVerificationDialog(
            context,
            source: source,
            verification: verification,
            retry: () => _select(selectedId),
          ),
        );
      });
      rethrow;
    }
  }

  void _record(OnlineEdition edition, String chapter, int page) {
    final library = _library;
    _writes = _writes.then((_) async {
      try {
        await library.saveMediaPosition(
          edition,
          SourceMediaKind.comic,
          chapter,
          page,
        );
      } catch (error) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(localizeError(context.l10n, error))),
          );
        }
      }
    });
  }

  String? _selected;
  void _select(String? id) => setState(() {
    _selected = id;
    _reading = _load(id);
  });

  Future<void> _catalog(_ComicReading reading) async {
    final id = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView.builder(
        itemCount: reading.chapters.length,
        itemBuilder: (context, index) {
          final chapter = reading.chapters[index];
          return ListTile(
            title: Text(chapter.title),
            subtitle: chapter.locked ? Text(context.l10n.onlineLocked) : null,
            enabled: !chapter.locked,
            selected: index == reading.index,
            onTap: chapter.locked
                ? null
                : () => Navigator.pop(context, chapter.id),
          );
        },
      ),
    );
    if (mounted && id != null) _select(id);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<_ComicReading>(
    future: _reading,
    builder: (context, snapshot) {
      final reading = snapshot.connectionState == ConnectionState.done
          ? snapshot.data
          : null;
      if (reading == null) {
        return Scaffold(
          appBar: AppBar(title: Text(context.l10n.formatComicArchive)),
          body:
              snapshot.connectionState == ConnectionState.done &&
                  snapshot.hasError
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(localizeError(context.l10n, snapshot.error!)),
                      TextButton(
                        onPressed: () => _select(_selected),
                        child: Text(context.l10n.retry),
                      ),
                    ],
                  ),
                )
              : const Center(child: CircularProgressIndicator()),
        );
      }
      final chapter = reading.chapters[reading.index];
      void move(int offset) {
        final index = reading.index + offset;
        if (index < 0 || index >= reading.chapters.length) return;
        final target = reading.chapters[index];
        if (target.locked) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(context.l10n.onlineLocked)));
        } else {
          _select(target.id);
        }
      }

      return Scaffold(
        appBar: AppBar(
          title: Text(chapter.title),
          actions: [
            IconButton(
              tooltip: context.l10n.prevChapter,
              icon: const Icon(Icons.skip_previous),
              onPressed: reading.index > 0 ? () => move(-1) : null,
            ),
            IconButton(
              tooltip: context.l10n.nextChapter,
              icon: const Icon(Icons.skip_next),
              onPressed: reading.index + 1 < reading.chapters.length
                  ? () => move(1)
                  : null,
            ),
            IconButton(
              tooltip: context.l10n.readerTabToc,
              icon: const Icon(Icons.list),
              onPressed: () => _catalog(reading),
            ),
          ],
        ),
        body: OnlineComicPages(
          chapterKey: reading.manifest,
          pageCount: reading.manifest.pageCount,
          initialPage: reading.page,
          loadPage: (page, cancel) =>
              _library.loadComicPage(reading.manifest, page, cancel),
          onPageChanged: (page) => _record(reading.edition, chapter.id, page),
        ),
      );
    },
  );
}

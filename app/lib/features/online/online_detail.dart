import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/widgets/floating_surface.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'online_pages.dart';
import 'source_engine.dart';
import 'source_settings.dart';

typedef _Detail = ({
  OnlineWork work,
  OnlineEdition edition,
  OnlineSource source,
  SourceBook book,
  List<SourceChapter> catalog,
  Set<String> cached,
  String? error,
});

class OnlineDetailPage extends ConsumerStatefulWidget {
  const OnlineDetailPage({super.key, required this.workId});
  final int workId;

  @override
  ConsumerState<OnlineDetailPage> createState() => _OnlineDetailPageState();
}

class _OnlineDetailPageState extends ConsumerState<OnlineDetailPage> {
  late Future<_Detail> _details;
  SearchCancellation? _cancel;
  bool _switching = false;
  bool _reverse = false;

  OnlineLibrary get _library => ref.read(onlineLibraryProvider);

  @override
  void initState() {
    super.initState();
    _details = _load();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<_Detail> _load() async {
    _cancel?.cancel();
    final cancel = _cancel = SearchCancellation();
    final library = _library;
    final work = await library.workById(widget.workId);
    var edition = await library.editionById(work.currentEdition!);
    final source = await library.sourceById(edition.sourceId);
    List<SourceChapter> catalog = const [];
    String? error;
    try {
      catalog = await library.catalog(edition, source, cancel);
      edition = await library.editionById(edition.id);
    } catch (failure) {
      error = failure.toString();
    }
    final cached = await library.cachedChapters(edition, source);
    return (
      work: work,
      edition: edition,
      source: source,
      catalog: catalog,
      cached: cached,
      book: library.editionBook(edition),
      error: error,
    );
  }

  void _reload() {
    final pending = _load();
    setState(() {
      _details = pending;
    });
  }

  Future<void> _read([int? chapterIndex]) async {
    await context.push(
      '/reader/online/${widget.workId}${chapterIndex == null ? '' : '?chapter=$chapterIndex'}',
    );
    if (mounted) _reload();
  }

  Future<void> _toggle(bool current) async {
    await _library.setOnShelf(widget.workId, !current);
    if (mounted) _reload();
  }

  Future<void> _switch(_Detail data) async {
    final l10n = context.l10n;
    final library = _library;
    setState(() => _switching = true);
    try {
      final cancel = SearchCancellation();
      _cancel = cancel;
      final sources = await library.sources();
      final editions = await library.editionsFor(data.work.id);
      if (!mounted) return;
      final candidates = <SourceBook>[];
      final author = normalizeTitle(data.work.author);
      if (author.isNotEmpty &&
          !const {'佚名', '未知作者', 'unknown'}.contains(author)) {
        final searchSources = sources.where(
          (source) =>
              editions.every((edition) => edition.sourceId != source.id),
        );
        final discovery = library.search(
          searchSources,
          data.work.title,
          1,
          cancel,
          (result) {
            candidates.addAll(
              result.books.where(
                (book) =>
                    normalizeTitle(book.title) ==
                        normalizeTitle(data.work.title) &&
                    normalizeTitle(book.author) == author,
              ),
            );
          },
        );
        try {
          await discovery.timeout(const Duration(seconds: 15));
        } on TimeoutException {
          cancel.cancel();
        }
        if (!mounted) return;
      }
      if (candidates.isNotEmpty) await library.open([data.book, ...candidates]);
      final alternatives = await library.editionsFor(data.work.id);
      if (!mounted) return;
      final byId = {for (final source in sources) source.id: source};
      final choice = await showModalBottomSheet<OnlineEdition>(
        context: context,
        showDragHandle: true,
        useSafeArea: true,
        builder: (ctx) => ListView(
          shrinkWrap: true,
          children: [
            ListTile(
              title: Text(l10n.onlineSwitch),
              subtitle: Text('${alternatives.length} ${l10n.settingsSources}'),
            ),
            for (final edition in alternatives)
              if (byId[edition.sourceId] case final source?)
                ListTile(
                  leading: SourceBadge(SourceEngineKind.of(source)),
                  title: Text(source.name),
                  subtitle: Text(
                    [
                      library.editionBook(edition).latest,
                      if (source.latency != null) '${source.latency} ms',
                    ].where((value) => value.isNotEmpty).join(' · '),
                  ),
                  trailing: edition.id == data.edition.id
                      ? const Icon(Icons.check)
                      : null,
                  onTap: edition.id == data.edition.id
                      ? null
                      : () => Navigator.of(ctx).pop(edition),
                ),
          ],
        ),
      );
      if (choice == null || !mounted) return;
      final operation = _cancel = SearchCancellation();
      final source = await library.sourceById(choice.sourceId);
      final catalog = await library.catalog(choice, source, operation);
      final readable = catalog.where((chapter) => !chapter.volume).toList();
      var index = await library.alignedIndex(data.work, choice, readable);
      if (index != null && readable[index].locked) index = null;
      if (index == null) {
        if (!mounted) return;
        index = await showModalBottomSheet<int>(
          context: context,
          showDragHandle: true,
          useSafeArea: true,
          builder: (ctx) => Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(title: Text(l10n.onlineSelectChapter)),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: readable.length,
                  itemBuilder: (_, i) => ListTile(
                    title: Text(readable[i].title),
                    enabled: !readable[i].locked,
                    onTap: () => Navigator.of(ctx).pop(i),
                  ),
                ),
              ),
            ],
          ),
        );
      }
      if (index == null || !mounted) return;
      await library.switchSource(
        data.work,
        choice,
        source,
        readable,
        index,
        operation,
      );
      if (mounted) _reload();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _switching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.onlineTitle)),
      body: ResponsiveConstrainedBody(
        child: FutureBuilder<_Detail>(
          future: _details,
          builder: (context, state) {
            final data = state.data;
            if (data == null) {
              if (state.hasError) {
                return Center(child: Text(l10n.sourceInvalid));
              }
              return const Center(child: CircularProgressIndicator());
            }
            final readable = data.catalog
                .where((chapter) => !chapter.volume)
                .toList();
            return Column(
              children: [
                if (_switching || state.connectionState != ConnectionState.done)
                  const LinearProgressIndicator(),
                Expanded(
                  child: CustomScrollView(
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                        sliver: SliverList.list(
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: 92,
                                  height: 130,
                                  child: OnlineCover(
                                    title: data.book.title,
                                    kind: SourceEngineKind.of(data.source),
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        data.book.title,
                                        style: Theme.of(context)
                                            .textTheme
                                            .headlineSmall,
                                      ),
                                      if (data.book.author.isNotEmpty)
                                        Text(data.book.author),
                                      if (data.book.kind.isNotEmpty)
                                        Text(data.book.kind),
                                      if (data.book.latest.isNotEmpty)
                                        Text(data.book.latest),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            FloatingCard(
                              frosted: true,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 2,
                              ),
                              child: Row(
                                children: [
                                  SourceBadge(SourceEngineKind.of(data.source)),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '${data.source.name}${data.source.latency == null ? '' : ' · ${data.source.latency} ms'}',
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: _switching
                                        ? null
                                        : () => _switch(data),
                                    child: Text(l10n.onlineSwitch),
                                  ),
                                ],
                              ),
                            ),
                            if (data.book.intro.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 16,
                                ),
                                child: Text(data.book.intro),
                              ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    '${l10n.onlineCatalog} · ${readable.length} · ${l10n.onlineCached} ${data.cached.length}',
                                  ),
                                ),
                                IconButton(
                                  onPressed: () =>
                                      setState(() => _reverse = !_reverse),
                                  icon: Icon(
                                    _reverse
                                        ? Icons.arrow_upward
                                        : Icons.arrow_downward,
                                  ),
                                ),
                              ],
                            ),
                            if (data.error != null)
                              ListTile(
                                title: Text(data.error!),
                                trailing: TextButton(
                                  onPressed: _reload,
                                  child: Text(l10n.retry),
                                ),
                              ),
                          ],
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        sliver: SliverList.builder(
                          itemCount: data.catalog.length,
                          itemBuilder: (context, index) {
                            final chapter =
                                data.catalog[_reverse
                                    ? data.catalog.length - index - 1
                                    : index];
                            if (chapter.volume) {
                              return ListTile(
                                title: Text(chapter.title),
                                leading: const Icon(Icons.book),
                              );
                            }
                            return ListTile(
                              dense: true,
                              title: Text(chapter.title),
                              trailing: Text(
                                chapter.locked
                                    ? l10n.onlineLocked
                                    : data.cached.contains(chapter.id)
                                    ? l10n.onlineCached
                                    : l10n.onlineUncached,
                              ),
                              enabled: !chapter.locked && !_switching,
                              onTap: () => _read(readable.indexOf(chapter)),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    child: Row(
                      children: [
                        OutlinedButton(
                          onPressed: _switching
                              ? null
                              : () => _toggle(data.work.onShelf),
                          child: Text(
                            data.work.onShelf
                                ? l10n.onlineRemove
                                : l10n.onlineAdd,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: _switching || readable.isEmpty
                                ? null
                                : () => _read(),
                            child: Text(l10n.onlineRead),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

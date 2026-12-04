import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/ink_controls.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/md3_surface.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'source_engine.dart';

String _bytes(int value) {
  if (value < 1024) return '$value B';
  if (value < 1024 * 1024) return '${(value / 1024).toStringAsFixed(1)} KB';
  if (value < 1024 * 1024 * 1024) {
    return '${(value / 1048576).toStringAsFixed(1)} MB';
  }
  return '${(value / 1073741824).toStringAsFixed(1)} GB';
}

final _usageProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(onlineLibraryProvider).watchCacheUsage(),
);
final _optionsProvider = StreamProvider.autoDispose(
  (ref) => ref.watch(onlineLibraryProvider).watchSourceOptions(),
);
final _booksProvider = StreamProvider.autoDispose((ref) {
  final db = ref.watch(onlineLibraryProvider).db;
  return db
      .customSelect(
        r'''
    SELECT e.id, w.title, s.name,
      (SELECT count(*) FROM online_cached_chapters c WHERE c.edition_id=e.id) AS cnt
    FROM online_editions e
      JOIN online_works w ON w.id=e.work_id JOIN online_sources s ON s.id=e.source_id
    WHERE (CASE WHEN json_valid(e.metadata)
                THEN COALESCE(json_extract(e.metadata, '$.mediaKind'), 'text')
                ELSE 'unknown' END) = 'text'
      AND (EXISTS (SELECT 1 FROM online_catalogs t WHERE t.edition_id=e.id)
       OR EXISTS (SELECT 1 FROM online_cached_chapters c WHERE c.edition_id=e.id))
    ORDER BY w.title, s.name
  ''',
        readsFrom: {
          db.onlineEditions,
          db.onlineWorks,
          db.onlineSources,
          db.onlineCatalogs,
          db.onlineCachedChapters,
        },
      )
      .watch();
});

Future<bool> _confirmClear(BuildContext context, String category) async =>
    await showInkModal<bool>(
      context: context,
      title: context.l10n.onlineCacheClearPrompt,
      builder: (context) =>
          Text('$category\n\n${context.l10n.onlineCacheClearHint}'),
      actionsBuilder: (context) => [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.l10n.clear),
        ),
      ],
    ) ??
    false;

class OnlineCachePage extends ConsumerWidget {
  const OnlineCachePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final library = ref.watch(onlineLibraryProvider);
    final usage = ref.watch(_usageProvider);
    final books = ref.watch(_booksProvider);
    final l = context.l10n;
    final tokens = InkBoxTokens.of(context);
    return Scaffold(
      appBar: AppBar(centerTitle: true, title: Text(l.onlineCacheTitle)),
      body: ResponsiveConstrainedBody(
        child: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              usage.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text('$e'),
                data: (size) {
                  final total = size.images + size.books;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      InkCard(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 22,
                        ),
                        child: Row(
                          children: [
                            const _CacheIcon(InkIcon.folder, large: true),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l.onlineCacheTotal,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleSmall,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _bytes(total),
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineLarge
                                        ?.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Row(
                        children: [
                          const InkIconWidget(InkIcon.trash, size: 17),
                          const SizedBox(width: 8),
                          Text(
                            l.onlineCacheCleanup,
                            style: Theme.of(context).textTheme.titleSmall,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(child: Divider()),
                        ],
                      ),
                      const SizedBox(height: 8),
                      for (final item in [
                        (
                          image: true,
                          name: l.onlineCacheImages,
                          hint: l.onlineCacheCovers(size.covers),
                          bytes: size.images,
                        ),
                        (
                          image: false,
                          name: l.onlineCacheBooks,
                          hint: l.onlineCacheCatalogs(size.catalogs),
                          bytes: size.books,
                        ),
                      ])
                        InkCard(
                          padding: EdgeInsets.zero,
                          margin: const EdgeInsets.only(bottom: 10),
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 4,
                            ),
                            leading: _CacheIcon(
                              item.image ? InkIcon.grid : InkIcon.bookshelf,
                            ),
                            title: Text(item.name),
                            subtitle: Text(item.hint),
                            trailing: DecoratedBox(
                              decoration: BoxDecoration(
                                color: tokens.surfaceVariant,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                child: Text(
                                  _bytes(item.bytes),
                                  style: Theme.of(context)
                                      .textTheme
                                      .labelMedium,
                                ),
                              ),
                            ),
                            enabled: item.bytes > 0,
                            onTap: () async {
                              if (!await _confirmClear(context, item.name)) {
                                return;
                              }
                              if (item.image) {
                                await library.clearImages();
                              } else {
                                await library.clearBooks();
                              }
                            },
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (books.asData?.value case final rows?
                  when rows.isNotEmpty) ...[
                const SizedBox(height: 20),
                Text(
                  l.onlineCacheBookList,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                for (final row in rows)
                  ListTile(
                    title: Text(row.read<String>('title')),
                    subtitle: Text(
                      "${row.read<String>('name')} · ${l.onlineCacheCount(row.read<int>('cnt'))}",
                    ),
                    trailing: const InkIconWidget(
                      InkIcon.chevronRight,
                      size: 18,
                    ),
                    onTap: () => showOnlineBookCache(
                      context,
                      editionId: row.read<int>('id'),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CacheIcon extends StatelessWidget {
  const _CacheIcon(this.icon, {this.large = false});
  final InkIcon icon;
  final bool large;
  @override
  Widget build(BuildContext context) {
    final size = large ? 50.0 : 40.0;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: InkBoxTokens.of(context).surfaceVariant,
        borderRadius: BorderRadius.circular(12),
      ),
      child: InkIconWidget(icon, size: large ? 25 : 20),
    );
  }
}

class OnlineSourcePreferencesPage extends ConsumerWidget {
  const OnlineSourcePreferencesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final library = ref.watch(onlineLibraryProvider);
    return Scaffold(
      appBar: AppBar(title: Text(l.onlineCacheSourceSettings)),
      body: ResponsiveConstrainedBody(
        child: SafeArea(
          top: false,
          child: ref
              .watch(_optionsProvider)
              .when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text('$e'),
                data: (options) => ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    InkCard(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          for (final setting in [
                            (
                              name: l.onlineCachePrefetch,
                              value: options.prefetch,
                              min: 0,
                              max: 100,
                              apply: (OnlineSourceOptions opt, int n) =>
                                  opt.copyWith(prefetch: n),
                            ),
                            (
                              name: l.onlineCacheSearchThreads,
                              value: options.searchThreads,
                              min: 1,
                              max: 16,
                              apply: (OnlineSourceOptions opt, int n) =>
                                  opt.copyWith(searchThreads: n),
                            ),
                            (
                              name: l.onlineCacheDownloadThreads,
                              value: options.cacheThreads,
                              min: 1,
                              max: 12,
                              apply: (OnlineSourceOptions opt, int n) =>
                                  opt.copyWith(cacheThreads: n),
                            ),
                          ])
                            ListTile(
                              title: Text(setting.name),
                              trailing: Text('${setting.value}   ›'),
                              onTap: () async {
                                final value = await showInkBottomSheet<int>(
                                  context: context,
                                  builder: (_) => _NumberDialog(
                                    name: setting.name,
                                    initial: setting.value,
                                    min: setting.min,
                                    max: setting.max,
                                  ),
                                );
                                if (value != null) {
                                  await library.saveSourceOptions(
                                    setting.apply(
                                      await library.sourceOptions(),
                                      value,
                                    ),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
        ),
      ),
    );
  }
}

class _NumberDialog extends StatefulWidget {
  const _NumberDialog({
    required this.name,
    required this.initial,
    required this.min,
    required this.max,
  });
  final String name;
  final int initial, min, max;
  @override
  State<_NumberDialog> createState() => _NumberDialogState();
}

class _NumberDialogState extends State<_NumberDialog> {
  late final _text = TextEditingController(text: '${widget.initial}');
  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = int.tryParse(_text.text.trim());
    final valid = n != null && n >= widget.min && n <= widget.max;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(widget.name, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 12),
          TextField(
            autofocus: true,
            controller: _text,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              helperText: context.l10n.onlineCacheRange(widget.min, widget.max),
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) {
              if (valid) Navigator.pop(context, n);
            },
          ),
          const SizedBox(height: 12),
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(context.l10n.cancel),
              ),
              FilledButton(
                onPressed: valid ? () => Navigator.pop(context, n) : null,
                child: Text(context.l10n.confirm),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

Future<void> showOnlineBookCache(
  BuildContext context, {
  required int editionId,
}) => showModalBottomSheet<void>(
  context: context,
  useRootNavigator: true,
  useSafeArea: true,
  isScrollControlled: true,
  showDragHandle: true,
  constraints: const BoxConstraints(maxWidth: kMaxModalWidth),
  builder: (_) => _BookCacheSheet(editionId),
);

class _BookCacheSheet extends ConsumerStatefulWidget {
  const _BookCacheSheet(this.edition);
  final int edition;
  @override
  ConsumerState<_BookCacheSheet> createState() => _BookCacheSheetState();
}

class _BookCacheSheetState extends ConsumerState<_BookCacheSheet> {
  late final _db = ref.read(onlineLibraryProvider).db;
  late final _details = _db
      .customSelect(
        '''
    SELECT w.title, s.name,
      (SELECT count(*) FROM online_cached_chapters c WHERE c.edition_id=e.id AND c.revision=s.revision) AS cnt,
      EXISTS(SELECT 1 FROM online_catalogs t WHERE t.edition_id=e.id)
       OR EXISTS(SELECT 1 FROM online_cached_chapters c WHERE c.edition_id=e.id) AS has_cache
    FROM online_editions e JOIN online_works w ON w.id=e.work_id
      JOIN online_sources s ON s.id=e.source_id WHERE e.id=?
  ''',
        variables: [Variable.withInt(widget.edition)],
        readsFrom: {
          _db.onlineEditions,
          _db.onlineWorks,
          _db.onlineSources,
          _db.onlineCatalogs,
          _db.onlineCachedChapters,
        },
      )
      .watchSingle();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final library = ref.read(onlineLibraryProvider);
    final task = ref.watch(_downloadProvider(widget.edition));
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: StreamBuilder(
          stream: _details,
          builder: (context, snapshot) {
            if (snapshot.hasError) return Text('${snapshot.error}');
            final row = snapshot.data;
            if (row == null) return const LinearProgressIndicator();
            final p = task.progress;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  row.read<String>('title'),
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Text(
                  "${row.read<String>('name')} · ${l.onlineCacheCount(row.read<int>('cnt'))}",
                ),
                const SizedBox(height: 16),
                if (task.running) ...[
                  LinearProgressIndicator(
                    value: p == null || p.total == 0
                        ? null
                        : p.completed / p.total,
                  ),
                  if (p != null) Text('${p.completed} / ${p.total}'),
                ],
                if (task.error case final DownloadPartialFailure partial)
                  Text(l.onlineCachePartial(
                    partial.completed,
                    partial.total,
                    partial.failed,
                  ))
                else if (task.error case final error?)
                  Text(error.toString()),
                if (task.stopped) Text(l.onlineCacheStopped),
                if (task.finished) Text(l.onlineCacheFinished),
                FilledButton(
                  onPressed: task.running ? task.cancel : task.start,
                  child: Text(
                    task.running
                        ? l.cancel
                        : task.error is DownloadPartialFailure
                        ? l.onlineCacheRetryMissing
                        : l.onlineCacheDownload,
                  ),
                ),
                TextButton(
                  onPressed: task.running || row.read<int>('has_cache') == 0
                      ? null
                      : () async {
                          if (!await _confirmClear(
                            context,
                            l.onlineCacheRemove,
                          )) {
                            return;
                          }
                          await library.clearBooks(editionId: widget.edition);
                          if (mounted) {
                            ref.invalidate(_downloadProvider(widget.edition));
                          }
                        },
                  child: Text(l.onlineCacheRemove),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

final _downloadProvider = ChangeNotifierProvider.autoDispose
    .family<_BookDownload, int>(
      (ref, edition) => _BookDownload(
        ref.watch(onlineLibraryProvider),
        edition,
        ref.keepAlive,
      ),
    );

class _BookDownload extends ChangeNotifier {
  _BookDownload(this.library, this.edition, this.keepAlive);
  final OnlineLibrary library;
  final int edition;
  final KeepAliveLink Function() keepAlive;
  SearchCancellation? _token;
  DownloadProgress? progress;
  Object? error;
  bool stopped = false, finished = false, _disposed = false;
  bool get running => _token != null;

  void cancel() => _token?.cancel();

  Future<void> start() async {
    if (running) return;
    final keep = keepAlive();
    final token = _token = SearchCancellation();
    progress = null;
    error = null;
    stopped = false;
    finished = false;
    notifyListeners();
    try {
      await library.downloadBook(edition, token, (value) {
        progress = value;
        if (!_disposed) notifyListeners();
      });
      finished = true;
    } catch (failure) {
      if (token.cancelled) {
        stopped = true;
      } else {
        error = failure;
      }
    } finally {
      _token = null;
      if (!_disposed) notifyListeners();
      keep.close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}

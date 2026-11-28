import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/floating_surface.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'source_engine.dart';
import 'source_settings.dart';
import 'source_transport.dart';

class OnlineShelfPage extends ConsumerWidget {
  const OnlineShelfPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final shelf = ref.watch(onlineShelfProvider);
    return _OnlineMenu(
      title: l10n.onlineTitle,
      action: InkCircleButton(
        icon: const InkIconWidget(InkIcon.plus),
        tooltip: l10n.sourceImport,
        onPressed: () => showSourceImport(context),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 4, 14, 10),
          child: FloatingCard(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            onTap: () => context.push('/online/search'),
            child: Row(
              children: [
                const InkIconWidget(InkIcon.search, size: 17),
                const SizedBox(width: 8),
                Expanded(child: Text(l10n.onlineSearchHint)),
                TextButton(
                  onPressed: () => context.push('/online/search'),
                  child: Text(l10n.search),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: shelf.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(child: Text(l10n.sourceInvalid)),
            data: (entries) => entries.isEmpty
                ? Center(child: Text(l10n.onlineEmpty))
                : GridView.builder(
                    padding: _menuPadding(context),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 165,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 12,
                          childAspectRatio: .62,
                        ),
                    itemCount: entries.length,
                    itemBuilder: (context, index) {
                      final item = entries[index];
                      return InkWell(
                        onTap: () =>
                            context.push('/online/book/${item.work.id}'),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: OnlineCover(
                                title: item.work.title,
                                kind: SourceEngineKind.of(item.source),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              item.work.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    item.source.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodySmall,
                                  ),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '${(item.work.progress * 100).round()}%',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

class OnlineCover extends StatelessWidget {
  const OnlineCover({super.key, required this.title, required this.kind});
  final String title;
  final SourceEngineKind kind;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tokens = InkBoxTokens.of(context);
    return SizedBox.expand(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF363532) : const Color(0xFF272624),
          borderRadius: BorderRadius.circular(5),
          boxShadow: tokens.cardShadows,
          border: Border(left: BorderSide(color: tokens.inkMuted, width: 3)),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Positioned(
              top: 8,
              bottom: 27,
              right: 9,
              child: Container(
                width: 20,
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.symmetric(vertical: 5),
                color: const Color(0xFFF4F0E7),
                child: Text(
                  title,
                  maxLines: 5,
                  overflow: TextOverflow.fade,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    color: Color(0xFF24211D),
                  ),
                ),
              ),
            ),
            Positioned(left: 5, bottom: 5, child: SourceBadge(kind)),
          ],
        ),
      ),
    );
  }
}

EdgeInsets _menuPadding(BuildContext context) =>
    EdgeInsets.fromLTRB(14, 6, 14, MediaQuery.paddingOf(context).bottom + 22);

class _OnlineMenu extends StatelessWidget {
  const _OnlineMenu({
    required this.title,
    required this.action,
    required this.children,
  });
  final String title;
  final Widget action;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SafeArea(
    bottom: false,
    child: ResponsiveConstrainedBody(
      child: Column(
        children: [
          FloatingHeaderBar(title: title, compact: true, actions: [action]),
          ...children,
        ],
      ),
    ),
  );
}

class OnlineSearchPage extends ConsumerStatefulWidget {
  const OnlineSearchPage({super.key});

  @override
  ConsumerState<OnlineSearchPage> createState() => _OnlineSearchPageState();
}

class _OnlineSearchPageState extends ConsumerState<OnlineSearchPage> {
  final _input = TextEditingController();
  final _results = <int, List<SourceBook>>{};
  final _statuses = <int, SourceSearchResult>{};
  final _nextPage = <int, int>{};
  var _query = '';
  SearchCancellation? _cancel;
  SourceEngineKind? _filter;
  int _total = 0, _done = 0;

  @override
  void dispose() {
    _cancel?.cancel();
    _input.dispose();
    super.dispose();
  }

  Future<void> _search({bool reset = true, OnlineSource? retry}) async {
    final query = _input.text.trim();
    if (query.isEmpty) return;
    if (reset) {
      _cancel?.cancel();
      _query = query;
      _statuses.clear();
      _results.clear();
      _nextPage.clear();
      _done = 0;
      _total = 0;
    } else if (_cancel != null) {
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    final library = ref.read(onlineLibraryProvider);
    final cancel = SearchCancellation();
    setState(() => _cancel = cancel);
    try {
      final all = await library.sources();
      if (!mounted || !identical(_cancel, cancel)) return;
      final sources = all
          .where(
            (s) =>
                s.enabled &&
                s.searchable &&
                (retry != null
                    ? s.id == retry.id
                    : reset || _nextPage.containsKey(s.id)),
          )
          .toList();
      setState(() {
        _total = sources.length;
        _done = 0;
      });
      final pages = <int, List<OnlineSource>>{};
      for (final source in sources) {
        pages
            .putIfAbsent(reset ? 1 : _nextPage[source.id] ?? 1, () => [])
            .add(source);
      }
      for (final entry in pages.entries) {
        await library.search(entry.value, _query, entry.key, cancel, (result) {
          if (!mounted || !identical(_cancel, cancel)) return;
          setState(() {
            _done++;
            _statuses[result.source.id] = result;
            if (result.error?.kind == SourceErrorKind.cancelled) {
              _nextPage.remove(result.source.id);
              return;
            }
            if (result.error != null) {
              _nextPage[result.source.id] = entry.key;
              return;
            }
            final known = _results.putIfAbsent(result.source.id, () => []);
            final ids = known.map((book) => book.nativeId).toSet();
            final fresh = result.books
                .where((book) => ids.add(book.nativeId))
                .toList();
            known.addAll(fresh);
            if (fresh.isEmpty) {
              _nextPage.remove(result.source.id);
            } else {
              _nextPage[result.source.id] = entry.key + 1;
            }
          });
        });
      }
    } finally {
      if (mounted && identical(_cancel, cancel)) setState(() => _cancel = null);
    }
  }

  void _stop() {
    _cancel?.cancel();
    setState(() => _cancel = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final engines = _statuses.values
        .map((status) => SourceEngineKind.of(status.source))
        .toSet();
    final shown = groupSearchBooks(
      _results.entries
          .where(
            (entry) =>
                _filter == null ||
                _statuses[entry.key]?.source.engine == _filter!.name,
          )
          .expand((entry) => entry.value),
    );
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _input,
          autofocus: _query.isEmpty,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(hintText: l10n.onlineSearchHint),
          onSubmitted: (_) => _search(),
        ),
        actions: [TextButton(onPressed: _search, child: Text(l10n.search))],
      ),
      body: ResponsiveConstrainedBody(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 22),
          children: [
            if (_query.isNotEmpty) ...[
              if (engines.isNotEmpty)
                Wrap(
                  spacing: 6,
                  children: [
                    for (final kind in <SourceEngineKind?>[null, ...engines])
                      ChoiceChip(
                        label: Text(kind?.label ?? l10n.shelfGroupAll),
                        selected: _filter == kind,
                        onSelected: (_) => setState(() => _filter = kind),
                      ),
                  ],
                ),
              if (_total > 0 || _cancel != null)
                Row(
                  children: [
                    Text('$_done / $_total · ${shown.length}'),
                    const SizedBox(width: 10),
                    if (_cancel != null)
                      Expanded(
                        child: LinearProgressIndicator(
                          value: _total == 0 ? null : _done / _total,
                        ),
                      ),
                    if (_cancel != null)
                      TextButton(
                        onPressed: _stop,
                        child: Text(l10n.onlineStop),
                      ),
                  ],
                ),
              if (shown.isEmpty && _cancel == null)
                ListTile(
                  title: Text(
                    _total == 0 ? l10n.sourceEmpty : l10n.onlineNoResults,
                  ),
                  trailing: _total == 0
                      ? TextButton(
                          onPressed: () => showSourceImport(context),
                          child: Text(l10n.sourceImport),
                        )
                      : null,
                ),
            ],
            for (final group in shown)
              OnlineResultTile(
                group: group,
                kind: SourceEngineKind.of(
                  _statuses[group.first.sourceId]!.source,
                ),
              ),
            for (final result in _statuses.values)
              if (result.error?.kind != SourceErrorKind.cancelled)
                ListTile(
                  dense: true,
                  title: Text(
                    '${result.source.name} · ${result.elapsed.inMilliseconds} ms',
                  ),
                  subtitle: result.error == null
                      ? null
                      : Text(
                          '${sourceStatus(context, result.error!.kind.name)} · ${result.error}',
                        ),
                  trailing: result.error == null
                      ? null
                      : TextButton(
                          onPressed: _cancel == null
                              ? () =>
                                    _search(reset: false, retry: result.source)
                              : null,
                          child: Text(l10n.retry),
                        ),
                ),
            if (_cancel == null &&
                _nextPage.keys.any((id) => _statuses[id]?.error == null))
              TextButton(
                onPressed: () => _search(reset: false),
                child: Text(l10n.onlineMore),
              ),
          ],
        ),
      ),
    );
  }
}

class OnlineResultTile extends ConsumerWidget {
  const OnlineResultTile({super.key, required this.group, required this.kind});
  final List<SourceBook> group;
  final SourceEngineKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final book = group.first;
    final l10n = context.l10n;
    Future<void> open(bool shelf) async {
      final id = await ref
          .read(onlineLibraryProvider)
          .open(group, addToShelf: shelf);
      if (!context.mounted) return;
      if (shelf) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(l10n.onlineAdd)));
      } else {
        context.push('/online/book/$id');
      }
    }

    return Column(
      children: [
        ListTile(
          contentPadding: const EdgeInsets.symmetric(vertical: 8),
          onTap: () => open(false),
          leading: SizedBox(
            width: 42,
            height: 58,
            child: OnlineCover(title: book.title, kind: kind),
          ),
          title: Text(book.title),
          subtitle: Text(
            [
              book.author,
              book.latest,
              if (group.length > 1) '${group.length} ${l10n.settingsSources}',
            ].where((part) => part.isNotEmpty).join(' · '),
            maxLines: 2,
          ),
          trailing: OutlinedButton(
            onPressed: () => open(true),
            child: Text(l10n.onlineAdd),
          ),
        ),
        const Divider(height: 1),
      ],
    );
  }
}

class DiscoverPage extends ConsumerStatefulWidget {
  const DiscoverPage({super.key});

  @override
  ConsumerState<DiscoverPage> createState() => _DiscoverPageState();
}

class _DiscoverPageState extends ConsumerState<DiscoverPage> {
  int? _id;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final sources = ref.watch(onlineSourcesProvider);
    return _OnlineMenu(
      title: l10n.navDiscover,
      action: InkCircleButton(
        icon: const InkIconWidget(InkIcon.plus),
        tooltip: l10n.sourceImport,
        onPressed: () => showSourceImport(context),
      ),
      children: [
        Expanded(
          child: sources.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (_, _) => Center(child: Text(l10n.sourceInvalid)),
            data: (rows) {
              final discoverable = rows
                  .where(
                    (s) => s.enabled && s.discoverEnabled && s.discoverable,
                  )
                  .toList();
              final source = discoverable.where((s) => s.id == _id).firstOrNull;
              if (discoverable.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        rows.isEmpty ? l10n.sourceEmpty : l10n.sourceNoDiscover,
                      ),
                      TextButton(
                        onPressed: () => showSourceImport(context),
                        child: Text(l10n.sourceImport),
                      ),
                    ],
                  ),
                );
              }
              return Padding(
                padding: _menuPadding(context),
                child: Column(
                  children: [
                    FloatingCard(
                      frosted: true,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 2,
                      ),
                      child: DropdownButton<int>(
                        value: source?.id,
                        isExpanded: true,
                        underline: const SizedBox.shrink(),
                        hint: Text(l10n.sourceSelect),
                        items: [
                          for (final item in discoverable)
                            DropdownMenuItem(
                              value: item.id,
                              child: Row(
                                children: [
                                  SourceBadge(SourceEngineKind.of(item)),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      item.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                        onChanged: (id) => setState(() => _id = id),
                      ),
                    ),
                    if (source != null)
                      Expanded(
                        child: _DiscoverResults(
                          key: ValueKey((source.id, source.revision)),
                          source: source,
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DiscoverResults extends ConsumerStatefulWidget {
  const _DiscoverResults({super.key, required this.source});
  final OnlineSource source;

  @override
  ConsumerState<_DiscoverResults> createState() => _DiscoverResultsState();
}

class _DiscoverResultsState extends ConsumerState<_DiscoverResults> {
  SearchCancellation? _cancel;
  List<SourceDiscovery> _entries = const [];
  final _items = <SourceBook>[];
  SourceDiscovery? _current;
  String? _error;
  var _page = 1;
  var _more = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _cancel?.cancel();
    super.dispose();
  }

  Future<void> _choose(SourceDiscovery entry) async {
    if (entry.type != 1) {
      await _load(value: entry);
      return;
    }
    try {
      final url = publicSourceUri(entry.url);
      await const MethodChannel('inkbox/source_script')
          .invokeMethod<void>('browse', {'url': url.toString()});
    } on MissingPluginException {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(context.l10n.sourceUnavailable)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _load({SourceDiscovery? value, bool next = false}) async {
    _cancel?.cancel();
    final cancel = SearchCancellation();
    setState(() {
      _error = null;
      _cancel = cancel;
      if (!next) {
        _current = value;
        _items.clear();
        _page = 1;
        _more = false;
      }
    });
    try {
      final library = ref.read(onlineLibraryProvider);
      if (value == null) {
        final entries = await library.discoverEntries(widget.source, cancel);
        if (mounted && identical(cancel, _cancel)) {
          setState(() => _entries = entries);
        }
      } else {
        final books = await library.discoverBooks(
          widget.source,
          value,
          _page,
          cancel,
        );
        if (!mounted || !identical(cancel, _cancel)) return;
        final ids = _items.map((item) => item.nativeId).toSet();
        final fresh = books.where((book) => ids.add(book.nativeId)).toList();
        setState(() {
          _items.addAll(fresh);
          _more = fresh.isNotEmpty;
          if (_more) _page++;
        });
      }
    } catch (err) {
      if (mounted && identical(cancel, _cancel)) {
        setState(() => _error = err.toString());
      }
    } finally {
      if (mounted && identical(cancel, _cancel)) setState(() => _cancel = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return ListView(
      padding: const EdgeInsets.only(top: 10),
      children: [
        LayoutBuilder(
          builder: (context, constraints) => Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              for (final entry in _entries)
                if (entry.type == 1 && entry.url.isEmpty)
                  SizedBox(
                    width: constraints.maxWidth,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(entry.title),
                    ),
                  )
                else
                  SizedBox(
                    width:
                        SourceEngineKind.of(widget.source) ==
                            SourceEngineKind.legado
                        ? null
                        : switch (entry.width) {
                            3 => constraints.maxWidth,
                            1 => (constraints.maxWidth - 6) / 2,
                            _ => (constraints.maxWidth - 12) / 3,
                          },
                    child: ChoiceChip(
                      label: Text(entry.title, overflow: TextOverflow.ellipsis),
                      selected: _current == entry,
                      onSelected: entry.type > 1 ? null : (_) => _choose(entry),
                    ),
                  ),
            ],
          ),
        ),
        if (_cancel != null) const LinearProgressIndicator(),
        if (_error != null)
          ListTile(
            title: Text(_error!),
            trailing: TextButton(
              onPressed: () => _load(value: _current),
              child: Text(l10n.retry),
            ),
          ),
        if (_current != null &&
            _items.isEmpty &&
            _cancel == null &&
            _error == null)
          ListTile(title: Text(l10n.onlineNoResults)),
        for (final item in _items)
          OnlineResultTile(
            group: [item],
            kind: SourceEngineKind.of(widget.source),
          ),
        if (_more && _cancel == null)
          TextButton(
            onPressed: () => _load(value: _current, next: true),
            child: Text(l10n.onlineMore),
          ),
      ],
    );
  }
}

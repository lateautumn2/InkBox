import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/floating_surface.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'source_engine.dart';
import 'source_import.dart';
import 'source_transport.dart';

class SourceBadge extends StatelessWidget {
  const SourceBadge(this.kind, {super.key});
  final SourceEngineKind kind;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final filled = kind == SourceEngineKind.legado;
    return Tooltip(
      message: kind.label,
      child: Container(
        width: 24,
        height: 24,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? tokens.inkPrimary : tokens.cardSurface,
          borderRadius: BorderRadius.circular(5),
          border: Border.all(color: tokens.inkPrimary),
        ),
        child: Text(
          kind.badge,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.bold,
            color: filled ? tokens.cardSurface : tokens.inkPrimary,
          ),
        ),
      ),
    );
  }
}

String sourceStatus(BuildContext context, String? status) => switch (status) {
  'ok' => context.l10n.sourceHealthy,
  'timeout' => context.l10n.sourceTimeout,
  'network' => context.l10n.sourceNetwork,
  'invalid' => context.l10n.sourceInvalid,
  'unsupported' => context.l10n.sourceUnavailable,
  _ => context.l10n.sourceUnchecked,
};

Future<void> showSourceImport(BuildContext context, {String? link}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      useRootNavigator: true,
      constraints: const BoxConstraints(maxWidth: kMaxModalWidth),
      backgroundColor: Colors.transparent,
      builder: (_) => _SourceImportSheet(link: link),
    );

class SourceSettings extends ConsumerStatefulWidget {
  const SourceSettings({super.key});

  @override
  ConsumerState<SourceSettings> createState() => _SourceSettingsState();
}

class _SourceSettingsState extends ConsumerState<SourceSettings> {
  final _checks = <int, SearchCancellation>{};
  SourceEngineKind? _filter;

  @override
  void dispose() {
    for (final cancel in _checks.values) {
      cancel.cancel();
    }
    super.dispose();
  }

  Future<void> _check(OnlineSource source) async {
    if (!mounted || _checks.containsKey(source.id)) return;
    final cancel = SearchCancellation();
    setState(() => _checks[source.id] = cancel);
    try {
      await ref.read(onlineLibraryProvider).check(source, cancel);
    } finally {
      if (mounted) setState(() => _checks.remove(source.id));
    }
  }

  Future<void> _checkAll(List<OnlineSource> sources) async {
    final library = ref.read(onlineLibraryProvider);
    final queue = sources.where((source) => source.enabled).iterator;
    Future<void> run() async {
      while (mounted && queue.moveNext()) {
        final source = await library.sourceById(queue.current.id);
        if (source.enabled) await _check(source);
      }
    }

    await Future.wait(List.generate(3, (_) => run()));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final library = ref.watch(onlineLibraryProvider);
    final sources = ref.watch(onlineSourcesProvider);
    return ResponsiveConstrainedBody(
      child: sources.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text(l10n.sourceInvalid)),
        data: (all) {
          final groups = <String, List<OnlineSource>>{};
          for (final source in all) {
            if (_filter == null || source.engine == _filter!.name) {
              groups.putIfAbsent(source.sourceGroup, () => []).add(source);
            }
          }
          return ListView(
            padding: EdgeInsets.fromLTRB(
              14,
              8,
              14,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilledButton.icon(
                    onPressed: () => showSourceImport(context),
                    icon: const Icon(Icons.add),
                    label: Text(l10n.sourceImport),
                  ),
                  OutlinedButton.icon(
                    onPressed: _checks.isEmpty && all.any((s) => s.enabled)
                        ? () => _checkAll(all)
                        : null,
                    icon: const Icon(Icons.bolt),
                    label: Text(l10n.sourceCheckAll),
                  ),
                ],
              ),
              if (all.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 36),
                  child: Text(l10n.sourceEmpty),
                )
              else
                Wrap(
                  spacing: 8,
                  children: [
                    for (final kind in <SourceEngineKind?>[
                      null,
                      ...SourceEngineKind.values,
                    ])
                      ChoiceChip(
                        label: Text(kind?.label ?? l10n.shelfGroupAll),
                        selected: _filter == kind,
                        onSelected: (_) => setState(() => _filter = kind),
                      ),
                  ],
                ),
              for (final group in groups.entries) ...[
                if (group.key.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 6),
                    child: Text(group.key),
                  ),
                for (final source in group.value)
                  FloatingCard(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          secondary: SourceBadge(SourceEngineKind.of(source)),
                          title: Text(source.name),
                          subtitle: Text(
                            [
                              if (source.sourceUrl.isNotEmpty) source.sourceUrl,
                              sourceStatus(context, source.health),
                              if (source.latency != null)
                                '${source.latency} ms',
                              if (source.checkedAt != null)
                                MaterialLocalizations.of(context)
                                    .formatShortDate(
                                      DateTime.fromMillisecondsSinceEpoch(
                                        source.checkedAt!,
                                      ),
                                    ),
                            ].join(' · '),
                          ),
                          value: source.enabled,
                          onChanged: (value) {
                            if (!value) _checks[source.id]?.cancel();
                            library.setEnabled(source.id, value);
                          },
                        ),
                        Wrap(
                          spacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (source.discoverable)
                              FilterChip(
                                label: Text(l10n.sourceEnableDiscover),
                                selected: source.discoverEnabled,
                                onSelected: source.enabled
                                    ? (value) =>
                                          library.setDiscovery(source.id, value)
                                    : null,
                              ),
                            if (_checks.containsKey(source.id))
                              const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            else
                              TextButton(
                                onPressed: () => _check(source),
                                child: Text(l10n.sourceCheck),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _SourceImportSheet extends ConsumerStatefulWidget {
  const _SourceImportSheet({this.link});
  final String? link;

  @override
  ConsumerState<_SourceImportSheet> createState() => _SourceImportSheetState();
}

class _SourceImportSheetState extends ConsumerState<_SourceImportSheet> {
  final _text = TextEditingController();
  final _checked = <SourceDraft>{};
  final _cancel = SearchCancellation();
  SourcePreview? _preview;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final link = widget.link;
    if (link != null) {
      _text.text = link;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _load(() async => link);
      });
    }
  }

  @override
  void dispose() {
    _cancel.cancel();
    _text.dispose();
    super.dispose();
  }

  Future<void> _load(Future<String?> Function() input) async {
    if (_busy) return;
    final library = ref.read(onlineLibraryProvider);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final text = await input();
      if (text == null) return;
      final preview = await library.importer.preview(text, _cancel);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _checked
          ..clear()
          ..addAll(preview.sources);
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _checked.clear();
          _error = error.toString();
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _pickFile() async {
    final file = await openFile(
      acceptedTypeGroups: [
        const XTypeGroup(
          label: 'JSON / HTML',
          extensions: ['json', 'html', 'htm'],
          mimeTypes: ['application/json', 'text/html', 'text/plain'],
          uniformTypeIdentifiers: [
            'public.json',
            'public.html',
            'public.plain-text',
          ],
        ),
      ],
    );
    if (file == null) return null;
    if (await file.length() > SourceImporter.maxFileSize) {
      throw const FormatException('Source file is too large');
    }
    return decodeSourceText(await file.readAsBytes());
  }

  Future<void> _import() async {
    setState(() => _busy = true);
    try {
      await ref.read(onlineLibraryProvider).importSources(_checked.toList());
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final existing =
        ref.watch(onlineSourcesProvider).valueOrNull ?? const <OnlineSource>[];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: FloatingCard(
          frosted: true,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          padding: EdgeInsets.zero,
          child: SafeArea(
            top: false,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(18, 0, 18, 18),
              children: [
                Center(
                  child: Container(
                    width: 36,
                    height: 4,
                    margin: const EdgeInsets.symmetric(vertical: 10),
                    decoration: BoxDecoration(
                      color: InkBoxTokens.of(context).inkMuted
                          .withValues(alpha: .45),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                Text(
                  l10n.sourceImport,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _text,
                  enabled: !_busy,
                  maxLines: 2,
                  decoration: InputDecoration(hintText: l10n.sourceInput),
                  onChanged: (_) => setState(() {
                    _preview = null;
                    _checked.clear();
                    _error = null;
                  }),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.sourceImportHelp,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                Wrap(
                  spacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _load(() async => _text.text),
                      child: Text(l10n.sourcePreview),
                    ),
                    OutlinedButton(
                      onPressed: _busy
                          ? null
                          : () => _load(
                              () async => (await Clipboard.getData(
                                Clipboard.kTextPlain,
                              ))?.text,
                            ),
                      child: Text(l10n.sourceClipboard),
                    ),
                    OutlinedButton(
                      onPressed: _busy ? null : () => _load(_pickFile),
                      child: Text(l10n.sourceFile),
                    ),
                  ],
                ),
                if (_busy) const LinearProgressIndicator(),
                if (_error != null) Text(_error!),
                if (_preview case final preview?) ...[
                  for (final issue in preview.issues)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Text(issue),
                    ),
                  for (final draft in preview.sources)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      secondary: SourceBadge(draft.engine),
                      value: _checked.contains(draft),
                      title: Text(draft.name),
                      subtitle: Text(
                        [
                          if (draft.url.isNotEmpty) draft.url,
                          if (existing.any(
                            (s) =>
                                s.engine == draft.engine.name &&
                                s.identity == draft.identity,
                          ))
                            l10n.sourceReplace,
                          if (!draft.searchable && !draft.discoverable)
                            l10n.sourceUnavailable,
                        ].join(' · '),
                      ),
                      onChanged: _busy
                          ? null
                          : (value) => setState(() {
                              if (value == true) {
                                _checked.add(draft);
                              } else {
                                _checked.remove(draft);
                              }
                            }),
                    ),
                  FilledButton(
                    onPressed: _busy || _checked.isEmpty ? null : _import,
                    child: Text('${l10n.sourceImport} (${_checked.length})'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

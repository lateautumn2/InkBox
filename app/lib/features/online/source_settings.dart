import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/ink_controls.dart';
import '../../core/widgets/md3_surface.dart';
import '../../core/widgets/ink_status_panel.dart';
import '../../core/widgets/ink_wash.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'source_engine.dart';
import 'source_import.dart';
import 'source_site_actions.dart';
import 'source_transport.dart';

class SourceBadge extends StatelessWidget {
  const SourceBadge(this.kind, {super.key, this.size = 18, this.muted = false});
  final SourceEngineKind kind;
  final double size;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final filled = kind == SourceEngineKind.legado;
    return Tooltip(
      message: kind.label,
      child: Opacity(
        opacity: muted ? .55 : 1,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: filled ? tokens.inkPrimary : tokens.cardSurface,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: tokens.inkPrimary),
          ),
          child: Text(
            kind.badge,
            style: TextStyle(
              fontFamily: inkTitleFont,
              fontSize: size * .57,
              fontWeight: FontWeight.bold,
              color: filled ? tokens.cardSurface : tokens.inkPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

String sourceStatus(BuildContext context, String? status) => switch (status) {
  'ok' => context.l10n.sourceHealthy,
  'no_results' => context.l10n.sourceCheckEmpty,
  'timeout' => context.l10n.sourceTimeout,
  'network' => context.l10n.sourceNetwork,
  'verification' => context.l10n.sourceVerification,
  'invalid' => context.l10n.sourceInvalid,
  'unsupported' => context.l10n.sourceUnavailable,
  _ => context.l10n.sourceUnchecked,
};

String sourceErrorText(BuildContext context, Object error) => switch (error) {
  NonPublicSourceAddress() => context.l10n.sourceImportNonPublicAddress,
  _ => error.toString(),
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

enum _SourceCategoryFilter { all, legado, qingyue }

enum _SourceStatusFilter { all, enabled, disabled, failed }

class _SourceSettingsState extends ConsumerState<SourceSettings> {
  final _checks = <int, SearchCancellation>{};
  final _changingGroups = <String>{};
  SearchCancellation? _batchCheck;
  final _searchController = TextEditingController();
  _SourceCategoryFilter _categoryFilter = _SourceCategoryFilter.all;
  _SourceStatusFilter _statusFilter = _SourceStatusFilter.all;
  String _query = '';

  bool _hasFailed(OnlineSource source) =>
      source.health != null &&
      source.health != 'ok' &&
      source.health != 'no_results';

  bool _includes(OnlineSource source) {
    final matchesCategory = switch (_categoryFilter) {
      _SourceCategoryFilter.all => true,
      _SourceCategoryFilter.legado =>
        SourceEngineKind.of(source) == SourceEngineKind.legado,
      _SourceCategoryFilter.qingyue =>
        SourceEngineKind.of(source) == SourceEngineKind.qingyue,
    };
    if (!matchesCategory) return false;
    return switch (_statusFilter) {
      _SourceStatusFilter.all => true,
      _SourceStatusFilter.enabled => source.enabled,
      _SourceStatusFilter.disabled => !source.enabled,
      _SourceStatusFilter.failed => _hasFailed(source),
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    _batchCheck?.cancel();
    for (final cancel in _checks.values) {
      cancel.cancel();
    }
    super.dispose();
  }

  Future<void> _confirmDelete(OnlineSource source) async {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.delete),
        content: Text(l10n.sourceDeleteConfirm(source.name)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: colors.error,
              foregroundColor: colors.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _checks.remove(source.id)?.cancel();
    await ref.read(onlineLibraryProvider).deleteSource(source.id);
  }

  Future<void> _setGroupEnabled(
    String group,
    List<int> ids,
    bool enabled,
  ) async {
    if (!mounted || ids.isEmpty || _changingGroups.contains(group)) return;
    setState(() => _changingGroups.add(group));
    try {
      await ref.read(onlineLibraryProvider).setSourcesEnabled(ids, enabled);
      if (!enabled) {
        for (final id in ids) {
          _checks[id]?.cancel();
        }
      }
    } catch (_) {
      if (mounted) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.showSnackBar(
          SnackBar(content: Text(context.l10n.sourceToggleFailed)),
        );
      }
    } finally {
      if (mounted) setState(() => _changingGroups.remove(group));
    }
  }

  Future<void> _check(OnlineSource source, {SearchCancellation? batch}) async {
    if (!mounted || _checks.containsKey(source.id) || batch?.cancelled == true) {
      return;
    }
    final cancel = SearchCancellation();
    final unlink = batch?.listen(cancel.cancel);
    setState(() => _checks[source.id] = cancel);
    try {
      await ref.read(onlineLibraryProvider).check(source, cancel);
    } catch (_) {
      if (batch != null) rethrow;
      _showCheckError();
    } finally {
      unlink?.call();
      if (mounted) setState(() => _checks.remove(source.id));
    }
  }

  void _showCheckError() {
    if (!mounted) return;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(content: Text(context.l10n.sourceCheckError)),
    );
  }

  Future<void> _checkAll(List<OnlineSource> sources) async {
    if (_batchCheck != null) return;
    final library = ref.read(onlineLibraryProvider);
    final queue = sources.where((source) => source.enabled).iterator;
    final batch = SearchCancellation();
    setState(() => _batchCheck = batch);
    Future<void> run() async {
      try {
        while (mounted && !batch.cancelled && queue.moveNext()) {
          final source = await library.findSourceById(queue.current.id);
          if (source != null && source.enabled) {
            await _check(source, batch: batch);
          }
        }
      } catch (_) {
        if (!batch.cancelled) _showCheckError();
        batch.cancel();
      }
    }

    try {
      await Future.wait(List.generate(3, (_) => run()));
    } finally {
      if (mounted) setState(() => _batchCheck = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final library = ref.watch(onlineLibraryProvider);
    final tokens = InkBoxTokens.of(context);
    final batch = _batchCheck;
    return ResponsiveConstrainedBody(
      child: ref
          .watch(onlineSourcesProvider)
          .when(
            loading: () => InkStatusPanel(title: l10n.loading, loading: true),
            error: (_, _) => InkStatusPanel(
              title: l10n.sourceInvalid,
              error: true,
              actionLabel: l10n.retry,
              onAction: () => ref.invalidate(onlineSourcesProvider),
            ),
            data: (all) {
              final groups = <String, List<OnlineSource>>{};
              for (final source
                  in all
                      .where(_includes)
                      .where(
                        (source) => [
                          source.name,
                          source.sourceGroup,
                          source.sourceUrl,
                        ].any((value) => value.toLowerCase().contains(_query)),
                      )) {
                groups.putIfAbsent(source.sourceGroup, () => []).add(source);
              }
              final categoryFilters = [
                (_SourceCategoryFilter.all, l10n.shelfGroupAll, null),
                (
                  _SourceCategoryFilter.legado,
                  SourceEngineKind.legado.label,
                  SourceEngineKind.legado,
                ),
                (
                  _SourceCategoryFilter.qingyue,
                  SourceEngineKind.qingyue.label,
                  SourceEngineKind.qingyue,
                ),
              ];
              final statusFilters = [
                (_SourceStatusFilter.all, l10n.shelfGroupAll),
                (_SourceStatusFilter.enabled, l10n.sourceEnabledOnly),
                (_SourceStatusFilter.disabled, l10n.sourceDisabledOnly),
                (_SourceStatusFilter.failed, l10n.sourceFailed),
              ];
              return ListView(
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  MediaQuery.paddingOf(context).bottom + 24,
                ),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => showSourceImport(context),
                          icon: const InkIconWidget(InkIcon.plus, size: 16),
                          label: Text(l10n.sourceImport),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: batch != null
                              ? (batch.cancelled
                                    ? null
                                    : () => setState(batch.cancel))
                              : (_checks.isEmpty &&
                                        all.any((source) => source.enabled)
                                    ? () => _checkAll(all)
                                    : null),
                          icon: InkIconWidget(
                            _batchCheck == null ? InkIcon.refresh : InkIcon.close,
                            size: 15,
                          ),
                          label: Text(
                            _batchCheck == null
                                ? l10n.sourceCheckAll
                                : l10n.sourceCheckCancel,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (all.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      child: Text(l10n.sourceEmpty),
                    )
                  else ...[
                    const SizedBox(height: 12),
                    InkTextField(
                      controller: _searchController,
                      hintText: l10n.sourcePickerHint,
                      prefixIcon: InkIcon.search,
                      suffix: _query.isEmpty
                          ? null
                          : IconButton(
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _query = '');
                              },
                              tooltip: l10n.cancel,
                              constraints: const BoxConstraints.tightFor(
                                width: 32,
                                height: 32,
                              ),
                              padding: EdgeInsets.zero,
                              icon: InkIconWidget(
                                InkIcon.close,
                                size: 16,
                                color: tokens.inkMuted,
                              ),
                            ),
                      onChanged: (value) =>
                          setState(() => _query = value.trim().toLowerCase()),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final kind in SourceEngineKind.values) ...[
                            SourceBadge(kind, size: 15),
                            Text(
                              '${all.where((source) => SourceEngineKind.of(source) == kind).length}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                          InkTag(
                            '${l10n.sourceEnabledOnly} ${all.where((source) => source.enabled).length}/${all.length}',
                          ),
                          if (all.any(_hasFailed))
                            InkTag(
                              '${l10n.sourceFailed} ${all.where(_hasFailed).length}',
                              warning: true,
                            ),
                        ],
                      ),
                    ),
                    _filterGroupRow(
                      context,
                      tokens: tokens,
                      label: l10n.sourceFilterCategory,
                      chips: [
                        for (final (filter, label, kind) in categoryFilters)
                          InkFilterChip(
                            label: label,
                            leading: kind == null
                                ? null
                                : SourceBadge(kind, size: 14),
                            selected: _categoryFilter == filter,
                            onTap: () =>
                                setState(() => _categoryFilter = filter),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _filterGroupRow(
                      context,
                      tokens: tokens,
                      label: l10n.sourceFilterStatus,
                      chips: [
                        for (final (filter, label) in statusFilters)
                          InkFilterChip(
                            label: label,
                            selected: _statusFilter == filter,
                            onTap: () => setState(() => _statusFilter = filter),
                          ),
                      ],
                    ),
                  ],
                  if (all.isNotEmpty && groups.isEmpty)
                    InkStatusPanel(
                      title: l10n.onlineNoResults,
                      icon: InkIcon.search,
                      actionLabel: l10n.clear,
                      onAction: () {
                        _searchController.clear();
                        setState(() {
                          _query = '';
                          _categoryFilter = _SourceCategoryFilter.all;
                          _statusFilter = _SourceStatusFilter.all;
                        });
                      },
                    ),
                  for (final group in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 18, 4, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              group.key.isEmpty
                                  ? l10n.settingsSources
                                  : group.key,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ),
                          Text(
                            '${group.value.length}',
                            style: TextStyle(color: tokens.inkMuted),
                          ),
                          PopupMenuButton<bool>(
                            key: ValueKey(('source-group-actions', group.key)),
                            tooltip: l10n.sourceGroupActions,
                            enabled: !_changingGroups.contains(group.key),
                            onSelected: (enabled) => _setGroupEnabled(
                              group.key,
                              [
                                for (final source in group.value)
                                  if (source.enabled != enabled) source.id,
                              ],
                              enabled,
                            ),
                            itemBuilder: (_) {
                              final enabledCount = group.value
                                  .where((source) => source.enabled)
                                  .length;
                              final disabledCount =
                                  group.value.length - enabledCount;
                              return [
                                PopupMenuItem(
                                  value: true,
                                  enabled: disabledCount > 0,
                                  child: Text(
                                    l10n.sourceEnableShown(disabledCount),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: false,
                                  enabled: enabledCount > 0,
                                  child: Text(
                                    l10n.sourceDisableShown(enabledCount),
                                  ),
                                ),
                              ];
                            },
                          ),
                        ],
                      ),
                    ),
                    for (final source in group.value)
                      _sourceRow(context, library, source),
                  ],
                ],
              );
            },
          ),
    );
  }

  Widget _sourceRow(
    BuildContext context,
    OnlineLibrary library,
    OnlineSource source,
  ) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final checked = source.checkedAt;
    final domain = Uri.tryParse(source.sourceUrl)?.host;
    final endpoint = domain == null || domain.isEmpty
        ? source.sourceUrl
        : domain;
    final checking = _checks.containsKey(source.id);
    return InkCard(
      key: ValueKey(source.id),
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 9, 12, 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            spacing: 10,
            children: [
              SourceBadge(SourceEngineKind.of(source), muted: !source.enabled),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: source.enabled
                            ? tokens.inkPrimary
                            : tokens.inkMuted,
                      ),
                    ),
                    if (endpoint.isNotEmpty)
                      Tooltip(
                        message: source.sourceUrl,
                        child: Text(
                          endpoint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                  ],
                ),
              ),
              Semantics(
                label: source.name,
                child: InkSwitch(
                  value: source.enabled,
                  onChanged: (value) {
                    if (!value) _checks[source.id]?.cancel();
                    library.setEnabled(source.id, value);
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              InkTag(
                sourceStatus(context, source.health),
                warning: _hasFailed(source),
              ),
              if (source.latency case final latency?)
                Text(
                  '$latency ms',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              if (checked != null)
                Text(
                  MaterialLocalizations.of(context).formatShortDate(
                    DateTime.fromMillisecondsSinceEpoch(checked),
                  ),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
            ],
          ),
          Divider(height: 12, color: tokens.subtleBorder),
          Wrap(
            spacing: 10,
            runSpacing: 3,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (source.discoverable)
                InkFilterChip(
                  label: l10n.sourceEnableDiscover,
                  selected: source.discoverEnabled,
                  onTap: source.enabled
                      ? () => library.setDiscovery(
                          source.id,
                          !source.discoverEnabled,
                        )
                      : null,
                ),
              TextButton.icon(
                onPressed: checking ? null : () => _check(source),
                icon: checking
                    ? const SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const InkIconWidget(InkIcon.refresh, size: 14),
                label: Text(l10n.sourceCheck),
              ),
              SourceLoginActions(source: source),
              TextButton.icon(
                onPressed: () => _confirmDelete(source),
                style: TextButton.styleFrom(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                icon: InkIconWidget(
                  InkIcon.trash,
                  size: 14,
                  color: Theme.of(context).colorScheme.error,
                ),
                label: Text(l10n.delete),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _filterGroupRow(
    BuildContext context, {
    required InkBoxTokens tokens,
    required String label,
    required List<Widget> chips,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: tokens.inkMuted,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(spacing: 7, children: chips),
          ),
        ),
      ],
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
  final _linkFocus = FocusNode();
  int _input = 0;
  final _checked = <SourceDraft>{};
  final _cancel = SearchCancellation();
  SourcePreview? _preview;
  Map<SourceDraft, SourceImportEntry> _plan = const {};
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
    _linkFocus.dispose();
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
      if (!mounted) return;
      if (text.trim().isEmpty) {
        setState(() {
          _preview = null;
          _checked.clear();
        });
        return;
      }
      final preview = await library.importer.preview(text, _cancel);
      if (!mounted) return;
      final plan = await library.planSourceImport(preview.sources);
      if (!mounted) return;
      setState(() {
        _preview = preview;
        _plan = plan;
        _checked
          ..clear()
          ..addAll(
            plan.keys.where(
              (draft) => plan[draft]!.change == SourceImportChange.add,
            ),
          );
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _preview = null;
          _checked.clear();
          final l10n = context.l10n;
          _error = switch (error) {
            SourceWebPageException() => l10n.sourceWebPageHint,
            NonPublicSourceAddress() => sourceErrorText(context, error),
            SourceAddressException() => l10n.sourceImportAddressHint,
            SourceException(kind: final kind, message: final message) =>
              '${sourceStatus(context, kind.name)} · $message',
            FormatException(:final message) =>
              '${l10n.sourceInvalid} · $message',
            _ => error.toString(),
          };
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
      await ref
          .read(onlineLibraryProvider)
          .importSources(_checked.toList(), plan: _plan);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          if (error is SourceImportConflict) {
            _preview = null;
            _checked.clear();
            _error = context.l10n.sourceImportConflict;
          } else {
            _error = error.toString();
          }
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final preview = _preview;
    final sources = preview?.sources ?? const <SourceDraft>[];
    SourceImportChange change(SourceDraft draft) => _plan[draft]!.change;
    bool unchanged(SourceDraft draft) =>
        change(draft) == SourceImportChange.unchanged;
    String label(SourceImportChange change) => switch (change) {
      SourceImportChange.add => l10n.sourceImportNew,
      SourceImportChange.update => l10n.sourceImportUpdate,
      SourceImportChange.unchanged => l10n.sourceImportUnchanged,
    };
    final inputs = [
      (
        InkIcon.online,
        l10n.sourceLink,
        () {
          setState(() => _input = 0);
          _linkFocus.requestFocus();
        },
      ),
      (
        InkIcon.note,
        l10n.sourceClipboard,
        () {
          _linkFocus.unfocus();
          setState(() => _input = 1);
          _load(() async {
            final value = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
            if (!mounted) return null;
            _text.text = value ?? '';
            return _text.text;
          });
        },
      ),
      (
        InkIcon.importTray,
        l10n.sourceFile,
        () {
          _linkFocus.unfocus();
          setState(() => _input = 2);
          _load(_pickFile);
        },
      ),
    ];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: InkBottomSheetSurface(
          showDragHandle: false,
          padding: EdgeInsets.zero,
          child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                    children: [
                      Center(
                        child: Container(
                          width: 36,
                          height: 4,
                          margin: const EdgeInsets.only(top: 9, bottom: 11),
                          decoration: BoxDecoration(
                            color: tokens.inkMuted.withValues(alpha: .42),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Wrap(
                        spacing: 10,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            l10n.sourceImport,
                            style: const TextStyle(
                              fontFamily: inkTitleFont,
                              fontSize: 19,
                              letterSpacing: 2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          InkTag(l10n.sourceAutoDetect),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        spacing: 7,
                        children: [
                          for (final (index, (icon, label, action))
                              in inputs.indexed)
                            Expanded(
                              child: _ImportMethod(
                                icon: InkIconWidget(icon, size: 16),
                                label: label,
                                selected: _input == index,
                                onTap: _busy ? null : action,
                              ),
                            ),
                          Expanded(
                            child: Tooltip(
                              message: l10n.sourceUnavailable,
                              child: _ImportMethod(
                                icon: const Icon(Icons.qr_code_scanner, size: 16),
                                label: l10n.sourceScan,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 9),
                      TextField(
                        controller: _text,
                        focusNode: _linkFocus,
                        enabled: !_busy,
                        keyboardType: TextInputType.url,
                        textInputAction: TextInputAction.done,
                        autocorrect: false,
                        enableSuggestions: false,
                        onSubmitted: (_) => _load(() async => _text.text),
                        decoration: InputDecoration(
                          hintText: l10n.sourceInput,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 12,
                          ),
                        ),
                        onChanged: (_) => setState(() {
                          _preview = null;
                          _checked.clear();
                          _error = null;
                        }),
                      ),
                      const SizedBox(height: 7),
                      Text(
                        l10n.sourceImportHelp,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: TextButton(
                          onPressed: _busy || _text.text.trim().isEmpty
                              ? null
                              : () => _load(() async => _text.text),
                          child: Text(l10n.sourcePreview),
                        ),
                      ),
                      if (_busy) const LinearProgressIndicator(),
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          child: Text(
                            error,
                            style: TextStyle(color: tokens.accentWarm),
                          ),
                        ),
                      if (preview != null) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            InkTag('${l10n.settingsSources} ${sources.length}'),
                            for (final kind in SourceEngineKind.values) ...[
                              SourceBadge(kind, size: 14),
                              Text(
                                '${sources.where((source) => source.engine == kind).length}',
                                style: const TextStyle(fontSize: 11),
                              ),
                            ],
                            for (final kind in SourceImportChange.values)
                              if (sources.any((draft) => change(draft) == kind))
                                InkTag(
                                  '${label(kind)} ${sources.where((draft) => change(draft) == kind).length}',
                                  warning: kind == SourceImportChange.update,
                                ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        for (final issue in preview.issues)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Text(issue),
                          ),
                        for (final draft in sources) ...[
                          const Divider(height: 1),
                          InkWell(
                            onTap: _busy || unchanged(draft)
                                ? null
                                : () => setState(() {
                                    if (!_checked.remove(draft)) {
                                      _checked.add(draft);
                                    }
                                  }),
                            child: Row(
                              children: [
                                Checkbox(
                                  value: _checked.contains(draft),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  visualDensity: VisualDensity.compact,
                                  onChanged: _busy || unchanged(draft)
                                      ? null
                                      : (checked) => setState(() {
                                          if (checked == true) {
                                            _checked.add(draft);
                                          } else {
                                            _checked.remove(draft);
                                          }
                                        }),
                                ),
                                SourceBadge(draft.engine, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 9,
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Wrap(
                                          spacing: 6,
                                          crossAxisAlignment:
                                              WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              draft.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (change(draft) !=
                                                SourceImportChange.add)
                                              InkTag(
                                                label(change(draft)),
                                                warning:
                                                    change(draft) ==
                                                    SourceImportChange.update,
                                              ),
                                          ],
                                        ),
                                        Text(
                                          [
                                            if (draft.url.isNotEmpty) draft.url,
                                            if (!draft.searchable &&
                                                !draft.discoverable)
                                              l10n.sourceUnavailable,
                                          ].join(' · '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ],
                  ),
                ),
                if (preview != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 6, 18, 14),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: _busy || _checked.isEmpty ? null : _import,
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(0, 44),
                        ),
                        child: Text('${l10n.sourceImport} (${_checked.length})'),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ),
    );
  }
}

class _ImportMethod extends StatelessWidget {
  const _ImportMethod({
    required this.icon,
    required this.label,
    this.selected = false,
    this.onTap,
  });

  final Widget icon;
  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 9),
          minimumSize: const Size(0, 57),
          side: BorderSide(
            color: selected ? tokens.inkPrimary : tokens.subtleBorder,
            width: selected ? 1.5 : 1,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            icon,
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}

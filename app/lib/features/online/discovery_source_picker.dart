import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/ink_controls.dart';
import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_settings.dart';

enum DiscoverySourceOrder { imported, name, latency }

class DiscoverySourcePicker extends StatefulWidget {
  const DiscoverySourcePicker({
    super.key,
    required this.sources,
    required this.selected,
    required this.initialOrder,
    required this.onOrderChanged,
  });

  final List<OnlineSource> sources;
  final int selected;
  final DiscoverySourceOrder initialOrder;
  final ValueChanged<DiscoverySourceOrder> onOrderChanged;

  @override
  State<DiscoverySourcePicker> createState() => _DiscoverySourcePickerState();
}

class _DiscoverySourcePickerState extends State<DiscoverySourcePicker> {
  late var order = widget.initialOrder;
  String query = '';

  @override
  Widget build(BuildContext context) {
    final strings = context.l10n;
    final labels = {
      DiscoverySourceOrder.imported: strings.sourceOrderImported,
      DiscoverySourceOrder.name: strings.sourceOrderName,
      DiscoverySourceOrder.latency: strings.sourceOrderLatency,
    };
    final items =
        widget.sources
            .where(
              (item) => [
                item.name,
                item.sourceGroup,
                item.sourceUrl,
              ].any((s) => s.toLowerCase().contains(query)),
            )
            .toList()
          ..sort((a, b) {
            final comparison = switch (order) {
              DiscoverySourceOrder.imported => a.id.compareTo(b.id),
              DiscoverySourceOrder.name => a.name.toLowerCase().compareTo(
                b.name.toLowerCase(),
              ),
              DiscoverySourceOrder.latency =>
                (a.latency ?? 0x7fffffff).compareTo(b.latency ?? 0x7fffffff),
            };
            return comparison != 0 ? comparison : a.id.compareTo(b.id);
          });
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .52,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  strings.sourceSelect,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: strings.close,
                icon: const InkIconWidget(InkIcon.close),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  decoration: InputDecoration(
                    hintText: strings.sourcePickerHint,
                    prefixIcon: const Icon(Icons.search),
                  ),
                  onChanged: (value) =>
                      setState(() => query = value.trim().toLowerCase()),
                ),
              ),
              IconButton(
                tooltip: strings.sortBy,
                icon: const InkIconWidget(InkIcon.sort),
                onPressed: () async {
                  final value = await showInkOptionSheet<DiscoverySourceOrder>(
                    context: context,
                    title: strings.sortBy,
                    selectedValue: order,
                    options: [
                      for (final entry in labels.entries)
                        InkOptionItem(value: entry.key, label: entry.value),
                    ],
                  );
                  if (!mounted || value == null) return;
                  setState(() => order = value);
                  widget.onOrderChanged(value);
                },
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: items.isEmpty
                ? Center(child: Text(strings.onlineNoResults))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final info = [
                        if (item.sourceGroup.isNotEmpty) item.sourceGroup,
                        Uri.tryParse(item.sourceUrl)?.host ?? item.sourceUrl,
                        if (item.latency != null) '${item.latency} ms',
                      ].where((v) => v.isNotEmpty).join(' · ');
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                        ),
                        leading: SourceBadge(SourceEngineKind.of(item)),
                        title: Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          info,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: item.id == widget.selected,
                        trailing: item.id == widget.selected
                            ? const InkIconWidget(InkIcon.check)
                            : null,
                        onTap: () => Navigator.pop(context, item.id),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

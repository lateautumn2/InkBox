import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';

class MenuSegments extends StatelessWidget {
  const MenuSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 2, 14, 4),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: SegmentedButton<int>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            selectedBackgroundColor: tokens.inkPrimary,
            selectedForegroundColor: tokens.cardSurface,
            side: BorderSide(color: tokens.subtleBorder),
          ),
          segments: [
            for (var i = 0; i < labels.length; i++)
              ButtonSegment(value: i, label: Text(labels[i])),
          ],
          selected: {selected},
          onSelectionChanged: (values) => onSelected(values.single),
        ),
      ),
    );
  }
}

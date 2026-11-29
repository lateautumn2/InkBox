import 'package:material_ui/material_ui.dart';

import '../theme/inkbox_theme.dart';
import 'ink_wash.dart';

class MenuSegments extends StatelessWidget {
  const MenuSegments({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.underlined = false,
  });

  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;
  final bool underlined;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    if (tokens.inkMenu && underlined) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            for (var i = 0; i < labels.length; i++)
              Flexible(
                child: InkWashTab(
                  label: labels[i],
                  selected: i == selected,
                  onTap: () => onSelected(i),
                ),
              ),
          ],
        ),
      );
    }
    if (tokens.inkMenu) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: InkSegments(
          labels: labels,
          selected: selected,
          onSelected: onSelected,
        ),
      );
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(tokens.inkMenu ? 0 : 14, 2, 14, 4),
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

class InkSegments extends StatelessWidget {
  const InkSegments({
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
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return Material(
      color: tokens.cardSurface.withValues(alpha: .5),
      shape: StadiumBorder(side: BorderSide(color: tokens.subtleBorder)),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: IntrinsicWidth(
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedAlign(
                  duration: duration,
                  curve: const Cubic(.65, 0, .35, 1),
                  alignment: AlignmentDirectional(
                    labels.length == 1
                        ? 0
                        : -1 + 2 * selected / (labels.length - 1),
                    0,
                  ),
                  child: FractionallySizedBox(
                    widthFactor: 1 / labels.length,
                    heightFactor: 1,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.inkPrimary,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: .24),
                        ),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x40111111),
                            blurRadius: 4,
                            offset: Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var index = 0; index < labels.length; index++)
                    Expanded(
                      child: Semantics(
                        selected: selected == index,
                        child: TextButton(
                          onPressed: () => onSelected(index),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(28, 30),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 9,
                              vertical: 4,
                            ),
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            foregroundColor: selected == index
                                ? tokens.cardSurface
                                : tokens.inkPrimary,
                            textStyle: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          child: Text(
                            labels[index],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class InkWashTab extends StatelessWidget {
  const InkWashTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 4 : 8, 5, compact ? 4 : 8, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: inkTitleFont,
                  fontSize: compact ? 12 : 14,
                  letterSpacing: compact ? .45 : 1,
                  height: 1.15,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? tokens.inkPrimary : tokens.inkMuted,
                ),
              ),
              const SizedBox(height: 3),
              SizedBox(
                width: compact ? 21 : 28,
                height: 6,
                child: selected ? const InkBrushStroke() : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

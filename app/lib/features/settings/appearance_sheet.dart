import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/theme/theme_controller.dart';
import '../../core/widgets/md3_surface.dart';

/// Opens the Theme Presets bottom sheet on the root Navigator overlay.
Future<void> showAppearanceSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    builder: (ctx) => const _AppearanceSheet(),
  );
}

class _AppearanceSheet extends ConsumerWidget {
  const _AppearanceSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tokens = InkBoxTokens.of(context);
    final l10n = context.l10n;
    final appearance = ref.watch(appearanceProvider);
    final ctrl = ref.read(appearanceProvider.notifier);
    final wide = isWideLayout(context);

    return Center(
      heightFactor: 1.0,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: wide ? kMaxModalWidth : double.infinity,
        ),
        child: InkBottomSheetSurface(
          padding: const EdgeInsets.fromLTRB(18, 14, 18, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    InkIconWidget(
                      InkIcon.appearance,
                      size: 20,
                      color: tokens.accentPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      l10n.themePresets,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  l10n.colorThemeLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (preset, label) in [
                      (InkBoxThemePreference.xuanWhite, l10n.themeXuanWhite),
                      (InkBoxThemePreference.xuanInk, l10n.themeXuanInk),
                    ])
                      _ChoicePill(
                        label: label,
                        selected: appearance.themePreference == preset,
                        onTap: () => ctrl.setThemePreference(preset),
                      ),
                    _ChoicePill(
                      label: l10n.themeCrispLight,
                      selected:
                          appearance.themePreference ==
                          InkBoxThemePreference.crispLight,
                      onTap: () => ctrl.setThemePreference(
                        InkBoxThemePreference.crispLight,
                      ),
                    ),
                    _ChoicePill(
                      label: l10n.themeDarkTheater,
                      selected:
                          appearance.themePreference ==
                          InkBoxThemePreference.darkTheater,
                      onTap: () => ctrl.setThemePreference(
                        InkBoxThemePreference.darkTheater,
                      ),
                    ),
                    _ChoicePill(
                      label: l10n.themeOledBlack,
                      selected:
                          appearance.themePreference ==
                          InkBoxThemePreference.oledBlack,
                      onTap: () => ctrl.setThemePreference(
                        InkBoxThemePreference.oledBlack,
                      ),
                    ),
                    _ChoicePill(
                      label: l10n.themeInkWash,
                      selected:
                          appearance.themePreference ==
                          InkBoxThemePreference.inkWash,
                      onTap: () => ctrl.setThemePreference(
                        InkBoxThemePreference.inkWash,
                      ),
                    ),
                    _ChoicePill(
                      label: l10n.themeFollowSystem,
                      selected:
                          appearance.themePreference ==
                          InkBoxThemePreference.system,
                      onTap: () =>
                          ctrl.setThemePreference(InkBoxThemePreference.system),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoicePill extends StatelessWidget {
  const _ChoicePill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? tokens.accentPrimary : tokens.surfaceVariant,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: selected
                ? Theme.of(context).colorScheme.onPrimary
                : tokens.inkPrimary,
          ),
        ),
      ),
    );
  }
}

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/widgets/floating_surface.dart';
import '../../core/widgets/menu_segments.dart';
import '../importer/import_hub_page.dart';
import '../mine/mine_page.dart';
import '../online/source_settings.dart';
import 'appearance_sheet.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key, required this.tab});

  final String? tab;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final selected = switch (tab) {
      'import' => 1,
      'sources' => 2,
      _ => 0,
    };
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          ResponsiveConstrainedBody(
            child: Column(
              children: [
                FloatingHeaderBar(
                  compact: true,
                  title: l10n.mineTitle,
                  actions: [
                    if (selected == 0)
                      InkCircleButton(
                        icon: InkIconWidget(
                          Theme.of(context).brightness == Brightness.dark
                              ? InkIcon.moon
                              : InkIcon.sun,
                          size: 17,
                        ),
                        tooltip: l10n.themePresets,
                        onPressed: () => showAppearanceSheet(context),
                      ),
                  ],
                ),
                MenuSegments(
                  labels: [
                    l10n.settingsGeneral,
                    l10n.navImport,
                    l10n.settingsSources,
                  ],
                  selected: selected,
                  onSelected: (index) => context.go(
                    [
                      '/settings',
                      '/settings?tab=import',
                      '/settings?tab=sources',
                    ][index],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: IndexedStack(
              index: selected,
              sizing: StackFit.expand,
              children: [
                PrimaryScrollController.none(child: const MinePage()),
                PrimaryScrollController.none(
                  child: const ImportHubPage(embedded: true),
                ),
                PrimaryScrollController.none(child: const SourceSettings()),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

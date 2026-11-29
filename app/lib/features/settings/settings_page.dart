import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/layout/responsive_layout.dart';
import '../../core/widgets/floating_surface.dart';
import '../mine/mine_page.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          ResponsiveConstrainedBody(
            child: FloatingHeaderBar(
              compact: true,
              title: context.l10n.mineTitle,
            ),
          ),
          const Expanded(child: MinePage()),
        ],
      ),
    );
  }
}

class SettingsManagementPage extends StatelessWidget {
  const SettingsManagementPage({
    super.key,
    required this.title,
    required this.body,
  });

  final String title;
  final Widget body;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(top: false, child: body),
    );
  }
}

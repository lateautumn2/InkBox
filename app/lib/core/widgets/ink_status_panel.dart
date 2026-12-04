import 'package:material_ui/material_ui.dart';

import '../icons/ink_icons.dart';
import '../theme/inkbox_theme.dart';

/// A compact, theme-aware loading/empty/error state with one clear next action.
class InkStatusPanel extends StatelessWidget {
  const InkStatusPanel({
    super.key,
    required this.title,
    this.icon = InkIcon.info,
    this.actionLabel,
    this.onAction,
    this.loading = false,
    this.error = false,
  }) : assert((actionLabel == null) == (onAction == null));

  final String title;
  final InkIcon icon;
  final String? actionLabel;
  final VoidCallback? onAction;
  final bool loading, error;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final theme = Theme.of(context);
    final accent = error ? tokens.accentWarm : tokens.accentPrimary;
    return Center(
      child: SingleChildScrollView(
        primary: false,
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 340),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 46,
                child: loading
                    ? Padding(
                        padding: const EdgeInsets.all(10),
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          semanticsLabel: title,
                        ),
                      )
                    : DecoratedBox(
                        decoration: BoxDecoration(
                          color: tokens.accentSoft,
                          borderRadius: BorderRadius.circular(15),
                        ),
                        child: Center(
                          child: InkIconWidget(icon, size: 22, color: accent),
                        ),
                      ),
              ),
              const SizedBox(height: 12),
              ExcludeSemantics(
                excluding: loading,
                child: Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
              if (actionLabel case final label?) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: onAction,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(label, textAlign: TextAlign.center),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

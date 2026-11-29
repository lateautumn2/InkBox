import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../core/widgets/floating_surface.dart';
import '../../core/widgets/ink_wash.dart';

class LocalWorkCover extends StatelessWidget {
  const LocalWorkCover({super.key, required this.title, this.path});

  final String title;
  final String? path;

  @override
  Widget build(BuildContext context) {
    final fallback = InkThreadCover(title: title);
    final location = path;
    if (location == null || location.isEmpty) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: Image.file(
        File(location),
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      ),
    );
  }
}

class WorkIdentity extends StatelessWidget {
  const WorkIdentity({
    super.key,
    required this.cover,
    required this.title,
    required this.author,
    required this.metadata,
    this.compact = false,
  });

  final Widget cover;
  final String title;
  final String author;
  final List<String> metadata;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        SizedBox(
          width: compact ? 62 : 96,
          height: compact ? 86 : 134,
          child: cover,
        ),
        SizedBox(width: compact ? 14 : 20),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: compact ? 2 : null,
                overflow: compact ? TextOverflow.ellipsis : null,
                style: (compact ? text.titleLarge : text.headlineSmall)
                    ?.copyWith(
                      color: tokens.inkPrimary,
                      fontFamily: tokens.inkMenu ? inkTitleFont : null,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                    ),
              ),
              if (author.isNotEmpty) ...[
                const SizedBox(height: 6),
                Text(
                  author,
                  style: text.bodyMedium?.copyWith(color: tokens.inkMuted),
                ),
              ],
              if (metadata.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  metadata.join(compact ? '\n' : ' · '),
                  style: text.bodySmall?.copyWith(color: tokens.inkMuted),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class DetailReadingActions extends StatelessWidget {
  const DetailReadingActions({
    super.key,
    required this.identity,
    required this.actions,
    required this.readLabel,
    required this.catalogLabel,
    required this.onRead,
    required this.onCatalog,
  });

  final WorkIdentity identity;
  final List<Widget> actions;
  final String readLabel;
  final String catalogLabel;
  final VoidCallback? onRead;
  final VoidCallback? onCatalog;

  @override
  Widget build(BuildContext context) {
    return FloatingCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          identity,
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: onRead,
            icon: const InkIconWidget(InkIcon.play, size: 17),
            label: Text(readLabel, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 6),
          OutlinedButtonTheme(
            data: OutlinedButtonThemeData(
              style: OutlinedButton.styleFrom(
                foregroundColor: InkBoxTokens.of(context).inkPrimary,
                textStyle: Theme.of(context).textTheme.labelMedium,
                minimumSize: const Size(42, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                side: BorderSide(color: InkBoxTokens.of(context).subtleBorder),
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                ...actions,
                OutlinedButton.icon(
                  onPressed: onCatalog,
                  icon: const InkIconWidget(InkIcon.toc, size: 15),
                  label: Text(catalogLabel),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<T?> showWorkCatalog<T>(BuildContext context, WidgetBuilder panel) =>
    showModalBottomSheet<T>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 640),
      backgroundColor: Colors.transparent,
      builder: (sheet) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
        child: FractionallySizedBox(
          heightFactor: .86,
          child: FloatingCard(
            frosted: true,
            thickGlass: true,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
            child: SafeArea(top: false, child: panel(sheet)),
          ),
        ),
      ),
    );

class ShelfAction {
  const ShelfAction(this.label, this.icon, this.onSelected);
  final String label;
  final IconData icon;
  final VoidCallback onSelected;
}

Future<void> showWorkActions(
  BuildContext context, {
  required WorkIdentity identity,
  required List<ShelfAction> actions,
  required ShelfAction remove,
}) async {
  final action = await showModalBottomSheet<ShelfAction>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    backgroundColor: Colors.transparent,
    builder: (sheet) {
      final tokens = InkBoxTokens.of(sheet);
      return FloatingCard(
        frosted: true,
        thickGlass: true,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
        padding: EdgeInsets.zero,
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 34,
                    height: 4,
                    decoration: BoxDecoration(
                      color: tokens.subtleBorder,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                FloatingCard(
                  radius: 15,
                  padding: const EdgeInsets.all(16),
                  child: identity,
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (context, size) {
                    final columns = (size.maxWidth / 65).floor().clamp(2, 5);
                    return Wrap(
                      children: [
                        for (final item in actions)
                          SizedBox(
                            width: size.maxWidth / columns,
                            child: TextButton(
                              onPressed: () => Navigator.of(sheet).pop(item),
                              style: TextButton.styleFrom(
                                foregroundColor: tokens.inkPrimary,
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                  horizontal: 3,
                                ),
                              ),
                              child: Column(
                                children: [
                                  Container(
                                    width: 45,
                                    height: 45,
                                    decoration: BoxDecoration(
                                      color: tokens.cardSurface,
                                      border: Border.all(
                                        color: tokens.subtleBorder,
                                        width: .6,
                                      ),
                                      borderRadius: BorderRadius.circular(13),
                                      boxShadow: tokens.cardShadows,
                                    ),
                                    child: Icon(item.icon, size: 22),
                                  ),
                                  const SizedBox(height: 7),
                                  Text(item.label, textAlign: TextAlign.center),
                                ],
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 12),
                FloatingCard(
                  radius: 14,
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    textColor: tokens.accentWarm,
                    iconColor: tokens.accentWarm,
                    trailing: Icon(remove.icon, size: 20),
                    title: Text(remove.label),
                    onTap: () => Navigator.of(sheet).pop(remove),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
  if (context.mounted) action?.onSelected();
}

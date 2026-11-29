import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/ink_controls.dart';
import '../../data/providers/app_providers.dart';
import '../../l10n/app_localizations.dart';
import 'import_service.dart';

final autoClassifyImportProvider = StateProvider<bool>((_) => true);
final overwriteImportProvider = StateProvider<bool>((_) => false);
final shelfFilePickerProvider = Provider((_) => ShelfFilePicker());

String importSummary(AppLocalizations l10n, ImportBatchResult result) => [
  l10n.importResultSummary(result.booksImported, result.mangasImported),
  if (result.skippedDuplicates > 0)
    l10n.importResultSkipped(result.skippedDuplicates),
  if (result.errors.isNotEmpty) l10n.importResultFailed(result.errors.length),
].join();

class ShelfFilePicker {
  bool _picking = false;

  Future<void> pick(BuildContext context, WidgetRef ref) async {
    if (_picking) return;
    _picking = true;
    final storage = ref.read(libraryStorageProvider);
    final service = ref.read(importServiceProvider);
    final l10n = context.l10n;
    try {
      if (storage.requiresWorkingDirectory &&
          await storage.workingDirectory() == null) {
        if (!context.mounted) return;
        final choose = await showInkModal<bool>(
          context: context,
          title: l10n.workingDirectoryTitle,
          builder: (_) => Text(l10n.chooseDirectoryBeforeImport),
          actionsBuilder: (dialog) => [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: Text(l10n.chooseDirectoryAction),
            ),
          ],
        );
        if (choose != true || !context.mounted) return;
        final directory = await service.chooseWorkingDirectory();
        if (!context.mounted) return;
        ref.invalidate(workingDirectoryProvider);
        if (directory == null) return;
      }
      if (!context.mounted) return;
      final result = await service.pickAndImportDocuments(
        autoClassify: ref.read(autoClassifyImportProvider),
        overwriteExisting: ref.read(overwriteImportProvider),
        targetBookShelfId: ref.read(activeBookShelfIdProvider),
        targetMangaShelfId: ref.read(activeMangaShelfIdProvider),
      );
      // The settings page keeps staged duplicates for its overwrite action.
      // The shelf only reports them and can release their temporary copies.
      for (final item in result.duplicateItems) {
        await storage.releaseTemp(item.localPath);
      }
      if (!context.mounted || result.isEmpty) return;
      final summary = importSummary(l10n, result);
      final message = result.errors.isEmpty
          ? summary
          : '$summary\n${localizeError(l10n, result.errors.first)}';
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(message)));
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(localizeError(l10n, error))));
      }
    } finally {
      _picking = false;
    }
  }
}

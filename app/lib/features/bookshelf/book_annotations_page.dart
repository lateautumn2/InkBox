import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/icons/ink_icons.dart';
import '../../core/l10n/l10n_helpers.dart';
import '../../core/theme/inkbox_theme.dart';
import '../../data/providers/app_providers.dart';
import '../book_reader/reader_highlight_canvas.dart';

class BookAnnotationList extends ConsumerWidget {
  const BookAnnotationList({
    super.key,
    required this.contentHash,
    required this.highlights,
    required this.onSelected,
    this.onDeleted,
  });

  final String contentHash;
  final bool highlights;
  final ValueChanged<({int chapterIndex, int charOffset})> onSelected;
  final Future<void> Function()? onDeleted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = InkBoxTokens.of(context);
    final marks = ref.watch(annotationsStreamProvider(contentHash));
    return marks.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(child: Text(localizeError(l10n, error))),
      data: (all) {
        final rows = all
            .where(
              (mark) => highlights
                  ? mark.kind == 'highlight' || mark.kind == 'note'
                  : mark.kind == 'bookmark',
            )
            .toList();
        if (rows.isEmpty) {
          return Center(
            child: Text(
              highlights ? l10n.noSavedHighlights : l10n.noSavedBookmarks,
            ),
          );
        }
        return ListView.separated(
          key: PageStorageKey((contentHash, highlights)),
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 20),
          itemCount: rows.length,
          separatorBuilder: (_, _) =>
              Divider(height: 1, color: tokens.subtleBorder),
          itemBuilder: (context, index) {
            final mark = rows[index];
            final chapter = l10n.chapterLabelShort(mark.chapterIndex + 1);
            final detail = [
              if (mark.excerpt.isNotEmpty) chapter,
              if (mark.noteText.isNotEmpty) mark.noteText,
            ].join(' · ');
            return ListTile(
              key: ValueKey(mark.uuid),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 4,
                vertical: 3,
              ),
              leading: highlights
                  ? Container(
                      width: 28,
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: parseHexColor(mark.colorHex)
                            .withValues(alpha: .26),
                        border: BorderDirectional(
                          start: BorderSide(
                            color: parseHexColor(mark.colorHex),
                            width: 3,
                          ),
                        ),
                      ),
                      child: InkIconWidget(
                        mark.noteText.trim().isEmpty
                            ? InkIcon.highlight
                            : InkIcon.note,
                        size: 15,
                        color: tokens.inkPrimary,
                      ),
                    )
                  : InkIconWidget(
                      InkIcon.bookmarkFilled,
                      size: 18,
                      color: tokens.inkPrimary,
                    ),
              title: Text(
                mark.excerpt.isEmpty ? chapter : mark.excerpt,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: detail.isEmpty
                  ? null
                  : Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis),
              trailing: IconButton(
                tooltip: l10n.delete,
                icon: const InkIconWidget(InkIcon.trash, size: 18),
                onPressed: () async {
                  try {
                    await ref
                        .read(appDatabaseProvider)
                        .softDeleteAnnotation(mark.uuid);
                    await onDeleted?.call();
                  } catch (error) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(localizeError(l10n, error))),
                      );
                    }
                  }
                },
              ),
              onTap: () => onSelected((
                chapterIndex: mark.chapterIndex,
                charOffset: ParsedAnnotationLocator.parse(mark.locator)
                    .startOffset,
              )),
            );
          },
        );
      },
    );
  }
}

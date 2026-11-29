import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import 'source_engine.dart';

class OnlineChapterStatus extends StatelessWidget {
  const OnlineChapterStatus({
    super.key,
    required this.chapter,
    required this.cached,
  });

  final SourceChapter chapter;
  final bool cached;

  @override
  Widget build(BuildContext context) {
    if (chapter.volume) return const Icon(Icons.book_outlined, size: 16);
    final l10n = context.l10n;
    final (label, icon) = chapter.locked
        ? (l10n.onlineLocked, Icons.lock_outline)
        : cached
        ? (l10n.onlineCached, Icons.offline_pin_outlined)
        : (l10n.onlineUncached, Icons.cloud_outlined);
    return Tooltip(message: label, child: Icon(icon, size: 16));
  }
}

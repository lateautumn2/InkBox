import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../core/widgets/menu_segments.dart';
import '../mangashelf/manga_shelf_page.dart';
import 'bookshelf_page.dart';

class LibraryShelfPage extends StatelessWidget {
  const LibraryShelfPage({super.key, required this.manga});

  final bool manga;

  @override
  Widget build(BuildContext context) {
    final segments = MenuSegments(
      labels: [context.l10n.shelfBooksSegment, context.l10n.navManga],
      selected: manga ? 1 : 0,
      onSelected: (index) {
        FocusManager.instance.primaryFocus?.unfocus();
        context.go(index == 1 ? '/bookshelf?kind=manga' : '/bookshelf');
      },
    );
    return SafeArea(
      bottom: false,
      child: IndexedStack(
        index: manga ? 1 : 0,
        sizing: StackFit.expand,
        children: [
          PrimaryScrollController.none(
            child: BookshelfPage(segments: segments),
          ),
          PrimaryScrollController.none(
            child: MangaShelfPage(segments: segments),
          ),
        ],
      ),
    );
  }
}

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/book_reader/book_reader_page.dart';
import '../../features/bookshelf/book_detail_page.dart';
import '../../features/bookshelf/library_shelf_page.dart';
import '../../features/importer/import_hub_page.dart';
import '../../features/manga_reader/manga_reader_page.dart';
import '../../features/mangashelf/manga_detail_page.dart';
import '../../features/online/online_pages.dart';
import '../../features/online/online_detail.dart';
import '../../features/online/online_cache_page.dart';
import '../../features/online/online_reader.dart';
import '../../features/online/source_settings.dart';
import '../../features/settings/local_backup_page.dart';
import '../../features/settings/settings_page.dart';
import '../../features/settings/tts_settings_page.dart';
import '../../features/toc_rules/toc_rules_page.dart';
import '../../features/webdav_sync/webdav_sync_page.dart';
import '../icons/ink_icons.dart';
import '../l10n/l10n_helpers.dart';
import '../layout/responsive_layout.dart';
import '../theme/inkbox_theme.dart';
import '../widgets/floating_surface.dart';
import 'book_opening_page.dart';

final GlobalKey<NavigatorState> rootNavigatorKey = GlobalKey<NavigatorState>();

final GoRouter appRouter = GoRouter(
  navigatorKey: rootNavigatorKey,
  initialLocation: '/bookshelf',
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (context, state, navigationShell) {
        return AppShellScaffold(navigationShell: navigationShell);
      },
      branches: [
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/bookshelf',
              builder: (context, state) => LibraryShelfPage(
                manga: state.uri.queryParameters['kind'] == 'manga',
              ),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/online',
              builder: (context, state) => const OnlineShelfPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/discover',
              builder: (context, state) => const DiscoverPage(),
            ),
          ],
        ),
        StatefulShellBranch(
          routes: [
            GoRoute(
              path: '/settings',
              redirect: (_, state) =>
                  switch (state.uri.queryParameters['tab']) {
                    'import' => '/settings/import',
                    'sources' => '/settings/sources',
                    'general' => '/settings',
                    _ => null,
                  },
              builder: (_, _) => const SettingsPage(),
              routes: [
                GoRoute(
                  path: 'import',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (context, _) => SettingsManagementPage(
                    title: context.l10n.settingsImportManagement,
                    body: const ImportHubPage(embedded: true),
                  ),
                ),
                GoRoute(
                  path: 'sources',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (context, _) => SettingsManagementPage(
                    title: context.l10n.settingsSourceManagement,
                    body: const SourceSettings(),
                  ),
                ),
                GoRoute(
                  path: 'source-preferences',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (_, _) => const OnlineSourcePreferencesPage(),
                ),
                GoRoute(
                  path: 'cache',
                  parentNavigatorKey: rootNavigatorKey,
                  builder: (_, _) => const OnlineCachePage(),
                ),
              ],
            ),
          ],
        ),
      ],
    ),
    GoRoute(path: '/manga', redirect: (_, _) => '/bookshelf?kind=manga'),
    GoRoute(path: '/import', redirect: (_, _) => '/settings/import'),
    GoRoute(path: '/mine', redirect: (_, _) => '/settings'),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/online/search',
      builder: (_, _) => const OnlineSearchPage(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/online/book/:id',
      builder: (_, state) => OnlineDetailPage(
        workId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
        openSourcePicker: state.uri.queryParameters['switch'] == '1',
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/reader/online/:id',
      pageBuilder: (_, state) => bookOpeningPage(
        state.pageKey,
        OnlineReaderPage(
          workId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
          chapter: int.tryParse(state.uri.queryParameters['chapter'] ?? ''),
          charOffset: int.tryParse(state.uri.queryParameters['offset'] ?? ''),
        ),
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/mine/local-backup',
      builder: (context, state) => const LocalBackupPage(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/mine/sync',
      builder: (context, state) => const WebDavSyncPage(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/mine/toc-rules',
      builder: (context, state) => const TocRulesPage(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/mine/tts-settings',
      builder: (context, state) => const TtsSettingsPage(),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/book/:id',
      builder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
        final fromReader = state.uri.queryParameters['fromReader'] == '1';
        return BookDetailPage(bookId: id, fromReader: fromReader);
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/manga/:id',
      builder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
        return MangaDetailPage(mangaId: id);
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/reader/book/:id',
      pageBuilder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
        final chapter = int.tryParse(
          state.uri.queryParameters['chapter'] ?? '',
        );
        final offset = int.tryParse(state.uri.queryParameters['offset'] ?? '');
        return bookOpeningPage(
          state.pageKey,
          BookReaderPage(
            bookId: id,
            initialChapterIndex: chapter,
            initialCharOffset: offset,
          ),
        );
      },
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/reader/manga/:id',
      builder: (context, state) {
        final id = int.tryParse(state.pathParameters['id'] ?? '') ?? 0;
        final chId = int.tryParse(state.uri.queryParameters['chapterId'] ?? '');
        return MangaReaderPage(mangaId: id, initialChapterId: chId);
      },
    ),
  ],
);

class _NavItemSpec {
  const _NavItemSpec(this.label, this.icon);
  final String label;
  final InkIcon icon;
}

/// Root 4-tab scaffold that adapts between a bottom navigation dock on phones
/// (`width < 600dp`) and a left NavigationRail on tablets/landscape.
class AppShellScaffold extends StatelessWidget {
  const AppShellScaffold({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  Widget _branchContent(BuildContext context) {
    final ink = InkBoxTokens.of(context).inkMenu;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Stack(
      fit: StackFit.expand,
      children: [
        if (ink)
          PositionedDirectional(
            top: 0,
            end: 0,
            width: 350,
            height: 160,
            child: IgnorePointer(
              child: Opacity(
                opacity: dark ? .17 : .20,
                child: ShaderMask(
                  blendMode: BlendMode.dstIn,
                  shaderCallback: (rect) => const LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.white, Colors.white, Colors.transparent],
                    stops: [0, .36, 1],
                  ).createShader(rect),
                  child: Image.asset(
                    'assets/ink_menu_mountains.png',
                    fit: BoxFit.cover,
                    alignment: Alignment.topRight,
                    color: dark ? Colors.white : null,
                    colorBlendMode: dark ? BlendMode.difference : null,
                  ),
                ),
              ),
            ),
          ),
        navigationShell,
      ],
    );
  }

  void _onSelectTab(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    navigationShell.goBranch(index);
  }

  List<_NavItemSpec> _buildNavItems(BuildContext context) {
    final l10n = context.l10n;
    return [
      _NavItemSpec(l10n.navBooks, InkIcon.bookshelf),
      _NavItemSpec(l10n.navOnline, InkIcon.online),
      _NavItemSpec(l10n.navDiscover, InkIcon.discover),
      _NavItemSpec(l10n.navMe, InkIcon.gear),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final items = _buildNavItems(context);

    if (isWideLayout(context)) {
      return Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: tokens.canvasBg,
        body: Row(
          children: [
            _AdaptiveSideRail(
              items: items,
              currentIndex: navigationShell.currentIndex,
              onSelect: _onSelectTab,
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: true,
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  child: _branchContent(context),
                ),
              ),
            ),
          ],
        ),
      );
    }

    if (tokens.isFloatingCard) {
      return Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: tokens.canvasBg,
        extendBody: true,
        body: _branchContent(context),
        bottomNavigationBar: SafeArea(
          maintainBottomViewPadding: true,
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _FloatingBottomPillDock(
              items: items,
              currentIndex: navigationShell.currentIndex,
              onSelect: _onSelectTab,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: tokens.canvasBg,
      body: _branchContent(context),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: tokens.cardSurface,
          border: Border(top: BorderSide(color: tokens.subtleBorder)),
        ),
        child: SafeArea(
          maintainBottomViewPadding: true,
          top: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 60),
            child: Row(
              children: List.generate(items.length, (i) {
                final item = items[i];
                final active = navigationShell.currentIndex == i;
                return Expanded(
                  child: InkWell(
                    onTap: () => _onSelectTab(i),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: active
                                ? tokens.accentSoft
                                : Colors.transparent,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: InkIconWidget(
                            item.icon,
                            size: 19,
                            color: active
                                ? tokens.accentPrimary
                                : tokens.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: active
                                ? tokens.accentPrimary
                                : tokens.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ),
          ),
        ),
      ),
    );
  }
}

class _AdaptiveSideRail extends StatelessWidget {
  const _AdaptiveSideRail({
    required this.items,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<_NavItemSpec> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    if (tokens.inkMenu && tokens.isFloatingCard) {
      final textSize = MediaQuery.textScalerOf(context).scale(10.5);
      return SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Center(
            child: SizedBox(
              width: (74 * textSize / 10.5).clamp(74, 110).toDouble(),
              child: FloatingCard(
                radius: 19,
                frosted: true,
                inkGlass: true,
                padding: const EdgeInsets.all(5),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < items.length; i++)
                        _DockDestination(
                          item: items[i],
                          active: currentIndex == i,
                          onTap: () => onSelect(i),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }
    final railItems = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(items.length, (i) {
        final item = items[i];
        final active = i == currentIndex;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onSelect(i),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 58,
              padding: const EdgeInsets.symmetric(vertical: 9),
              decoration: BoxDecoration(
                color: active ? tokens.accentSoft : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  InkIconWidget(
                    item.icon,
                    size: 20,
                    color: active ? tokens.accentPrimary : tokens.inkMuted,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                      color: active ? tokens.accentPrimary : tokens.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
    final railContent = LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: railItems,
        ),
      ),
    );

    if (tokens.isFloatingCard) {
      return SafeArea(
        right: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
          child: Container(
            width: 72,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(tokens.dockRadius),
              boxShadow: tokens.dockShadows,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(tokens.dockRadius),
              child: Container(
                decoration: BoxDecoration(
                  color: tokens.cardSurface,
                  borderRadius: BorderRadius.circular(tokens.dockRadius),
                  border: Border.all(color: tokens.subtleBorder, width: 1),
                ),
                child: railContent,
              ),
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        border: Border(right: BorderSide(color: tokens.subtleBorder)),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(width: 76, child: railContent),
      ),
    );
  }
}

class _FloatingBottomPillDock extends StatelessWidget {
  const _FloatingBottomPillDock({
    required this.items,
    required this.currentIndex,
    required this.onSelect,
  });

  final List<_NavItemSpec> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final ink = tokens.inkMenu;
    return FloatingCard(
      radius: ink ? 19 : 24,
      frosted: true,
      inkGlass: ink,
      padding: EdgeInsets.zero,
      child: Container(
        constraints: const BoxConstraints(minHeight: 60),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
        child: Row(
          children: [
            for (var i = 0; i < items.length; i++)
              Expanded(
                child: _DockDestination(
                  item: items[i],
                  active: currentIndex == i,
                  onTap: () => onSelect(i),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _DockDestination extends StatelessWidget {
  const _DockDestination({
    required this.item,
    required this.active,
    required this.onTap,
  });

  final _NavItemSpec item;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final ink = tokens.inkMenu;
    final highContrast = MediaQuery.highContrastOf(context);
    final foreground = ink
        ? tokens.cardSurface.withValues(alpha: active || highContrast ? 1 : .82)
        : active
        ? tokens.accentPrimary
        : tokens.inkMuted;
    final corners = BorderRadius.circular(ink ? 15 : 24);
    return Semantics(
      label: item.label,
      selected: active,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: corners,
        focusColor: foreground.withValues(alpha: .18),
        hoverColor: foreground.withValues(alpha: .08),
        child: ExcludeSemantics(
          child: AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
            decoration: BoxDecoration(
              color: active
                  ? ink
                        ? foreground.withValues(alpha: .14)
                        : tokens.accentSoft
                  : Colors.transparent,
              borderRadius: corners,
              border: Border.all(
                color: ink && active
                    ? foreground.withValues(alpha: highContrast ? .6 : .23)
                    : Colors.transparent,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (ink) ...[
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(1.5),
                      color: active ? tokens.accentWarm : Colors.transparent,
                    ),
                    child: const SizedBox.square(dimension: 5),
                  ),
                  const SizedBox(height: 2),
                ],
                InkIconWidget(item.icon, size: 19, color: foreground),
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: foreground,
                    fontSize: 10.5,
                    height: 1.15,
                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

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
import '../../features/online/online_comic_reader.dart';
import '../../features/online/online_playback_reader.dart';
import '../../features/online/online_reader.dart';
import '../../features/online/source_settings.dart';
import '../../features/settings/settings_page.dart';
import '../../features/settings/tts_settings_page.dart';
import '../../features/toc_rules/toc_rules_page.dart';
import '../../features/webdav_sync/webdav_sync_page.dart';
import '../icons/ink_icons.dart';
import '../l10n/l10n_helpers.dart';
import '../layout/responsive_layout.dart';
import '../theme/inkbox_theme.dart';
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
      path: '/reader/media/:id',
      builder: (_, state) => OnlinePlaybackReaderPage(
        workId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
      ),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/reader/comic/:id',
      builder: (_, state) => OnlineComicReaderPage(
        workId: int.tryParse(state.pathParameters['id'] ?? '') ?? 0,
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
      builder: (context, state) => const WebDavSyncPage(initialTabIndex: 1),
    ),
    GoRoute(
      parentNavigatorKey: rootNavigatorKey,
      path: '/mine/sync',
      builder: (context, state) => WebDavSyncPage(
        initialTabIndex: state.uri.queryParameters['tab'] == 'backup' ? 1 : 0,
      ),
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

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: tokens.canvasBg,
      body: _branchContent(context),
      bottomNavigationBar: _Md3BottomNavBar(
        items: items,
        currentIndex: navigationShell.currentIndex,
        onSelect: _onSelectTab,
      ),
    );
  }
}

class _Md3BottomNavBar extends StatelessWidget {
  const _Md3BottomNavBar({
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
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        border: Border(top: BorderSide(color: tokens.subtleBorder)),
      ),
      child: SafeArea(
        maintainBottomViewPadding: true,
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Row(
            children: List.generate(items.length, (i) {
              final item = items[i];
              final active = currentIndex == i;
              final fg = active ? tokens.accentPrimary : tokens.inkMuted;
              return Expanded(
                child: Semantics(
                  label: item.label,
                  selected: active,
                  button: true,
                  child: InkWell(
                    onTap: () => onSelect(i),
                    child: ExcludeSemantics(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            AnimatedContainer(
                              duration: duration,
                              width: 64,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: active
                                    ? tokens.accentSoft
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: InkIconWidget(
                                item.icon,
                                size: 20,
                                color: fg,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              item.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: active
                                    ? FontWeight.w600
                                    : FontWeight.w500,
                                color: fg,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }),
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
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    if (isExpandedLayout(context) && MediaQuery.sizeOf(context).height >= 380) {
      return _ExpandedSideRail(
        items: items,
        currentIndex: currentIndex,
        onSelect: onSelect,
        duration: duration,
      );
    }
    final railItems = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: List.generate(items.length, (i) {
        final item = items[i];
        final active = i == currentIndex;
        final fg = active ? tokens.accentPrimary : tokens.inkMuted;
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Semantics(
            label: item.label,
            selected: active,
            button: true,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => onSelect(i),
              child: ExcludeSemantics(
                child: SizedBox(
                  width: 68,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: duration,
                        width: 56,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: active
                              ? tokens.accentSoft
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: InkIconWidget(
                          item.icon,
                          size: 20,
                          color: fg,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight:
                              active ? FontWeight.w600 : FontWeight.w500,
                          color: fg,
                        ),
                      ),
                    ],
                  ),
                ),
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

    return DecoratedBox(
      decoration: BoxDecoration(
        color: tokens.cardSurface,
        border: Border(right: BorderSide(color: tokens.subtleBorder)),
      ),
      child: SafeArea(
        right: false,
        child: SizedBox(width: 80, child: railContent),
      ),
    );
  }
}

class _ExpandedSideRail extends StatelessWidget {
  const _ExpandedSideRail({
    required this.items,
    required this.currentIndex,
    required this.onSelect,
    required this.duration,
  });

  final List<_NavItemSpec> items;
  final int currentIndex;
  final ValueChanged<int> onSelect;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final tokens = InkBoxTokens.of(context);
    final theme = Theme.of(context);
    return Material(
      color: tokens.cardSurface,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(end: BorderSide(color: tokens.subtleBorder)),
        ),
        child: SafeArea(
          right: false,
          child: SizedBox(
            key: const ValueKey('expanded-app-navigation'),
            width: 190,
            child: ListView(
              padding: const EdgeInsetsDirectional.fromSTEB(14, 22, 14, 16),
              children: [
                Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: tokens.accentSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      alignment: Alignment.center,
                      child: InkIconWidget(
                        InkIcon.bookshelf,
                        size: 18,
                        color: tokens.accentPrimary,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        context.l10n.appName,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 26),
                for (final (index, item) in items.indexed) ...[
                  _destination(context, index, item),
                  const SizedBox(height: 6),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _destination(BuildContext context, int index, _NavItemSpec item) {
    final tokens = InkBoxTokens.of(context);
    final active = index == currentIndex;
    final color = active ? tokens.accentPrimary : tokens.inkMuted;
    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(14)),
    );
    return Semantics(
      label: item.label,
      button: true,
      selected: active,
      child: Material(
        color: active ? tokens.accentSoft : Colors.transparent,
        shape: shape,
        animationDuration: duration,
        child: InkWell(
          customBorder: shape,
          onTap: () => onSelect(index),
          child: ExcludeSemantics(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 50),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                child: Row(
                  children: [
                    InkIconWidget(item.icon, size: 21, color: color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Tooltip(
                        message: item.label,
                        excludeFromSemantics: true,
                        child: Text(
                          item.label,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                            color: color,
                            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ),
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
}

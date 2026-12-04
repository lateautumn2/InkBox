import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/core/widgets/ink_controls.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/discovery_source_picker.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_pages.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_site_session.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/online_sources.dart';

class _DiscoveryRuntime implements SourceScriptRuntime {
  final calls = <String>[];
  @override
  bool get available => true;

  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) async {
    cancel.check();
    calls.add(expression);
    if (expression.contains('typeof getfinds')) {
      if (body.contains('flat-source')) {
        return jsonEncode([
          {'title': '书目', 'url': '/sort/{{page}}.html', 'type': 0},
          {
            'title': '年代',
            'type': 2,
            'chars': ['古代', '近代'],
            'default': '古代',
          },
          {'title': '关键词', 'type': 3},
          {'title': '筛选书目', 'type': 4},
        ]);
      }
      // Section header and paginated URL as returned by 无错书吧.
      return jsonEncode([
        {'title': '书库', 'url': '', 'type': 1},
        {'title': '操作', 'js': 'void 0', 'type': 0},
        {'title': '全部', 'url': '/sort/{{page}}.html', 'type': 0},
        {'title': '排行', 'url': '', 'type': 1},
        for (var i = 0; i < 12; i++)
          {'title': '榜单$i', 'url': '/rank/$i', 'type': 0},
        {'title': '筛选', 'url': '', 'type': 1},
        {'title': '关键词', 'type': 3, 'default': ''},
        {'title': '确认', 'type': 4},
      ]);
    }
    if (expression.contains('typeof find') &&
        expression.contains('/sort/{{page}}.html')) {
      return jsonEncode([
        {'name': '轻悦书目', 'bookUrl': '/novel/1'},
      ]);
    }
    if (expression.contains('typeof find') && expression.contains('/rank/')) {
      return jsonEncode([
        {'name': '排行书目', 'bookUrl': '/ranked/1'},
      ]);
    }
    throw StateError('Unexpected discovery script: $expression');
  }
}

void main() {
  testWidgets('选源弹窗按导入、名称和响应时间排序，搜索分组、名称及网址并返回选中书源', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final oldHitTestSetting = WidgetController.hitTestWarningShouldBeFatal;
    WidgetController.hitTestWarningShouldBeFatal = true;
    addTearDown(
      () => WidgetController.hitTestWarningShouldBeFatal = oldHitTestSetting,
    );
    OnlineSource source(
      int id,
      String name,
      String group,
      String host,
      int? latency,
    ) => OnlineSource(
      id: id,
      engine: 'legado',
      identity: host,
      name: name,
      sourceUrl: 'https://$host/books',
      sourceGroup: group,
      original: '{}',
      revision: 1,
      enabled: true,
      discoverEnabled: true,
      searchable: true,
      discoverable: true,
      latency: latency,
    );
    final sources = [
      source(3, 'cedar', 'World', 'catalog.example', 10),
      source(1, 'Zulu', 'SciFi', 's1.example', 42),
      source(4, 'Bravo', 'World', 's4.example', 10),
      source(2, 'alpha', 'SciFi', 's2.example', null),
    ];
    var selected = 2;
    var order = DiscoverySourceOrder.imported;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: kInkBoxLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: InkBoxTheme.light(
          inkWash: true,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                final result = await showInkBottomSheet<int>(
                  context: context,
                  builder: (_) => DiscoverySourcePicker(
                    sources: sources,
                    selected: selected,
                    initialOrder: order,
                    onOrderChanged: (value) => order = value,
                  ),
                );
                if (result != null) selected = result;
              },
              child: const Text('挑选'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('挑选'));
    await tester.pumpAndSettle();
    final dialog = find.byType(DiscoverySourcePicker);
    final rows = find.descendant(of: dialog, matching: find.byType(ListTile));
    List<String> names() => tester
        .widgetList<ListTile>(rows)
        .map((tile) => (tile.title! as Text).data!)
        .toList();
    Iterable<String> marked() => tester
        .widgetList<ListTile>(rows)
        .where((row) => row.selected)
        .map((tile) => (tile.title! as Text).data!);
    Future<void> sort(DiscoverySourceOrder next) async {
      await tester.tap(find.byTooltip('排序方式'));
      await tester.pumpAndSettle();
      final item = find.text(switch (next) {
        DiscoverySourceOrder.imported => '导入顺序',
        DiscoverySourceOrder.name => '书源名称',
        DiscoverySourceOrder.latency => '响应最快',
      });
      await tester.tap(item);
      await tester.pumpAndSettle();
      expect(order, next);
    }

    Future<void> search(String text) async {
      await tester.enterText(
        find.descendant(of: dialog, matching: find.byType(TextField)),
        text,
      );
      await tester.pumpAndSettle();
    }

    expect(names(), ['Zulu', 'alpha', 'cedar', 'Bravo']);
    expect(marked(), ['alpha']);
    await sort(DiscoverySourceOrder.name);
    expect(names(), ['alpha', 'Bravo', 'cedar', 'Zulu']);
    await sort(DiscoverySourceOrder.latency);
    expect(names(), ['cedar', 'Bravo', 'Zulu', 'alpha']);
    await search('  scifi ');
    expect(names(), ['Zulu', 'alpha']);
    expect(marked(), ['alpha']);
    await search('CATALOG.EXAMPLE');
    expect(names(), ['cedar']);
    await search('BRAV');
    expect(names(), ['Bravo']);
    await search('nothing-matches');
    expect(rows, findsNothing);
    await search('');
    await sort(DiscoverySourceOrder.imported);
    expect(names(), ['Zulu', 'alpha', 'cedar', 'Bravo']);
    await tester.tap(find.widgetWithText(ListTile, 'cedar'));
    await tester.pumpAndSettle();
    expect(selected, 3);
    await tester.tap(find.text('挑选'));
    await tester.pumpAndSettle();
    expect(marked(), ['cedar']);
    expect(tester.takeException(), isNull);
  });

  test('晋江分类允许尾逗号，发现列表规则缺失时沿用整套搜索规则', () async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final transport = OnlineFixtureTransport();
    final engine = LegadoEngine(transport, AndroidSourceScriptRuntime());
    final library = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: engine,
    });
    final uri = Uri.parse('https://m.jjwxc.net/channel/channel/gywx');
    // Minimal excerpt of the discovery and search rules from Yckceo #4279.
    final definition = jsonEncode({
      'bookSourceUrl': 'https://m.jjwxc.net',
      'bookSourceName': '晋江web',
      'enabledExplore': true,
      'exploreUrl':
          '[{"title":"🌀古代言情🌀","url":"$uri","style":{"layout_flexBasisPercent":1}},\n]',
      'ruleExplore': {'bookList': '', 'bookUrl': 'a@href'},
      'ruleSearch': {
        'bookList': '.module ul li||.col1',
        'bookUrl': 'a.0@href',
        'name': 'a.0@text##《|》',
        'author': 'a.1@text',
      },
    });
    final cancel = SearchCancellation();
    final preview = await library.importer.preview(definition, cancel);
    await library.importSources(preview.sources);
    final source = (await library.sources()).single;
    final entry = (await library.discoverEntries(source, cancel)).single;
    expect(entry.url, uri.toString());
    transport.overrides[entry.url] = SourceResponse(
      uri,
      '<div class="module"><ul><li><a href="/book2/1">《新书》</a>'
      '<a href="/author/reader">读者</a></li></ul></div>',
    );
    final book = (await library.discoverBooks(source, entry, 1, cancel)).single;
    expect(book.title, '新书');
    expect(book.author, '读者');
    expect(book.nativeId, 'https://m.jjwxc.net/book2/1');
  });

  test('v5 既有书源恢复搜索规则发现能力，保留原来的启用设置', () async {
    final dir = await Directory.systemTemp.createTemp('inkbox_discover_v5_');
    final file = File('${dir.path}/v5.sqlite');
    var db = AppDatabase(NativeDatabase(file));
    try {
      final definition = {
        'bookSourceUrl': 'https://books.example',
        'bookSourceName': '旧书源',
        'exploreUrl': '书库::/books',
        'ruleSearch': {'bookList': 'article'},
      };
      final records = {
        'text': definition,
        'comic': {...definition, 'bookSourceType': 2},
        'noList': {...definition, 'ruleSearch': {}},
        'blankList': {
          ...definition,
          'ruleSearch': {'bookList': '\n\t '},
        },
        'noCategories': {...definition, 'exploreUrl': ''},
        'qingyue': definition,
      };
      for (final record in records.entries) {
        await db
            .into(db.onlineSources)
            .insert(
              OnlineSourcesCompanion.insert(
                engine: record.key == 'qingyue' ? 'qingyue' : 'legado',
                identity: record.key,
                name: record.key,
                sourceUrl: 'https://books.example',
                sourceGroup: '',
                original: jsonEncode(record.value),
                enabled: false,
                discoverEnabled: false,
                searchable: true,
                discoverable: false,
              ),
            );
      }
      await db.customStatement('PRAGMA user_version = 5');
      await db.close();
      db = AppDatabase(NativeDatabase(file));
      final upgraded = await db.select(db.onlineSources).get();
      expect(upgraded.where((s) => s.discoverable).map((s) => s.identity), [
        'text',
      ]);
      expect(
        upgraded.every(
          (s) => !s.enabled && !s.discoverEnabled && s.revision == 1,
        ),
        isTrue,
      );
      final fresh = await SourceImporter(OnlineFixtureTransport())
          .preview(jsonEncode(definition), SearchCancellation());
      expect(fresh.sources.single.discoverable, isTrue);
    } finally {
      await db.close();
      await dir.delete(recursive: true);
    }
  });

  testWidgets('搜索页区分书源停用和实际搜索结果', (tester) async {
    final db = AppDatabase.inMemory();
    addTearDown(db.close);
    final transport = OnlineFixtureTransport();
    final library = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: LegadoEngine(
        transport,
        AndroidSourceScriptRuntime(),
      ),
    });
    addTearDown(library.dispose);
    final sourceId = await tester.runAsync(() async {
      final preview = await library.importer.preview(
        legadoFixture,
        SearchCancellation(),
      );
      await library.importSources(preview.sources);
      final source = (await library.sources()).single;
      await library.setEnabled(source.id, false);
      return source.id;
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineLibraryProvider.overrideWithValue(library)],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(),
          home: const OnlineSearchPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '三国');
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.text('没有已启用且支持搜索的书源'), findsOneWidget);
    expect(find.text('尚未导入书源'), findsNothing);
    expect(find.text('书源'), findsOneWidget);
    await tester.runAsync(() => library.setEnabled(sourceId!, true));
    await tester.tap(find.text('搜索'));
    await tester.pumpAndSettle();
    expect(find.byType(OnlineResultTile), findsOneWidget);
    expect(transport.requests.last.queryParameters['q'], '三国');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(Duration.zero);
  });

  testWidgets('发现加载原生 JSON 分类、重试当前页并切换轻悦分组', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 780);
    addTearDown(tester.view.reset);
    final db = AppDatabase.inMemory();
    final transport = OnlineFixtureTransport();
    final runtime = _DiscoveryRuntime();
    final library = OnlineLibrary(db, SourceImporter(transport), {
      SourceEngineKind.legado: LegadoEngine(
        SourceSiteTransport(transport),
        AndroidSourceScriptRuntime(),
      ),
      SourceEngineKind.qingyue: QingyueEngine(
        runtime,
        QingyueBridge(transport),
      ),
    });
    // Category and row rules from Yckceo's public Legado example 8173.
    final definition = jsonEncode({
      'bookSourceUrl': 'https://legado.example',
      'bookSourceName': '分类示例',
      'loginUrl': '/login',
      'enabledExplore': true,
      'exploreUrl': jsonEncode([
        {
          'title': '分类',
          'url': '',
          'style': {'layout_flexBasisPercent': 1},
        },
        {
          'title': '玄幻奇幻',
          'url': '/list/1_{{page}}.html',
          'style': {'layout_flexBasisPercent': .25},
        },
        {
          'title': '武侠仙侠',
          'url': '/list/2_{{page}}.html',
          'style': {'layout_flexBasisPercent': .25},
        },
        {
          'title': '排行分类',
          'url': '/rank_{{page}}.html',
          'style': {'layout_flexBasisPercent': 1},
        },
        {'title': '月榜', 'url': '/month_{{page}}.html'},
      ]),
      'ruleExplore': {
        'bookList': '.txt-list-row5 li',
        'bookUrl': '.s2 a@href##https?##https',
        'name': '.s2 a@text',
      },
    });
    void addPage(String path, String title) {
      final uri = Uri.https('legado.example', path);
      transport.overrides[uri.toString()] = SourceResponse(
        uri,
        '<ul class="txt-list-row5"><li><span class="s2"><a href="/book/$title">$title</a></span></li></ul>',
      );
    }

    addPage('/list/1_1.html', '第一本');
    addPage('/list/1_2.html', '第二本');
    addPage('/rank_1.html', '排行全表');
    addPage('/month_1.html', '月榜书目');
    final protected = Uri.https('legado.example', '/list/2_1.html');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      sourceSiteChannel,
      (_) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        sourceSiteChannel,
        null,
      ),
    );
    transport.overrides[protected.toString()] = SourceResponse(
      protected,
      '<form id="captcha-form"><input name="GOEDGE_WAF_CAPTCHA_ID"></form>',
    );
    await tester.runAsync(() async {
      for (final raw in [definition, qingyueIndex()]) {
        final preview = await library.importer.preview(
          raw,
          SearchCancellation(),
        );
        await library.importSources(preview.sources);
      }
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineLibraryProvider.overrideWithValue(library)],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: InkBoxTheme.light(
            inkWash: true,
          ),
          home: const Scaffold(body: DiscoverPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('第一本'), findsWidgets);
    final l10n = AppLocalizations.of(tester.element(find.byType(DiscoverPage)));
    Uri? signIn;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      sourceSiteChannel,
      (call) async {
        if (call.method != 'open') return null;
        expect(call.arguments['login'], isTrue);
        signIn = Uri.parse(call.arguments['url'] as String);
        return null;
      },
    );
    await tester.tap(find.byTooltip(l10n.sourceWebsiteLogin));
    await tester.pumpAndSettle();
    expect(signIn, Uri.https('legado.example', '/login'));
    expect(find.text('月榜'), findsNothing);
    final firstBookTop = tester
        .getTopLeft(find.byType(OnlineResultTile).first)
        .dy;
    transport.offline = true;
    await tester.tap(find.text(l10n.onlineMore));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.widgetWithText(OutlinedButton, l10n.retry),
      findsOneWidget,
    );
    expect(find.text('第一本'), findsWidgets);
    transport.offline = false;
    await tester.tap(find.widgetWithText(OutlinedButton, l10n.retry));
    await tester.pumpAndSettle();
    expect(find.text('第二本'), findsWidgets);
    expect(find.text('第一本'), findsWidgets);
    await tester.tap(find.text('武侠仙侠'));
    await tester.pumpAndSettle();
    final verificationDialog = find.byType(AlertDialog);
    expect(verificationDialog, findsOneWidget);
    expect(
      find.descendant(
        of: verificationDialog,
        matching: find.text(l10n.sourceVerification),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: verificationDialog,
        matching: find.widgetWithText(FilledButton, l10n.sourceOpenVerification),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: verificationDialog,
        matching: find.widgetWithText(OutlinedButton, l10n.retry),
      ),
      findsOneWidget,
    );
    expect(find.text(l10n.onlineNoResults), findsNothing);
    await tester.tap(
      find.descendant(
        of: verificationDialog,
        matching: find.widgetWithText(OutlinedButton, l10n.retry),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    var visits = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      sourceSiteChannel,
      (call) async {
        if (call.method != 'open') return null;
        visits++;
        expect(call.arguments['url'], protected.toString());
        expect(call.arguments['readPage'], isTrue);
        expect(call.arguments['done'], l10n.sourceReturnRetry);
        if (visits == 1) {
          return null; // Back closes the website without retrying.
        }
        if (visits == 3) {
          addPage('/list/2_1.html', '重试后书目');
          return {'retry': true};
        }
        return {
          'html': '<ul class="txt-list-row5"><li><span class="s2"><a href="/book/2">其他书</a></span></li></ul>',
        };
      },
    );
    await tester.tap(
      find.descendant(
        of: verificationDialog,
        matching: find.widgetWithText(FilledButton, l10n.sourceOpenVerification),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(
      find.widgetWithText(FilledButton, l10n.sourceOpenVerification),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(OutlinedButton, l10n.retry),
      findsOneWidget,
    );
    await tester.tap(
      find.widgetWithText(FilledButton, l10n.sourceOpenVerification),
    );
    await tester.pumpAndSettle();
    expect(visits, 2);
    expect(find.text('其他书'), findsWidgets);
    expect(find.text('第一本'), findsNothing);
    await tester.tap(find.byTooltip(l10n.refresh));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.widgetWithText(FilledButton, l10n.sourceOpenVerification),
      ),
    );
    await tester.pumpAndSettle();
    expect(visits, 3);
    expect(find.text('重试后书目'), findsOneWidget);
    await tester.tap(find.text('排行分类'));
    await tester.pumpAndSettle();
    expect(find.text('武侠仙侠'), findsNothing);
    expect(find.text('排行全表'), findsWidgets);
    expect(
      tester.getCenter(find.text('月榜')).dy,
      greaterThan(tester.getCenter(find.text('排行分类')).dy),
    );
    await tester.tap(find.text('月榜'));
    await tester.pumpAndSettle();
    expect(find.text('月榜书目'), findsWidgets);
    addPage('/month_1.html', '刷新后的月榜书目');
    await tester.tap(find.byTooltip(l10n.refresh));
    await tester.pumpAndSettle();
    expect(find.text('刷新后的月榜书目'), findsOneWidget);
    expect(find.text('排行全表'), findsNothing);
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    expect(find.text('排行全表'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('discover-source-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l10n.sortBy));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l10n.sourceOrderLatency));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'does-not-exist');
    await tester.pumpAndSettle();
    expect(find.text(l10n.onlineNoResults), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'QINGYUE');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fixture Qingyue').last);
    await tester.pumpAndSettle();
    expect(find.text('轻悦书目'), findsWidgets);
    expect(runtime.calls, hasLength(2));
    await tester.tap(find.text('排行'));
    await tester.pumpAndSettle();
    expect(find.text('操作'), findsNothing);
    expect(find.text('排行书目'), findsWidgets);
    expect(
      tester.getCenter(find.text('榜单11')).dy,
      tester.getCenter(find.text('榜单0')).dy,
    );
    expect(
      tester.getTopLeft(find.byType(OnlineResultTile).first).dy,
      closeTo(firstBookTop, 2),
    );
    await tester.ensureVisible(find.text('榜单11'));
    await tester.tap(find.text('榜单11'));
    await tester.pumpAndSettle();
    expect(runtime.calls.last, contains('/rank/11'));
    await tester.tap(find.text('筛选'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), '书');
    await tester.tap(find.text('确认'));
    await tester.pumpAndSettle();
    expect(runtime.calls.last, contains('/rank/11'));
    await tester.tap(find.text('书库'));
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(runtime.calls.last, contains('/sort/{{page}}.html'));
    final flat = jsonDecode(
      qingyueIndex(
        url: 'https://flat.example',
        html: qingyueHtml.replaceFirst('id="source"', 'id="flat-source"'),
      ),
    ) as List<dynamic>;
    flat.single['bookSourceName'] = '平铺源';
    await tester.runAsync(() async {
      final preview = await library.importer.preview(
        jsonEncode(flat),
        SearchCancellation(),
      );
      await library.importSources(preview.sources);
    });
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('discover-source-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('平铺源').last);
    await tester.pumpAndSettle();
    expect(find.text('轻悦书目'), findsWidgets);
    expect(find.text('全部'), findsOneWidget);
    expect(
      tester.getCenter(find.text('全部')).dy,
      lessThan(tester.getCenter(find.text('书目')).dy),
    );
    expect(
      tester.getCenter(find.byType(TextFormField)).dy,
      closeTo(
        tester.getCenter(find.widgetWithText(OutlinedButton, '古代')).dy,
        1,
      ),
    );
    await tester.tap(find.text('古代'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('近代').last);
    await tester.pumpAndSettle();
    expect(find.text('近代'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    await tester.runAsync(db.close);
  });

  testWidgets(
    'Qingyue filter selection with refreshExplore regenerates header status and books',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 780);
      addTearDown(tester.view.reset);
      final db = AppDatabase.inMemory();
      var platform = '番茄';
      final runtime = _CallbackRuntime((expression, bridge) async {
        if (expression.contains('typeof getfinds')) {
          return jsonEncode([
            {
              'title': '平台',
              'type': 2,
              'chars': ['番茄', '七猫'],
              'default': platform,
              'action': 'switchPlatform()',
            },
            {'title': '当前为: $platform [小说]', 'url': '', 'type': 1},
            {'title': '$platform排行榜', 'url': '/list/$platform', 'type': 0},
          ]);
        }
        if (expression.contains('switchPlatform()')) {
          final next = await bridge!('cache.get', ['平台']);
          if (next is String && next.isNotEmpty) {
            platform = next;
            await bridge('refreshExplore', []);
          }
          return null;
        }
        if (expression.contains('typeof find')) {
          return jsonEncode([
            {
              'name': '$platform书目',
              'bookUrl': '/book/$platform',
            },
          ]);
        }
        throw StateError('Unexpected script: $expression');
      });
      final library = OnlineLibrary(
        db,
        SourceImporter(_StaticTransport()),
        {
          SourceEngineKind.legado: LegadoEngine(_StaticTransport(), runtime),
          SourceEngineKind.qingyue: QingyueEngine(
            runtime,
            QingyueBridge(_StaticTransport()),
          ),
        },
      );
      final preview = await tester.runAsync(
        () => library.importer.preview(
          qingyueIndex(url: 'https://qy-filter.example'),
          SearchCancellation(),
        ),
      );
      await tester.runAsync(() => library.importSources(preview!.sources));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [onlineLibraryProvider.overrideWithValue(library)],
          child: MaterialApp(
            locale: const Locale('zh'),
            theme: InkBoxTheme.light(),
            localizationsDelegates: kInkBoxLocalizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: DiscoverPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('当前为: 番茄 [小说]'), findsOneWidget);
      expect(find.text('番茄书目'), findsOneWidget);

      await tester.tap(find.text('全部'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(OutlinedButton, '番茄'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('七猫').last);
      await tester.pumpAndSettle();

      expect(find.text('当前为: 七猫 [小说]'), findsOneWidget);
      expect(find.text('七猫书目'), findsOneWidget);
      expect(find.text('番茄书目'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 1));
      await tester.runAsync(db.close);
    },
  );

  test(
    'QingyueEngine.applyDiscoveryControl awaits async action expression and detects refreshExplore',
    () async {
      var actionAwaited = false;
      final runtime = _CallbackRuntime((expression, bridge) async {
        // Must await the action call (`return await run()`), not fire-and-forget.
        expect(expression, contains('return await run()'));
        await bridge!('cache.set', ['gyks_variable', '{"平台":"七猫"}']);
        await bridge('refreshExplore', []);
        actionAwaited = true;
        return null;
      });
      final engine = QingyueEngine(runtime, QingyueBridge(_StaticTransport()));
      final refreshed = await engine.applyDiscoveryControl(
        const OnlineSource(
          id: 99,
          engine: 'qingyue',
          identity: 'https://qy-filter.example',
          name: 'Filter',
          sourceUrl: 'https://qy-filter.example',
          sourceGroup: '',
          original: '{}',
          sourceHtml: '<script>async function show(k){}</script>',
          revision: 1,
          enabled: true,
          discoverEnabled: true,
          searchable: true,
          discoverable: true,
        ),
        const SourceDiscovery(
          '平台',
          '',
          type: 2,
          raw: {'title': '平台', 'type': 2, 'action': "show('平台')"},
        ),
        const {'平台': '七猫'},
        SearchCancellation(),
      );
      expect(actionAwaited, isTrue);
      expect(refreshed, isTrue);
    },
  );
}

class _CallbackRuntime implements SourceScriptRuntime {
  _CallbackRuntime(this.onRun);
  final Future<Object?> Function(String expression, SourceHandler? bridge) onRun;
  @override
  bool get available => true;
  @override
  Future<Object?> run({
    required List<String> scripts,
    required String expression,
    required SearchCancellation cancel,
    String body = '',
    SourceHandler? bridge,
  }) => onRun(expression, bridge);
}

class _StaticTransport implements SourceTransport {
  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async => SourceResponse(request.uri, '');
}

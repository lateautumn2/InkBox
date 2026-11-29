import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:inkbox/core/navigation/app_router.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/data/providers/app_providers.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/online_reader.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';
import 'package:inkbox/main.dart';

import '../test/fixtures/online_sources.dart';

void verify(bool condition, String label) {
  if (!condition) throw StateError(label);
}

/// Run with the Flutter CLI and an Android target using tool/online_source_smoke.dart.
Future<void> main() => runOnlineSmoke();

Future<void> runOnlineSmoke({
  Future<void> Function(OnlineLibrary, OnlineFixtureTransport)? additional,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase.inMemory();
  final transport = OnlineFixtureTransport();
  final runtime = AndroidSourceScriptRuntime();
  final library = OnlineLibrary(db, SourceImporter(transport), {
    SourceEngineKind.legado: LegadoEngine(transport, runtime),
    SourceEngineKind.qingyue: QingyueEngine(runtime, QingyueBridge(transport)),
  });
  try {
    final cancel = SearchCancellation();
    final blocked = await runtime.run(
      scripts: const [],
      expression: "(async () => { try { await fetch('http://127.0.0.1/'); return false; } catch (_) { return typeof RTCPeerConnection === 'undefined'; } })()",
      cancel: cancel,
    );
    verify(blocked == true, 'WebView network is isolated from the host bridge');
    final noHandler = await runtime.run(
      scripts: const [],
      expression: """JSON.parse(window.__InkBoxHost.call(JSON.stringify({
        name:'legado.get',args:['https://legado.example/sections',{}]
      }))).error""",
      cancel: cancel,
    );
    verify(
      noHandler is String && noHandler.isNotEmpty,
      'Legado GET requires a registered handler',
    );
    for (final raw in [legadoFixture, qingyueIndex()]) {
      final preview = await library.importer.preview(raw, cancel);
      verify(
        preview.issues.isEmpty && preview.sources.length == 1,
        'source preview',
      );
      await library.importSources(preview.sources);
    }
    final sources = await library.sources();
    final scripted = sources.singleWhere((s) => s.engine == 'legado').copyWith(
      original: jsonEncode({
        'jsLib': 'function catalog() { return source.bookSourceUrl; }',
        'header': '@js:JSON.stringify({"X-Book":"catalog"})',
        'searchUrl': '{{catalog()}}/catalog?q={{key}}',
        'exploreUrl': "@js:java.ajax(catalog() + '/sections')",
        'ruleSearch': {
          'bookList': '@js:var rows = new Packages.java.util.ArrayList(); '
              'rows.add(result); rows;',
          'name': r'$.name',
          'bookUrl': r'$.url',
        },
      }),
    );
    final sections = Uri.parse('https://legado.example/sections');
    final catalog = Uri.parse('https://legado.example/catalog?q=Ink');
    transport.overrides[sections.toString()] = SourceResponse(
      sections,
      'Books::/catalog',
    );
    transport.overrides[catalog.toString()] = SourceResponse(
      catalog,
      '{"name":"Book A","url":"/book/a"}',
    );
    final legado = library.engine(scripted);
    verify(
      (await legado.discoverEntries(scripted, cancel)).single.title == 'Books',
      'Legado sync GET in discovery',
    );
    verify(
      (await legado.search(scripted, 'Ink', 1, cancel)).single.title == 'Book A' &&
          transport.sentRequests.last.headers['x-book'] == 'catalog',
      'Legado shared JS, headers, URL and JSON list rows',
    );
    final results = <SourceSearchResult>[];
    await library.search(sources, 'Alpha', 1, cancel, results.add);
    verify(
      results.every((result) => result.error == null),
      'search: ${results.map((r) => r.error)}',
    );
    final group = groupSearchBooks(results.expand((result) => result.books))
        .single;
    verify(group.length == 2, 'cross-source grouping');
    final id = await library.open(
      group..sort((first, second) => first.sourceId.compareTo(second.sourceId)),
      addToShelf: true,
    );
    final saved = OnlineReaderSession(library, id);
    final legion = await saved.initialize();
    verify(legion.toc.chapters.length == 2, 'Legado catalog');
    final legText = await saved.content(legion.toc.chapters.first);
    verify(
      legText.text.contains('Legado chapter second.'),
      'Legado paginated text',
    );
    await saved.saveProgress(legion.toc.chapters.first, 9, .25);
    saved.dispose();

    final qy = sources.singleWhere(
      (source) => source.engine == SourceEngineKind.qingyue.name,
    );
    final entries = await library.discoverEntries(qy, cancel);
    verify(
      entries.map((entry) => entry.type).join() == '01234',
      'Qingyue discovery entries',
    );
    verify(
      (await library.discoverBooks(qy, entries.first, 1, cancel)).length == 1,
      'Qingyue discovery',
    );
    await library.applyDiscoveryControl(qy, entries.last, {
      'Era': 'Classic',
      'Keyword': 'Ink',
    }, cancel);
    await library.discoverBooks(qy, entries.first, 1, cancel);
    verify(
      transport.requests.last.queryParameters['filters'] == 'Classic:Ink',
      'Qingyue discovery actions share source-scoped control values',
    );
    verify(
      (await library.engine(qy).search(qy, 'Alpha', 2, cancel)).isEmpty,
      'Qingyue terminal search page',
    );
    final edition = (await library.editionsFor(id))
        .singleWhere((edition) => edition.sourceId == qy.id);
    final chapters = await library.catalog(edition, qy, cancel);
    verify(
      chapters.first.volume && chapters.last.locked,
      'Qingyue volume and locked chapter',
    );
    final readable = chapters.where((chapter) => !chapter.volume).toList();
    final old = await library.workById(id);
    verify(
      await library.alignedIndex(old, edition, readable) == 0,
      'source alignment',
    );
    transport.offline = true;
    var failedSwitch = false;
    try {
      await library.switchSource(old, edition, qy, readable, 0, cancel);
    } on SourceException {
      failedSwitch = true;
    }
    verify(
      failedSwitch &&
          (await library.workById(id)).currentEdition == old.currentEdition &&
          (await library.workById(id)).charOffset == 9,
      'failed switch rollback',
    );
    transport.offline = false;
    await library.switchSource(old, edition, qy, readable, 0, cancel);
    verify(
      (await library.workById(id)).charOffset == 0,
      'new version resets offset',
    );
    transport.offline = true;
    final offline = OnlineReaderSession(library, id);
    final reopened = await offline.initialize();
    final qyText = await offline.content(reopened.toc.chapters.first);
    verify(
      qyText.text == 'A Qingyue paragraph.\nAnother line.',
      'Qingyue cached clean text',
    );
    verify(offline.cachedCount == 1, 'cache isolation');
    offline.dispose();
    transport.offline = false;
    await additional?.call(library, transport);
    debugPrint(
      'INKBOX_ONLINE_SMOKE_PASS: two source engines, rollback, cache, offline',
    );
    appRouter.go('/online');
    runApp(
      ProviderScope(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          onlineLibraryProvider.overrideWithValue(library),
        ],
        child: const InkBoxApp(),
      ),
    );
  } catch (error, stack) {
    debugPrint('INKBOX_ONLINE_SMOKE_FAIL: $error\n$stack');
    await db.close();
    runApp(
      MaterialApp(
        home: Scaffold(body: Center(child: Text('$error'))),
      ),
    );
  }
}

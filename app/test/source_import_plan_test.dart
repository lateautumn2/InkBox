import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/core/l10n/l10n_helpers.dart';
import 'package:inkbox/core/theme/inkbox_theme.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/online_library.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_import.dart';
import 'package:inkbox/features/online/source_settings.dart';
import 'package:inkbox/l10n/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'fixtures/online_sources.dart';

void main() {
  late AppDatabase db;
  late OnlineLibrary library;

  setUp(() {
    db = AppDatabase.inMemory();
    library = OnlineLibrary(db, SourceImporter(OnlineFixtureTransport()), {});
  });

  tearDown(() async {
    library.dispose();
    await db.close();
  });

  Future<SourceDraft> draft(String input) async {
    final preview = await library.importer.preview(input, SearchCancellation());
    return preview.sources.single;
  }

  test(
    'import plan distinguishes new, unchanged and updated sources',
    () async {
      final existing = await draft(legadoFixture);
      final first = await library.planSourceImport([existing]);
      expect(first[existing]!.change, SourceImportChange.add);
      await library.importSources([existing], plan: first);

      final old = (await library.sources()).single;
      await library.setEnabled(old.id, false);
      final same = await draft(legadoFixture);
      final update = await draft(
        legadoFixture.replaceFirst('Fixture Legado', 'Renamed Legado'),
      );
      final fresh = await draft(qingyueHtml);
      final plan = await library.planSourceImport([same, update, fresh]);
      expect(plan[same]!.change, SourceImportChange.unchanged);
      expect(plan[update]!.change, SourceImportChange.update);
      expect(plan[fresh]!.change, SourceImportChange.add);

      final work = await library.open([
        SourceBook(old.id, '/work', 'Existing book'),
      ], addToShelf: true);
      final originalEdition = (await library.editionsFor(work)).single;
      await library.importSources([update, fresh], plan: plan);
      final rows = await library.sources();
      final updated = rows.singleWhere((row) => row.id == old.id);
      expect(updated.enabled, isFalse);
      expect(updated.name, 'Renamed Legado');
      expect(updated.revision, old.revision + 1);
      expect(rows.any((row) => row.engine == 'qingyue'), isTrue);
      expect((await library.editionsFor(work)).single.id, originalEdition.id);
    },
  );

  test(
    'stale preview does not overwrite newer sources or partially import',
    () async {
      final existing = await draft(legadoFixture);
      final fresh = await draft(qingyueHtml);
      final stale = await library.planSourceImport([fresh, existing]);
      final newer = await draft(
        legadoFixture.replaceFirst('Fixture Legado', 'Newer Legado'),
      );
      await library.importSources([newer]);
      await expectLater(
        library.importSources([fresh, existing], plan: stale),
        throwsA(isA<SourceImportConflict>()),
      );
      final rows = await library.sources();
      expect(rows.single.name, 'Newer Legado');
    },
  );

  testWidgets('preview selects new sources but requires opting into updates', (
    tester,
  ) async {
    final base = (jsonDecode(legadoFixture) as List).single as Map;
    final original = {...base};
    final unchanged = {
      ...base,
      'bookSourceUrl': 'https://stable.example',
      'bookSourceName': 'Stable source',
    };
    final update = {...original, 'bookSourceName': 'Renamed Legado'};
    final fresh = {
      ...base,
      'bookSourceUrl': 'https://new.example',
      'bookSourceName': 'Fresh source',
    };
    await tester.runAsync(() async {
      final previous = await library.importer.preview(
        jsonEncode([original, unchanged]),
        SearchCancellation(),
      );
      await library.importSources(previous.sources);
    });
    final app = ProviderScope(
      overrides: [onlineLibraryProvider.overrideWithValue(library)],
      child: MaterialApp(
        localizationsDelegates: kInkBoxLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        theme: InkBoxTheme.light(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSourceImport(context),
              child: const Text('Open import'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app);
    await tester.tap(find.text('Open import'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byType(TextField),
      jsonEncode([update, unchanged, fresh]),
    );
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Preview'));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    expect(find.text('New 1'), findsOneWidget);
    expect(find.text('Update 1'), findsOneWidget);
    expect(find.text('Unchanged 1'), findsOneWidget);
    expect(find.text('Import sources (1)'), findsOneWidget);

    final stable = find.text('Stable source');
    await tester.ensureVisible(stable);
    await tester.tap(stable);
    await tester.pumpAndSettle();
    expect(find.text('Import sources (1)'), findsOneWidget);

    final updated = find.text('Renamed Legado');
    await tester.ensureVisible(updated);
    await tester.tap(updated);
    await tester.pumpAndSettle();
    expect(find.text('Import sources (2)'), findsOneWidget);
  });

  testWidgets('group controls change only sources visible in the group', (
    tester,
  ) async {
    final base = (jsonDecode(legadoFixture) as List).single as Map;
    final rows = [
      for (final (name, url, group) in [
        ('Target in group A', 'https://a.example', 'Group A'),
        ('Hidden in group A', 'https://b.example', 'Group A'),
        ('Target in group B', 'https://c.example', 'Group B'),
      ])
        {
          ...base,
          'bookSourceUrl': url,
          'bookSourceName': name,
          'bookSourceGroup': group,
        },
    ];
    await tester.runAsync(() async {
      final previous = await library.importer.preview(
        jsonEncode(rows),
        SearchCancellation(),
      );
      await library.importSources(previous.sources);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [onlineLibraryProvider.overrideWithValue(library)],
        child: MaterialApp(
          localizationsDelegates: kInkBoxLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          theme: InkBoxTheme.light(),
          home: const Scaffold(body: SourceSettings()),
        ),
      ),
    );
    await tester.runAsync(() async {
      await tester.pump();
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Target');
    await tester.pumpAndSettle();
    expect(find.text('Hidden in group A'), findsNothing);

    final menu = find.byKey(
      const ValueKey(('source-group-actions', 'Group A')),
    );
    await tester.ensureVisible(menu);
    await tester.tap(menu);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Disable shown sources (1)'));
      await tester.pump(const Duration(milliseconds: 400));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    final saved = (await tester.runAsync(() => library.sources()))!;
    expect(
      saved.singleWhere((row) => row.sourceUrl == 'https://a.example').enabled,
      isFalse,
    );
    expect(
      saved.singleWhere((row) => row.sourceUrl == 'https://b.example').enabled,
      isTrue,
    );
    expect(
      saved.singleWhere((row) => row.sourceUrl == 'https://c.example').enabled,
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 20));
  });
}

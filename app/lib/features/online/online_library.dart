import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import '../../data/providers/app_providers.dart';
import 'legado_engine.dart';
import 'qingyue_engine.dart';
import 'source_comic.dart';
import 'source_engine.dart';
import 'source_import.dart';
import 'source_playback.dart';
import 'source_script.dart';
import 'source_session_store.dart';
import 'source_site_session.dart';
import 'source_transport.dart';

part 'online_cache.dart';
part 'online_comic.dart';
part 'online_playback_library.dart';

final sourceSessionStoreProvider = Provider<SourceSessionStore>(
  (ref) => SourceSessionStore(
    db: ref.watch(appDatabaseProvider),
    secrets: PlatformSourceSecretStore(ref.watch(platformBridgeProvider)),
  ),
);
final sourceTransportProvider = Provider<SourceTransport>(
  (ref) => SourceSiteTransport(
    PublicSourceTransport(),
    sessionStore: ref.watch(sourceSessionStoreProvider),
  ),
);
final sourceRuntimeProvider = Provider<SourceScriptRuntime>(
  (ref) => AndroidSourceScriptRuntime(),
);
final onlineLibraryProvider = Provider<OnlineLibrary>((ref) {
  final transport = ref.watch(sourceTransportProvider);
  final runtime = ref.watch(sourceRuntimeProvider);
  final sessionStore = ref.watch(sourceSessionStoreProvider);
  final library = OnlineLibrary(
    ref.watch(appDatabaseProvider),
    SourceImporter(transport),
    {
      SourceEngineKind.legado: LegadoEngine(
        transport,
        runtime,
        sessionStore: sessionStore,
      ),
      SourceEngineKind.qingyue: QingyueEngine(
        runtime,
        QingyueBridge(
          transport,
          sessionStore: sessionStore,
          runtime: runtime,
        ),
      ),
    },
  );
  ref.onDispose(library.dispose);
  return library;
});

final onlineSourcesProvider = StreamProvider<List<OnlineSource>>(
  (ref) => ref.watch(onlineLibraryProvider).watchSources(),
);
final onlineShelfProvider = StreamProvider<List<OnlineShelfEntry>>(
  (ref) => ref.watch(onlineLibraryProvider).watchShelf(),
);

typedef OnlineShelfEntry = ({
  OnlineWork work,
  OnlineSource source,
  OnlineEdition edition,
});

typedef OnlineCatalogUpdate = ({
  int revision,
  List<SourceChapter> chapters,
  Set<String> added,
});

class SourceSearchResult {
  const SourceSearchResult(this.source, this.books, this.elapsed, this.error);
  final OnlineSource source;
  final List<SourceBook> books;
  final Duration elapsed;
  final SourceException? error;
}

class OnlineLibrary {
  OnlineLibrary(this.db, this.importer, this.engines);

  final AppDatabase db;
  final SourceImporter importer;
  final Map<SourceEngineKind, SourceEngine> engines;
  final _automatic = <int, Set<SearchCancellation>>{};
  final _fetches = <(int, int, String), Future<String>>{};
  final _images = <(int, int, String), Future<Uint8List>>{};
  final _imageRequests = <SearchCancellation>{};
  final _downloads = <int, Set<SearchCancellation>>{};
  final _cacheWorkers = _CacheWorkers();
  final _editionEpoch = <int, int>{};
  int _bookEpoch = 0;
  int _imageEpoch = 0;

  (int, int) _epoch(int edition) => (_bookEpoch, _editionEpoch[edition] ?? 0);

  void dispose() {
    for (final cancel in [
      ..._imageRequests,
      ..._downloads.values.expand((e) => e),
    ]) {
      cancel.cancel();
    }
    for (final sourceId in _automatic.keys.toList()) {
      _cancelAutomatic(sourceId);
    }
  }

  Stream<List<OnlineSource>> watchSources() =>
      (db.select(db.onlineSources)..orderBy([
            (row) => OrderingTerm.asc(row.sourceGroup),
            (row) => OrderingTerm.asc(row.name),
          ]))
          .watch();

  Future<List<OnlineSource>> sources() => db.select(db.onlineSources).get();

  Stream<List<OnlineShelfEntry>> watchShelf() {
    final works = db.onlineWorks;
    final editions = db.onlineEditions;
    final sources = db.onlineSources;
    final query =
        db.select(works).join([
            innerJoin(editions, editions.id.equalsExp(works.currentEdition)),
            innerJoin(sources, sources.id.equalsExp(editions.sourceId)),
          ])
          ..where(works.onShelf.equals(true))
          ..orderBy([OrderingTerm.desc(works.id)]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          (
            work: row.readTable(works),
            source: row.readTable(sources),
            edition: row.readTable(editions),
          ),
      ],
    );
  }

  Future<Map<SourceDraft, SourceImportEntry>> planSourceImport(
    Iterable<SourceDraft> drafts,
  ) async {
    final existing = {
      for (final source in await db.select(db.onlineSources).get())
        (source.engine, source.identity): source,
    };
    return {
      for (final draft in drafts)
        draft: compareSourceImport(
          draft,
          existing[(draft.engine.name, draft.identity)],
        ),
    };
  }

  Future<void> importSources(
    Iterable<SourceDraft> selected, {
    Map<SourceDraft, SourceImportEntry>? plan,
  }) async {
    final updated = <int>[];
    await db.transaction(() async {
      for (final draft in selected) {
        final existing =
            await (db.select(db.onlineSources)..where(
                  (row) =>
                      row.identity.equals(draft.identity) &
                      row.engine.equals(draft.engine.name),
                ))
                .getSingleOrNull();
        final actual = compareSourceImport(draft, existing);
        if (plan != null && plan[draft] != actual) {
          throw const SourceImportConflict();
        }
        if (existing == null) {
          await db
              .into(db.onlineSources)
              .insert(
                OnlineSourcesCompanion.insert(
                  engine: draft.engine.name,
                  identity: draft.identity,
                  name: draft.name,
                  sourceUrl: draft.url,
                  sourceGroup: draft.group,
                  original: draft.original,
                  sourceHtml: Value(draft.scriptHtml),
                  enabled: draft.enabled,
                  discoverEnabled: draft.discoverEnabled,
                  searchable: draft.searchable,
                  discoverable: draft.discoverable,
                ),
              );
        } else if (actual.change == SourceImportChange.update) {
          await (db.update(
            db.onlineSources,
          )..where((row) => row.id.equals(existing.id))).write(
            OnlineSourcesCompanion(
              name: Value(draft.name),
              sourceUrl: Value(draft.url),
              sourceGroup: Value(draft.group),
              original: Value(draft.original),
              sourceHtml: Value(draft.scriptHtml),
              revision: Value(existing.revision + 1),
              searchable: Value(draft.searchable),
              discoverable: Value(draft.discoverable),
              health: const Value(null),
              checkedAt: const Value(null),
              latency: const Value(null),
            ),
          );
          updated.add(existing.id);
        }
      }
    });
    for (final id in updated) {
      _cancelAutomatic(id);
    }
  }

  void _cancelAutomatic(int id) {
    for (final operation in _automatic.remove(id) ?? <SearchCancellation>{}) {
      operation.cancel();
    }
  }

  Future<void> setEnabled(int id, bool enabled) =>
      setSourcesEnabled([id], enabled);

  Future<void> setSourcesEnabled(Iterable<int> sourceIds, bool enabled) async {
    final ids = sourceIds.toSet().toList(growable: false);
    if (ids.isEmpty) return;
    const batchSize = 500;
    await db.transaction(() async {
      for (var start = 0; start < ids.length; start += batchSize) {
        final batch = ids.skip(start).take(batchSize);
        await (db.update(db.onlineSources)..where(
              (row) => row.id.isIn(batch) & row.enabled.equals(!enabled),
            ))
            .write(OnlineSourcesCompanion(enabled: Value(enabled)));
      }
    });
    if (!enabled) {
      for (final id in ids) {
        _cancelAutomatic(id);
      }
    }
  }

  Future<void> setDiscovery(int id, bool enabled) async {
    await (db.update(db.onlineSources)..where((row) => row.id.equals(id)))
        .write(OnlineSourcesCompanion(discoverEnabled: Value(enabled)));
    if (!enabled) _cancelAutomatic(id);
  }

  /// Removes a source and cleans up its editions, cached catalogs/chapters,
  /// images, states, and any works that no longer have editions.
  Future<void> deleteSource(int id) async {
    _cancelAutomatic(id);
    await db.transaction(() async {
      final editions = await (db.select(
        db.onlineEditions,
      )..where((row) => row.sourceId.equals(id))).get();
      if (editions.isNotEmpty) {
        final editionIds = [for (final edition in editions) edition.id];
        final workIds = {for (final edition in editions) edition.workId};
        await (db.delete(
          db.onlineCachedChapters,
        )..where((row) => row.editionId.isIn(editionIds))).go();
        await (db.delete(
          db.onlineCatalogs,
        )..where((row) => row.editionId.isIn(editionIds))).go();

        final orphanedWorkIds = <int>[];
        for (final workId in workIds) {
          final remaining =
              await (db.select(db.onlineEditions)..where(
                    (row) => row.workId.equals(workId) & row.sourceId.equals(id).not(),
                  ))
                  .get();
          final fallbackEditionId = remaining.isEmpty ? null : remaining.first.id;
          await (db.update(db.onlineWorks)..where(
                (row) =>
                    row.id.equals(workId) & row.currentEdition.isIn(editionIds),
              ))
              .write(
                OnlineWorksCompanion(
                  currentEdition: Value(fallbackEditionId),
                  chapterId: const Value(null),
                  locationRevision: const Value(null),
                  charOffset: const Value(0),
                ),
              );
          if (remaining.isEmpty) {
            orphanedWorkIds.add(workId);
          }
        }

        await (db.delete(
          db.onlineEditions,
        )..where((row) => row.sourceId.equals(id))).go();
        if (orphanedWorkIds.isNotEmpty) {
          await (db.delete(
            db.onlineWorks,
          )..where((row) => row.id.isIn(orphanedWorkIds))).go();
        }
      }

      await (db.delete(
        db.onlineCachedImages,
      )..where((row) => row.sourceId.equals(id))).go();
      await (db.delete(
        db.onlineSourceStates,
      )..where((row) => row.sourceId.equals(id))).go();
      await (db.delete(
        db.onlineSources,
      )..where((row) => row.id.equals(id))).go();
    });
  }

  SourceEngine engine(OnlineSource source) =>
      engines[SourceEngineKind.of(source)]!;

  Future<T> _withAutomatic<T>(
    OnlineSource source,
    SearchCancellation parent,
    Future<T> Function(OnlineSource, SearchCancellation) action, {
    bool discovery = false,
  }) async {
    final cancel = SearchCancellation();
    final unsubscribe = parent.listen(cancel.cancel);
    final active = _automatic.putIfAbsent(source.id, () => {});
    active.add(cancel);
    try {
      final fresh = await sourceById(source.id);
      cancel.check();
      if (!fresh.enabled ||
          (discovery && (!fresh.discoverable || !fresh.discoverEnabled))) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Source disabled',
        );
      }
      return await action(fresh, cancel);
    } finally {
      active.remove(cancel);
      if (active.isEmpty && identical(_automatic[source.id], active)) {
        _automatic.remove(source.id);
      }
      unsubscribe();
      cancel.cancel();
    }
  }

  Future<void> search(
    Iterable<OnlineSource> sources,
    String key,
    int page,
    SearchCancellation cancel,
    void Function(SourceSearchResult) onSource,
  ) async {
    final queue = sources
        .where((source) => source.enabled && source.searchable)
        .iterator;
    Future<void> run() async {
      while (!cancel.cancelled && queue.moveNext()) {
        final source = queue.current;
        final watch = Stopwatch()..start();
        List<SourceBook> books = const [];
        SourceException? error;
        try {
          books = await _withAutomatic(source, cancel, (fresh, operation) {
            if (!fresh.searchable) {
              throw const SourceException(
                SourceErrorKind.cancelled,
                'Search is no longer supported by this source',
              );
            }
            return engine(fresh).search(fresh, key, page, operation);
          });
        } on SourceException catch (failure) {
          error = failure;
        } catch (_) {
          error = const SourceException(
            SourceErrorKind.invalid,
            'Source could not parse the search response',
          );
        }
        if (!cancel.cancelled) {
          onSource(SourceSearchResult(source, books, watch.elapsed, error));
        }
      }
    }

    final options = await sourceOptions();
    await Future.wait(List.generate(options.searchThreads, (_) => run()));
  }

  Future<List<SourceDiscovery>> discoverEntries(
    OnlineSource source,
    SearchCancellation cancel,
  ) => _withAutomatic(
    source,
    cancel,
    (fresh, operation) => engine(fresh).discoverEntries(fresh, operation),
    discovery: true,
  );

  Future<List<SourceBook>> discoverBooks(
    OnlineSource source,
    SourceDiscovery entry,
    int page,
    SearchCancellation cancel,
  ) => _withAutomatic(
    source,
    cancel,
    (fresh, operation) =>
        engine(fresh).discoverBooks(fresh, entry, page, operation),
    discovery: true,
  );

  Future<bool> applyDiscoveryControl(
    OnlineSource source,
    SourceDiscovery control,
    Map<String, String> values,
    SearchCancellation cancel, {
    void Function(String)? onToast,
  }) => _withAutomatic(source, cancel, (fresh, operation) {
    final implementation = engine(fresh);
    if (implementation is! QingyueEngine) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Discovery control is unavailable',
      );
    }
    return implementation.applyDiscoveryControl(
      fresh,
      control,
      values,
      operation,
      onToast: onToast,
    );
  }, discovery: true);

  Future<void> check(OnlineSource source, SearchCancellation cancel) async {
    final watch = Stopwatch()..start();
    var status = 'ok';
    try {
      if (source.searchable) {
        final books = await engine(source).search(source, 'InkBox', 1, cancel);
        if (books.isEmpty) status = 'no_results';
      } else if (source.discoverable) {
        final entries = await engine(source).discoverEntries(source, cancel);
        final first = entries.where((entry) => entry.listsBooks).firstOrNull;
        if (first != null) {
          final books = await engine(source).discoverBooks(source, first, 1, cancel);
          if (books.isEmpty) status = 'no_results';
        } else {
          status = SourceErrorKind.unsupported.name;
        }
      } else {
        status = SourceErrorKind.unsupported.name;
      }
    } on SourceException catch (error) {
      status = error.kind.name;
    } catch (_) {
      status = SourceErrorKind.invalid.name;
    }
    if (cancel.cancelled) return;
    await (db.update(db.onlineSources)..where(
          (row) =>
              row.id.equals(source.id) & row.revision.equals(source.revision),
        ))
        .write(
          OnlineSourcesCompanion(
            health: Value(status),
            checkedAt: Value(DateTime.now().millisecondsSinceEpoch),
            latency: Value(watch.elapsedMilliseconds),
          ),
        );
  }

  Future<OnlineSource?> findSourceById(int id) => (db.select(
    db.onlineSources,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  Future<OnlineSource> sourceById(int id) => (db.select(
    db.onlineSources,
  )..where((row) => row.id.equals(id))).getSingle();
  Future<OnlineWork> workById(int id) => (db.select(
    db.onlineWorks,
  )..where((row) => row.id.equals(id))).getSingle();
  Future<OnlineEdition> editionById(int id) => (db.select(
    db.onlineEditions,
  )..where((row) => row.id.equals(id))).getSingle();
  Future<List<OnlineEdition>> editionsFor(int id) => (db.select(
    db.onlineEditions,
  )..where((row) => row.workId.equals(id))).get();

  SourceBook editionBook(OnlineEdition edition) => SourceBook.fromJson(
    edition.sourceId,
    sourceMap(jsonDecode(edition.metadata)),
  );

  Future<int> open(List<SourceBook> candidates, {bool addToShelf = false}) =>
      db.transaction(() async {
        final first = candidates.first;
        if (candidates.any((book) => book.mediaKind != first.mediaKind)) {
          throw const SourceException(
            SourceErrorKind.invalid,
            'Editions of different media types cannot share a work',
          );
        }
        final matches = <(SourceBook, OnlineEdition?)>[];
        final seen = <(int, String)>{};
        for (final book in candidates) {
          if (!seen.add((book.sourceId, book.nativeId))) continue;
          final edition =
              await (db.select(db.onlineEditions)..where(
                    (row) =>
                        row.sourceId.equals(book.sourceId) &
                        row.nativeId.equals(book.nativeId),
                  ))
                  .getSingleOrNull();
          if (edition != null &&
              editionBook(edition).mediaKind != first.mediaKind) {
            throw const SourceException(
              SourceErrorKind.unsupported,
              'The source changed this work to a different media type',
            );
          }
          matches.add((book, edition));
        }
        final existing = matches.map((match) => match.$2).nonNulls.firstOrNull;
        final id =
            existing?.workId ??
            await db
                .into(db.onlineWorks)
                .insert(
                  OnlineWorksCompanion.insert(
                    title: first.title,
                    author: first.author,
                  ),
                );
        int? selected = existing?.id;
        for (final (book, edition) in matches) {
          if (edition == null) {
            final next = await db
                .into(db.onlineEditions)
                .insert(
                  OnlineEditionsCompanion.insert(
                    workId: id,
                    sourceId: book.sourceId,
                    nativeId: book.nativeId,
                    metadata: jsonEncode(book.toJson()),
                  ),
                );
            selected ??= next;
          } else if (book.cover.isNotEmpty &&
              editionBook(edition).cover.isEmpty) {
            final fields = editionBook(edition).toJson()
              ..['coverUrl'] = book.cover;
            await (db.update(
              db.onlineEditions,
            )..where((row) => row.id.equals(edition.id))).write(
              OnlineEditionsCompanion(metadata: Value(jsonEncode(fields))),
            );
          }
        }
        if (existing == null) {
          await (db.update(
            db.onlineWorks,
          )..where((row) => row.id.equals(id))).write(
            OnlineWorksCompanion(
              currentEdition: Value(selected),
              onShelf: Value(addToShelf),
            ),
          );
        } else if (addToShelf) {
          await setOnShelf(id, true);
        }
        return id;
      });

  Future<void> setOnShelf(int id, bool value) =>
      (db.update(db.onlineWorks)..where((row) => row.id.equals(id))).write(
        OnlineWorksCompanion(onShelf: Value(value)),
      );

  Future<OnlineCatalogUpdate> checkForUpdates(
    OnlineShelfEntry entry,
    SearchCancellation cancel,
  ) => _withAutomatic(entry.source, cancel, (source, operation) async {
    final before = await cachedCatalog(entry.edition, source);
    final known = {
      for (final chapter in before ?? const <SourceChapter>[])
        if (!chapter.volume) chapter.id,
    };
    final refreshed = await catalog(
      entry.edition,
      source,
      operation,
      refresh: true,
    );
    final chapters = refreshed.where((chapter) => !chapter.volume).toList();
    // A source may delete its former last chapter. Find the last surviving
    // anchor in the refreshed catalog rather than losing this update entirely.
    final previousEnd = chapters.lastIndexWhere(
      (chapter) => known.contains(chapter.id),
    );
    return (
      revision: source.revision,
      chapters: chapters,
      added: {
        if (previousEnd >= 0)
          for (final chapter in chapters.skip(previousEnd + 1))
            if (!known.contains(chapter.id)) chapter.id,
      },
    );
  });

  Future<List<SourceChapter>?> cachedCatalog(
    OnlineEdition edition,
    OnlineSource source,
  ) async {
    final row =
        await (db.select(db.onlineCatalogs)..where(
              (row) =>
                  row.editionId.equals(edition.id) &
                  row.revision.equals(source.revision),
            ))
            .getSingleOrNull();
    if (row == null) return null;
    final list = jsonDecode(row.chapters) as List<dynamic>;
    return [
      for (final (index, item) in list.indexed)
        SourceChapter.fromJson(sourceMap(item), index),
    ];
  }

  Future<List<SourceChapter>> catalog(
    OnlineEdition edition,
    OnlineSource source,
    SearchCancellation cancel, {
    bool refresh = false,
  }) async {
    final epoch = _epoch(edition.id);
    if (!refresh) {
      final local = await cachedCatalog(edition, source);
      if (local != null) return local;
    }
    final implementation = engine(source);
    final book = await implementation.detail(
      source,
      editionBook(edition),
      cancel,
    );
    final chapters = await implementation.toc(source, book, cancel);
    cancel.check();
    if (!chapters.any((chapter) => !chapter.volume)) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'No readable chapters found',
      );
    }
    return db.transaction(() async {
      cancel.check();
      if (epoch != _epoch(edition.id)) throw _cacheCleared;
      if ((await sourceById(source.id)).revision != source.revision) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Source definition changed',
        );
      }
      await (db.update(
        db.onlineEditions,
      )..where((row) => row.id.equals(edition.id))).write(
        OnlineEditionsCompanion(metadata: Value(jsonEncode(book.toJson()))),
      );
      await db
          .into(db.onlineCatalogs)
          .insertOnConflictUpdate(
            OnlineCatalogsCompanion.insert(
              editionId: edition.id,
              revision: source.revision,
              chapters: jsonEncode(
                chapters.map((chapter) => chapter.toJson()).toList(),
              ),
            ),
          );
      return chapters;
    });
  }

  Future<void> invalidateCatalogCache(
    OnlineEdition edition,
    OnlineSource source,
  ) => (db.delete(db.onlineCatalogs)..where(
        (row) =>
            row.editionId.equals(edition.id) &
            row.revision.equals(source.revision),
      ))
      .go();

  Future<void> invalidateChapterCache(
    OnlineEdition edition,
    OnlineSource source,
    String chapterId,
  ) => (db.delete(db.onlineCachedChapters)..where(
        (row) =>
            row.editionId.equals(edition.id) &
            row.revision.equals(source.revision) &
            row.nativeId.equals(chapterId),
      ))
      .go();

  Future<Set<String>> cachedChapters(
    OnlineEdition edition,
    OnlineSource source,
  ) async {
    final table = db.onlineCachedChapters;
    final query = db.selectOnly(table)
      ..addColumns([table.nativeId])
      ..where(
        table.editionId.equals(edition.id) &
            table.revision.equals(source.revision),
      );
    return (await query.get()).map((row) => row.read(table.nativeId)!).toSet();
  }

  Future<String?> _cachedContent(
    OnlineEdition edition,
    OnlineSource source,
    String id,
  ) async {
    final row =
        await (db.select(db.onlineCachedChapters)..where(
              (row) =>
                  row.editionId.equals(edition.id) &
                  row.revision.equals(source.revision) &
                  row.nativeId.equals(id),
            ))
            .getSingleOrNull();
    return row?.content;
  }

  Future<String> chapter(
    OnlineEdition edition,
    OnlineSource source,
    List<SourceChapter> readable,
    int index,
    SearchCancellation cancel, {
    bool prefetch = false,
    bool refresh = false,
  }) async {
    if (editionBook(edition).mediaKind != SourceMediaKind.text) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'This edition is not a text work',
      );
    }
    final epoch = _epoch(edition.id);
    final target = readable[index];
    if (target.locked) {
      throw const SourceException(
        SourceErrorKind.locked,
        'This chapter requires purchase',
      );
    }
    final next = index + 1 < readable.length ? readable[index + 1] : null;
    cancel.check();
    if (!refresh) {
      final local = await _cachedContent(edition, source, target.id);
      cancel.check();
      if (local != null) return local;
    }
    if (prefetch) {
      return _withAutomatic(source, cancel, (fresh, operation) {
        if (fresh.revision != source.revision) {
          throw const SourceException(
            SourceErrorKind.cancelled,
            'Source definition changed',
          );
        }
        return chapter(
          edition, fresh, readable, index, operation, refresh: refresh,
        );
      });
    }
    final key = (edition.id, source.revision, target.id);
    final running = _fetches[key];
    if (running != null) {
      try {
        final text = await running;
        cancel.check();
        return text;
      } on SourceException catch (error) {
        if (error.kind != SourceErrorKind.cancelled || cancel.cancelled) {
          rethrow;
        }
        return chapter(
          edition, source, readable, index, cancel, refresh: refresh,
        );
      }
    }
    final fetch = () async {
      final fresh = await editionById(edition.id);
      final body = await engine(source)
          .content(source, editionBook(fresh), target, next, cancel);
      cancel.check();
      if (body.trim().isEmpty) {
        throw const SourceException(SourceErrorKind.invalid, 'Empty chapter');
      }
      await db.transaction(() async {
        cancel.check();
        if (_epoch(edition.id) != epoch) throw _cacheCleared;
        await db
            .into(db.onlineCachedChapters)
            .insertOnConflictUpdate(
              OnlineCachedChaptersCompanion.insert(
                editionId: edition.id,
                revision: source.revision,
                nativeId: target.id,
                content: body,
              ),
            );
      });
      return body;
    }();
    _fetches[key] = fetch;
    try {
      return await fetch;
    } finally {
      _fetches.remove(key);
    }
  }

  Future<void> saveProgress(
    int workId,
    int editionId,
    OnlineSource source,
    SourceChapter chapter,
    int index,
    int offset,
    double ratio,
  ) => db.transaction(() async {
    if ((await sourceById(source.id)).revision != source.revision) return;
    await (db.update(db.onlineWorks)..where(
          (row) => row.id.equals(workId) & row.currentEdition.equals(editionId),
        ))
        .write(
          OnlineWorksCompanion(
            chapterIndex: Value(index),
            chapterId: Value(chapter.id),
            locationRevision: Value(source.revision),
            charOffset: Value(offset),
            progress: Value(ratio),
          ),
        );
  });

  Future<int?> alignedIndex(
    OnlineWork work,
    OnlineEdition target,
    List<SourceChapter> targetChapters,
  ) async {
    if (target.workId != work.id) return null;
    if (work.chapterId == null) return 0;
    final original = await editionById(work.currentEdition!);
    final oldSource = await sourceById(original.sourceId);
    final oldCatalog = await cachedCatalog(
      original,
      oldSource.copyWith(revision: work.locationRevision ?? oldSource.revision),
    );
    final current = oldCatalog
        ?.where((chapter) => chapter.id == work.chapterId)
        .firstOrNull;
    if (current == null) return null;
    final title = normalizeTitle(current.title);
    if (title.isEmpty) return null;
    final exact = targetChapters.indexed
        .where((row) => normalizeTitle(row.$2.title) == title)
        .toList();
    if (exact.length == 1) return exact.single.$1;
    final sameIndex = exact
        .where((row) => row.$2.index == current.index)
        .toList();
    return sameIndex.length == 1 ? sameIndex.single.$1 : null;
  }

  Future<void> switchSource(
    OnlineWork original,
    OnlineEdition edition,
    OnlineSource source,
    List<SourceChapter> readable,
    int index,
    SearchCancellation cancel,
  ) async {
    if (original.id != edition.workId ||
        original.currentEdition == edition.id) {
      return;
    }
    final content = await chapter(edition, source, readable, index, cancel);
    final old = await editionById(original.currentEdition!);
    final oldSource = await sourceById(old.sourceId);
    final positionSource = oldSource.copyWith(
      revision: original.locationRevision ?? oldSource.revision,
    );
    final previous = original.chapterId == null
        ? null
        : await _cachedContent(old, positionSource, original.chapterId!);
    cancel.check();
    await db.transaction(() async {
      cancel.check();
      if ((await sourceById(source.id)).revision != source.revision) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Source definition changed',
        );
      }
      final sameText = previous == content;
      final changed =
          await (db.update(db.onlineWorks)..where(
                (row) =>
                    row.id.equals(original.id) &
                    row.currentEdition.equals(old.id) &
                    row.chapterIndex.equals(original.chapterIndex) &
                    row.chapterId.equalsNullable(original.chapterId) &
                    row.locationRevision.equalsNullable(
                      original.locationRevision,
                    ) &
                    row.charOffset.equals(original.charOffset),
              ))
              .write(
                OnlineWorksCompanion(
                  currentEdition: Value(edition.id),
                  chapterId: Value(readable[index].id),
                  chapterIndex: Value(index),
                  locationRevision: Value(source.revision),
                  charOffset: Value(sameText ? original.charOffset : 0),
                  progress: Value(index / readable.length),
                ),
              );
      if (changed != 1) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Reading position changed. Try again.',
        );
      }
      if (sameText) {
        await _copyAlignedBookmarks(
          readerNamespace(original.id, old.id, positionSource.revision),
          original.chapterIndex,
          readerNamespace(original.id, edition.id, source.revision),
          index,
        );
      }
    });
  }

  Future<void> _copyAlignedBookmarks(
    String from,
    int oldChapter,
    String to,
    int newChapter,
  ) async {
    for (final mark in await db.getAnnotationsFor(from)) {
      if (mark.kind != 'bookmark' || mark.chapterIndex != oldChapter) continue;
      final match = RegExp(r'^ch:\d+;off:(\d+)$').firstMatch(mark.locator);
      if (match == null) continue;
      final offset = match[1]!;
      await db
          .into(db.annotations)
          .insert(
            AnnotationsCompanion.insert(
              uuid: 'bm_${to}_${newChapter}_$offset',
              contentHash: to,
              mediaKind: 'online',
              kind: 'bookmark',
              chapterIndex: Value(newChapter),
              locator: 'ch:$newChapter;off:$offset',
              excerpt: Value(mark.excerpt),
              updatedAtMs: mark.updatedAtMs,
            ),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }
}

String readerNamespace(int work, int edition, int revision) =>
    'online:$work:$edition:$revision';

String normalizeTitle(String value) =>
    value.trim().toLowerCase().replaceAll(RegExp(r'[\s\u3000·・，。,.!:：]'), '');

List<List<SourceBook>> groupSearchBooks(Iterable<SourceBook> matches) {
  final grouped = <Object, List<SourceBook>>{};
  final seen = <(int, String)>{};
  for (final match in matches) {
    final id = (match.sourceId, match.nativeId);
    if (!seen.add(id)) continue;
    final title = normalizeTitle(match.title);
    final author = normalizeTitle(match.author);
    final key =
        title.isEmpty ||
            author.isEmpty ||
            const {'未知作者', '佚名', 'unknown'}.contains(author)
        ? id
        : (match.mediaKind, title, author);
    grouped.putIfAbsent(key, () => []).add(match);
  }
  return grouped.values.toList();
}

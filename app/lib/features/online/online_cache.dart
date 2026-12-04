part of 'online_library.dart';

const defaultSourceOptions = OnlineSourceOptions(
  id: 1,
  prefetch: 2,
  searchThreads: 4,
  cacheThreads: 2,
);
const _cacheCleared = SourceException(
  SourceErrorKind.cancelled,
  'Cache cleared',
);

typedef OnlineCacheUsage = ({int images, int books, int covers, int catalogs});
typedef DownloadProgress = ({int completed, int total});

class DownloadPartialFailure implements Exception {
  const DownloadPartialFailure({
    required this.completed,
    required this.total,
    required this.failed,
  });

  final int completed, total, failed;
}

// All background downloads, including covers, share this queue across books.
class _CacheWorkers {
  final _waiting = Queue<void Function()>();
  int _running = 0;
  int limit = defaultSourceOptions.cacheThreads;

  Future<T> run<T>(Future<T> Function() task) {
    final result = Completer<T>();
    _waiting.add(() async {
      try {
        result.complete(await task());
      } catch (error, stack) {
        result.completeError(error, stack);
      } finally {
        _running--;
        _pump();
      }
    });
    _pump();
    return result.future;
  }

  void _pump() {
    while (_running < limit && _waiting.isNotEmpty) {
      _running++;
      _waiting.removeFirst()();
    }
  }
}

extension OnlineCaching on OnlineLibrary {
  Future<OnlineSourceOptions> sourceOptions() async =>
      await db.select(db.onlineSourceSettings).getSingleOrNull() ??
      defaultSourceOptions;

  Stream<OnlineSourceOptions> watchSourceOptions() => db
      .select(db.onlineSourceSettings)
      .watchSingleOrNull()
      .map((options) => options ?? defaultSourceOptions);

  Future<void> saveSourceOptions(OnlineSourceOptions options) async {
    final saved = options.copyWith(
      id: 1,
      prefetch: options.prefetch.clamp(0, 100),
      searchThreads: options.searchThreads.clamp(1, 16),
      cacheThreads: options.cacheThreads.clamp(1, 12),
    );
    await db.into(db.onlineSourceSettings).insertOnConflictUpdate(saved);
    _cacheWorkers.limit = saved.cacheThreads;
    _cacheWorkers._pump();
  }

  Stream<OnlineCacheUsage> watchCacheUsage() => db
      .customSelect(
        '''
    SELECT
      (SELECT COUNT(*) FROM online_cached_images) AS covers,
      (SELECT COUNT(*) FROM online_catalogs) AS catalogs,
      (SELECT COALESCE(SUM(length(bytes)),0) FROM online_cached_images) AS images,
      (SELECT COALESCE(SUM(length(CAST(content AS BLOB))),0) FROM online_cached_chapters)
      + (SELECT COALESCE(SUM(length(CAST(chapters AS BLOB))),0) FROM online_catalogs) AS books
    ''',
        readsFrom: {
          db.onlineCachedImages,
          db.onlineCatalogs,
          db.onlineCachedChapters,
        },
      )
      .watchSingle()
      .map(
        (row) => (
          images: row.read<int>('images'),
          books: row.read<int>('books'),
          covers: row.read<int>('covers'),
          catalogs: row.read<int>('catalogs'),
        ),
      );

  Future<void> clearImages() async {
    _imageEpoch++;
    for (final request in _imageRequests.toList()) {
      request.cancel();
    }
    _images.clear();
    await db.delete(db.onlineCachedImages).go();
  }

  Future<void> clearBooks({int? editionId}) async {
    if (editionId == null) {
      _bookEpoch++;
    } else {
      _editionEpoch[editionId] = (_editionEpoch[editionId] ?? 0) + 1;
    }
    for (final entry in _downloads.entries.toList()) {
      if (editionId == null || entry.key == editionId) {
        for (final token in entry.value.toList()) {
          token.cancel();
        }
      }
    }
    await db.transaction(() async {
      final chapters = db.delete(db.onlineCachedChapters);
      final catalogs = db.delete(db.onlineCatalogs);
      if (editionId != null) {
        chapters.where((row) => row.editionId.equals(editionId));
        catalogs.where((row) => row.editionId.equals(editionId));
      }
      await chapters.go();
      await catalogs.go();
    });
  }

  Future<Uint8List> coverImage(OnlineSource source, String address) async {
    final implementation = engines[SourceEngineKind.of(source)];
    final split = implementation is LegadoEngine
        ? RegExp(r',\s*\{(?!\{)').firstMatch(address)
        : null;
    final path = split == null ? address : address.substring(0, split.start);
    final uri = publicSourceUri(
      Uri.parse(source.sourceUrl).resolve(path).toString(),
    );
    final url = split == null
        ? uri.toString()
        : '${uri.toString()}${address.substring(split.start)}';
    final key = (source.id, source.revision, url);
    final epoch = _imageEpoch;
    final saved =
        await (db.select(db.onlineCachedImages)..where(
              (row) =>
                  row.sourceId.equals(source.id) &
                  row.revision.equals(source.revision) &
                  row.url.equals(url),
            ))
            .getSingleOrNull();
    if (epoch != _imageEpoch) throw _cacheCleared;
    if (saved != null) return saved.bytes;
    final pending = _images[key];
    if (pending != null) return pending;
    final cancel = SearchCancellation();
    _imageRequests.add(cancel);
    final future = () async {
      _cacheWorkers.limit = (await sourceOptions()).cacheThreads;
      return _cacheWorkers.run(() async {
        cancel.check();
        final result = implementation is LegadoEngine
            ? await implementation.cover(source, url, cancel)
            : await importer.transport.request(
                SourceRequest(
                  uri,
                  source: source,
                  binary: true,
                  headers: {
                    'Accept': 'image/*',
                    if (Uri.tryParse(source.sourceUrl) case final base?
                        when base.hasAuthority)
                      'Referer': '${base.origin}/',
                  },
                ),
                cancel,
              );
        cancel.check();
        final bytes = Uint8List.fromList(result.bytes);
        // A login page / HTML error returned with HTTP 200 must never be cached as a cover.
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        try {
          final descriptor = await ui.ImageDescriptor.encoded(buffer);
          try {
            if (descriptor.width * descriptor.height > 50000000) {
              throw const FormatException(
                'Cover dimensions exceed the image limit',
              );
            }
          } finally {
            descriptor.dispose();
          }
        } finally {
          buffer.dispose();
        }
        await db.transaction(() async {
          cancel.check();
          if (epoch != _imageEpoch) throw _cacheCleared;
          await db
              .into(db.onlineCachedImages)
              .insertOnConflictUpdate(
                OnlineCachedImagesCompanion.insert(
                  sourceId: source.id,
                  revision: source.revision,
                  url: url,
                  bytes: bytes,
                ),
              );
        });
        return bytes;
      });
    }();
    _images[key] = future;
    try {
      return await future;
    } finally {
      _imageRequests.remove(cancel);
      if (identical(_images[key], future)) _images.remove(key);
    }
  }

  Future<String> backgroundChapter(
    OnlineEdition edition,
    OnlineSource source,
    List<SourceChapter> readable,
    int index,
    SearchCancellation cancel, {
    bool cachedOnly = false,
  }) async {
    if (cachedOnly) {
      final local = await _cachedContent(edition, source, readable[index].id);
      cancel.check();
      if (local == null) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Chapter prefetch is disabled',
        );
      }
      return local;
    }
    final epoch = _epoch(edition.id);
    _cacheWorkers.limit = (await sourceOptions()).cacheThreads;
    return _cacheWorkers.run(() {
      cancel.check();
      if (_epoch(edition.id) != epoch) throw _cacheCleared;
      return chapter(edition, source, readable, index, cancel, prefetch: true);
    });
  }

  /// Download missing accessible chapters. A retry resumes from persisted rows.
  Future<void> downloadBook(
    int editionId,
    SearchCancellation cancel,
    void Function(DownloadProgress) onProgress,
  ) async {
    final jobs = _downloads.putIfAbsent(editionId, () => {});
    jobs.add(cancel);
    try {
      final edition = await editionById(editionId);
      if (editionBook(edition).mediaKind != SourceMediaKind.text) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Only text editions support this offline download',
        );
      }
      final source = await sourceById(edition.sourceId);
      cancel.check();
      final catalogRows = await catalog(edition, source, cancel);
      final readable = catalogRows.where((chapter) => !chapter.volume).toList();
      final cached = await cachedChapters(edition, source);
      final free = readable.indexed.where((row) => !row.$2.locked);
      final todo = free.where((row) => !cached.contains(row.$2.id)).iterator;
      final total = free.length;
      var completed = free.where((row) => cached.contains(row.$2.id)).length;
      onProgress((completed: completed, total: total));
      final options = await sourceOptions();
      Object? failure;
      var skipped = 0;
      Future<void> worker() async {
        while (!cancel.cancelled && failure == null && todo.moveNext()) {
          final index = todo.current.$1;
          try {
            await backgroundChapter(edition, source, readable, index, cancel);
          } on SourceException catch (error) {
            if (error.kind == SourceErrorKind.invalid ||
                error.kind == SourceErrorKind.locked) {
              skipped++;
              continue;
            }
            failure ??= error;
            return;
          } catch (error) {
            failure ??= error;
            return;
          }
          if (!cancel.cancelled) {
            onProgress((completed: ++completed, total: total));
          }
        }
      }

      await Future.wait(List.generate(options.cacheThreads, (_) => worker()));
      cancel.check();
      if (failure case final error?) throw error;
      if (skipped > 0) {
        throw DownloadPartialFailure(
          completed: completed,
          total: total,
          failed: skipped,
        );
      }
    } finally {
      jobs.remove(cancel);
      if (jobs.isEmpty) _downloads.remove(editionId);
    }
  }
}

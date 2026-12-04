part of 'online_library.dart';

/// In-memory manifest tied to the exact source version used to resolve it.
class OnlineComicChapter {
  const OnlineComicChapter._(this._source, this._manifest);

  final OnlineSource _source;
  final SourceComicChapter _manifest;

  int get pageCount => _manifest.pages.length;
}

extension OnlineComicLibrary on OnlineLibrary {
  Future<OnlineComicChapter> loadComicChapter(
    OnlineEdition edition,
    OnlineSource source,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  ) async {
    if (edition.sourceId != source.id) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'The edition does not belong to this source',
      );
    }
    return _withAutomatic(source, cancel, (fresh, request) async {
      _requireCurrentMediaSource(fresh, source);
      final implementation = engine(fresh);
      if (implementation is! SourceComicEngine) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'This source engine cannot read comics',
        );
      }
      final manifest = await (implementation as SourceComicEngine).comicChapter(
        fresh,
        editionBook(edition),
        chapter,
        next,
        request,
      );
      request.check();
      return OnlineComicChapter._(fresh, manifest);
    });
  }

  Future<Uint8List> loadComicPage(
    OnlineComicChapter chapter,
    int page,
    SearchCancellation cancel,
  ) async {
    RangeError.checkValidIndex(page, chapter._manifest.pages, 'page');
    final owner = chapter._source;
    final target = chapter._manifest.pages[page];
    return _withAutomatic(owner, cancel, (fresh, request) async {
      _requireCurrentMediaSource(fresh, owner);
      final origin = Uri.tryParse(fresh.sourceUrl);
      // Cross-origin CDNs are anonymous. Even first-party redirects must
      // stay on the authenticated source site to protect source credentials.
      final firstParty =
          origin != null &&
          origin.hasAuthority &&
          origin.isScheme('https') &&
          target.origin == origin.origin;
      final response = await importer.transport.request(
        SourceRequest(
          target,
          binary: true,
          source: firstParty ? fresh : null,
          allowedOrigin: firstParty ? origin : null,
          headers: {
            'Accept': 'image/*',
            if (firstParty) 'Referer': '${origin.origin}/',
          },
        ),
        request,
      );
      request.check();
      if (response.bytes.isEmpty || response.bytes.length > 6 * 1024 * 1024) {
        throw const SourceException(
          SourceErrorKind.invalid,
          'Comic image is empty or exceeds its size limit',
        );
      }
      final bytes = Uint8List.fromList(response.bytes);
      try {
        final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
        try {
          final descriptor = await ui.ImageDescriptor.encoded(buffer);
          try {
            if (descriptor.width * descriptor.height > 40000000) {
              throw const FormatException('Image dimensions exceed limit');
            }
          } finally {
            descriptor.dispose();
          }
        } finally {
          buffer.dispose();
        }
      } catch (_) {
        request.check();
        throw const SourceException(
          SourceErrorKind.invalid,
          'The source response is not a supported comic image',
        );
      }
      request.check();
      return bytes;
    });
  }

  void _requireCurrentMediaSource(OnlineSource fresh, OnlineSource original) {
    if (fresh.revision != original.revision) {
      throw const SourceException(
        SourceErrorKind.cancelled,
        'Source definition changed; reload the comic chapter',
      );
    }
  }
}

extension OnlineMediaProgressLibrary on OnlineLibrary {
  Future<OnlineMediaPosition?> mediaPosition(
    OnlineEdition edition,
    SourceMediaKind kind,
  ) =>
      (db.select(db.onlineMediaPositions)..where(
            (row) =>
                row.editionId.equals(edition.id) & row.kind.equals(kind.name),
          ))
          .getSingleOrNull();

  Future<void> saveMediaPosition(
    OnlineEdition edition,
    SourceMediaKind kind,
    String chapterId,
    int position,
  ) async {
    if (!const {
          SourceMediaKind.comic,
          SourceMediaKind.audio,
          SourceMediaKind.video,
        }.contains(kind) ||
        editionBook(edition).mediaKind != kind ||
        chapterId.isEmpty ||
        position < 0) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Invalid media reading position',
      );
    }
    await db
        .into(db.onlineMediaPositions)
        .insertOnConflictUpdate(
          OnlineMediaPositionsCompanion.insert(
            editionId: edition.id,
            kind: kind.name,
            chapterId: chapterId,
            position: position,
          ),
        );
  }
}

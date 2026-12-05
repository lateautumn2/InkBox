part of 'online_library.dart';

extension OnlinePlaybackLibrary on OnlineLibrary {
  Future<SourcePlaybackResource> resolvePlaybackChapter(
    OnlineEdition edition,
    OnlineSource source,
    SourceChapter chapter,
    SearchCancellation cancel,
  ) async {
    if (edition.sourceId != source.id) {
      throw const SourceException(
        SourceErrorKind.invalid,
        'The edition does not belong to this source',
      );
    }
    return _withAutomatic(source, cancel, (fresh, operation) async {
      if (fresh.revision != source.revision) {
        throw const SourceException(
          SourceErrorKind.cancelled,
          'Source definition changed; reload the episode',
        );
      }
      final implementation = engine(fresh);
      if (implementation is! SourcePlaybackEngine) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'This source cannot resolve media',
        );
      }
      final resource = await (implementation as SourcePlaybackEngine)
          .playbackChapter(fresh, editionBook(edition), chapter, operation);
      operation.check();
      return resource;
    });
  }
}

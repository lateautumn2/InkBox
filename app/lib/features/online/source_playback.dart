import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_transport.dart';

/// Resolves a chapter into a direct media resource, without fetching or
/// authorizing it. A consumer must still use the guarded source transport.
abstract interface class SourcePlaybackEngine {
  Future<SourcePlaybackResource> playbackChapter(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SearchCancellation cancel,
  );
}

enum SourcePlaybackFormat {
  mp3('mp3'),
  m4a('m4a'),
  aac('aac'),
  mp4('mp4'),
  webm('webm');

  const SourcePlaybackFormat(this.extension);
  final String extension;
}

/// Only direct files supported by the initial playback implementation.
/// The URL can carry an expiring query string; do not persist or log it.
class SourcePlaybackResource {
  const SourcePlaybackResource._(this.uri, this.kind, this.format);

  final Uri uri;
  final SourceMediaKind kind;
  final SourcePlaybackFormat format;

  static SourcePlaybackResource parse(
    String content, {
    required Uri base,
    required SourceMediaKind kind,
  }) {
    if (kind != SourceMediaKind.audio && kind != SourceMediaKind.video) {
      throw _unsupported;
    }
    if (content.length > 128 * 1024) throw _invalid;
    final raw = content.trim();
    final body = raw.startsWith('@html:') ? raw.substring(6).trim() : raw;
    if (!body.startsWith('<')) {
      return _direct(body, base, kind);
    }
    final tag = kind == SourceMediaKind.audio ? 'audio' : 'video';
    final fragment = html.parseFragment(body);
    SourceException? failure;
    for (final node in fragment.querySelectorAll(tag)) {
      final candidates = [
        node.attributes['src'],
        for (final child in node.children)
          if (child.localName == 'source') child.attributes['src'],
      ];
      for (final candidate in candidates.nonNulls) {
        try {
          return _direct(candidate.trim(), base, kind);
        } on SourceException catch (error) {
          failure = error;
        }
      }
    }
    throw failure ?? _unsupported;
  }

  static SourcePlaybackResource _direct(
    String input,
    Uri base,
    SourceMediaKind kind,
  ) {
    if (input.isEmpty || input.length > 8192) throw _invalid;
    if (RegExp(r',\s*\{').hasMatch(input)) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Source-specific media request options are not supported yet',
      );
    }
    if (RegExp(r'\s|[<>{}"\\]').hasMatch(input)) throw _invalid;
    final relative = Uri.tryParse(input);
    if (relative == null ||
        (!relative.hasAuthority && relative.path.isEmpty) ||
        (relative.hasScheme && !relative.hasAuthority)) {
      throw _invalid;
    }
    final uri = publicSourceUri(base.resolveUri(relative).toString());
    final path = uri.path.toLowerCase();
    final format = switch (kind) {
      SourceMediaKind.audio when path.endsWith('.mp3') =>
        SourcePlaybackFormat.mp3,
      SourceMediaKind.audio when path.endsWith('.m4a') =>
        SourcePlaybackFormat.m4a,
      SourceMediaKind.audio when path.endsWith('.aac') =>
        SourcePlaybackFormat.aac,
      SourceMediaKind.video when path.endsWith('.mp4') =>
        SourcePlaybackFormat.mp4,
      SourceMediaKind.video when path.endsWith('.webm') =>
        SourcePlaybackFormat.webm,
      _ => throw _unsupported,
    };
    return SourcePlaybackResource._(uri, kind, format);
  }

  static const _invalid = SourceException(
    SourceErrorKind.invalid,
    'Invalid direct media URL',
  );
  static const _unsupported = SourceException(
    SourceErrorKind.unsupported,
    'The chapter does not provide a supported direct media file',
  );
}

void requirePlaybackChapter(SourceBook book, SourceChapter chapter) {
  if (book.mediaKind != SourceMediaKind.audio &&
      book.mediaKind != SourceMediaKind.video) {
    throw const SourceException(
      SourceErrorKind.unsupported,
      'The work is not audio or video',
    );
  }
  if (chapter.locked) {
    throw const SourceException(
      SourceErrorKind.locked,
      'This chapter requires access from the source',
    );
  }
  if (chapter.volume || chapter.id.trim().isEmpty) {
    throw const SourceException(
      SourceErrorKind.invalid,
      'The media chapter has no content address',
    );
  }
}

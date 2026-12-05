import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import 'source_engine.dart';
import 'source_playback.dart';
import 'source_transport.dart';

/// Owns a single file in the app's private, disposable cache.
class OnlineMediaFile {
  const OnlineMediaFile._(this.file);
  final File file;

  Future<void> dispose() async {
    try {
      if (await file.exists()) await file.delete();
      await file.parent.delete();
    } on FileSystemException {
      // The OS may already have reclaimed the cache.
    }
  }
}

class OnlineMediaDownloader {
  OnlineMediaDownloader({
    PublicSourceTransport? transport,
    Future<Directory> Function()? cacheDirectory,
  }) : _transport = transport ?? PublicSourceTransport(),
       _cacheDirectory = cacheDirectory ?? getTemporaryDirectory;

  final PublicSourceTransport _transport;
  final Future<Directory> Function() _cacheDirectory;

  Future<OnlineMediaFile> load(
    SourcePlaybackResource resource,
    SearchCancellation cancel, {
    void Function(int bytes, int? total)? onProgress,
  }) async {
    cancel.check();
    final cache = await _cacheDirectory();
    final scratch = await cache.createTemp('inkbox-media-');
    final media = OnlineMediaFile._(
      File(
        '${scratch.path}${Platform.pathSeparator}chapter.${resource.format.extension}',
      ),
    );
    try {
      cancel.check();
      await _transport.readAnonymousMedia(resource.uri, cancel, (
        response,
        request,
      ) async {
        if (response.statusCode != HttpStatus.ok) {
          throw const SourceException(
            SourceErrorKind.network,
            'Incomplete media response',
          );
        }
        final expected = response.contentLength;
        final type = response.headers.contentType?.mimeType;
        final handle = await media.file.open(mode: FileMode.write);
        try {
          await copyOnlineMedia(
            response.timeout(const Duration(seconds: 18)),
            format: resource.format,
            contentType: type,
            contentLength: expected < 0 ? null : expected,
            cancel: request,
            write: (bytes) async {
              try {
                await handle.writeFrom(bytes);
              } on FileSystemException {
                throw const SourceException(
                  SourceErrorKind.invalid,
                  'Unable to save the temporary media file',
                );
              }
            },
            onProgress: onProgress,
          );
        } finally {
          await handle.close();
        }
      });
      cancel.check();
      return media;
    } on SourceVerificationRequired {
      await media.dispose();
      throw const SourceException(
        SourceErrorKind.unsupported,
        'This media URL requires a browser session; use a public or signed direct URL',
      );
    } catch (_) {
      await media.dispose();
      rethrow;
    }
  }
}

/// Validates a short prefix before writing and then copies with backpressure.
Future<void> copyOnlineMedia(
  Stream<List<int>> body, {
  required SourcePlaybackFormat format,
  required String? contentType,
  required int? contentLength,
  required SearchCancellation cancel,
  required Future<void> Function(List<int>) write,
  void Function(int bytes, int? total)? onProgress,
  int? byteLimit,
}) async {
  final isVideo =
      format == SourcePlaybackFormat.mp4 || format == SourcePlaybackFormat.webm;
  final limit = byteLimit ?? (isVideo ? 160 : 64) * 1024 * 1024;
  final type = contentType?.split(';').first.trim().toLowerCase();
  if (type != null &&
      type != 'application/octet-stream' &&
      type != 'binary/octet-stream' &&
      !type.startsWith(isVideo ? 'video/' : 'audio/')) {
    throw _invalidMedia;
  }
  if (contentLength != null && contentLength > limit) throw _largeMedia;
  const probeSize = 12;
  final probe = BytesBuilder(copy: false);
  var bytes = 0;
  var valid = false;
  await for (final chunk in body) {
    cancel.check();
    bytes += chunk.length;
    if (bytes > limit) throw _largeMedia;
    if (!valid) {
      final count = (probeSize - probe.length).clamp(0, chunk.length);
      probe.add(chunk.sublist(0, count));
      if (probe.length < probeSize) continue;
      final prefix = probe.takeBytes();
      if (!_matches(prefix, format)) throw _invalidMedia;
      await write(prefix);
      if (count < chunk.length) await write(chunk.sublist(count));
      valid = true;
    } else {
      await write(chunk);
    }
    cancel.check();
    onProgress?.call(bytes, contentLength);
  }
  cancel.check();
  if (!valid || (contentLength != null && bytes != contentLength)) {
    throw _invalidMedia;
  }
}

bool _matches(List<int> prefix, SourcePlaybackFormat format) {
  bool at(int offset, List<int> signature) {
    for (var i = 0; i < signature.length; i++) {
      if (prefix[offset + i] != signature[i]) return false;
    }
    return true;
  }

  final id3 = at(0, const [0x49, 0x44, 0x33]);
  final adts = prefix[0] == 0xff && (prefix[1] & 0xf6) == 0xf0;
  return switch (format) {
    SourcePlaybackFormat.mp3 =>
      id3 ||
          (prefix[0] == 0xff &&
              (prefix[1] & 0xe6) != 0xe0 &&
              (prefix[1] & 0xe0) == 0xe0 &&
              (prefix[1] & 0x18) != 0x08 &&
              (prefix[2] & 0xf0) != 0xf0 &&
              (prefix[2] & 0x0c) != 0x0c),
    SourcePlaybackFormat.aac => id3 || adts,
    SourcePlaybackFormat.m4a ||
    SourcePlaybackFormat.mp4 => at(4, const [0x66, 0x74, 0x79, 0x70]),
    SourcePlaybackFormat.webm => at(0, const [0x1a, 0x45, 0xdf, 0xa3]),
  };
}

const _invalidMedia = SourceException(
  SourceErrorKind.invalid,
  'The source did not return a supported audio or video file',
);
const _largeMedia = SourceException(
  SourceErrorKind.unsupported,
  'This chapter exceeds the media download limit',
);

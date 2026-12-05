import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/features/online/online_media_file.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_playback.dart';
import 'package:inkbox/features/online/source_transport.dart';

void main() {
  final mp4 = <int>[
    0,
    0,
    0,
    20,
    ...ascii.encode('ftypisom'),
    0,
    0,
    0,
    0,
    1,
    2,
    3,
    4,
  ];
  final mp3 = <int>[0xff, 0xfb, 0x90, 0x64, ...List.filled(12, 0)];

  test(
    'guarded downloads refuse non-public destinations and remove scratch files',
    () async {
      final root = await Directory.systemTemp.createTemp('inkbox-media-test-');
      addTearDown(() => root.delete(recursive: true));
      final downloader = OnlineMediaDownloader(
        cacheDirectory: () async => root,
        transport: PublicSourceTransport(
          lookup: (_) async => [InternetAddress.loopbackIPv4],
        ),
      );
      final resource = SourcePlaybackResource.parse(
        '/episode.mp4',
        base: Uri.https('example.org'),
        kind: SourceMediaKind.video,
      );
      await expectLater(
        downloader.load(resource, SearchCancellation()),
        throwsA(isA<NonPublicSourceAddress>()),
      );
      expect(await root.list().toList(), isEmpty);
    },
  );

  test('copies a fragmented MP4 probe without losing bytes', () async {
    final written = <int>[];
    final updates = <int>[];
    await copyOnlineMedia(
      Stream.fromIterable([
        mp4.sublist(0, 5),
        mp4.sublist(5, 9),
        mp4.sublist(9),
      ]),
      format: SourcePlaybackFormat.mp4,
      contentType: 'video/mp4',
      contentLength: mp4.length,
      cancel: SearchCancellation(),
      write: (bytes) async => written.addAll(bytes),
      onProgress: (bytes, total) {
        expect(total, mp4.length);
        updates.add(bytes);
      },
    );
    expect(written, mp4);
    expect(updates.last, mp4.length);
  });

  test('accepts MPEG audio bytes from a generic binary CDN response', () async {
    final written = <int>[];
    await copyOnlineMedia(
      Stream.value(mp3),
      format: SourcePlaybackFormat.mp3,
      contentType: 'application/octet-stream',
      contentLength: null,
      cancel: SearchCancellation(),
      write: (bytes) async => written.addAll(bytes),
    );
    expect(written, mp3);
  });

  test(
    'rejects signup HTML both with and without a declared MIME type',
    () async {
      for (final type in ['text/html', 'video/mp4', null]) {
        final written = <int>[];
        await expectLater(
          copyOnlineMedia(
            Stream.value(utf8.encode('<!doctype html><p>Log in</p>')),
            format: SourcePlaybackFormat.mp4,
            contentType: type,
            contentLength: null,
            cancel: SearchCancellation(),
            write: (bytes) async => written.addAll(bytes),
          ),
          throwsA(isA<SourceException>()),
        );
        expect(written, isEmpty);
      }
    },
  );

  test(
    'checks declared and actual size, including chunked responses',
    () async {
      for (final declared in [40, null]) {
        await expectLater(
          copyOnlineMedia(
            Stream.fromIterable([
              mp4,
              [1, 2, 3],
            ]),
            format: SourcePlaybackFormat.mp4,
            contentType: 'video/mp4',
            contentLength: declared,
            cancel: SearchCancellation(),
            byteLimit: mp4.length,
            write: (_) async {},
          ),
          throwsA(isA<SourceException>()),
        );
      }
    },
  );

  test('rejects a truncated body despite a valid media header', () async {
    await expectLater(
      copyOnlineMedia(
        Stream.value(mp4),
        format: SourcePlaybackFormat.mp4,
        contentType: 'video/mp4',
        contentLength: mp4.length + 1,
        cancel: SearchCancellation(),
        write: (_) async {},
      ),
      throwsA(isA<SourceException>()),
    );
  });

  test('cancelling stops copying subsequent chunks', () async {
    final cancel = SearchCancellation();
    final written = <int>[];
    await expectLater(
      copyOnlineMedia(
        Stream.fromIterable([
          mp4,
          [1, 2, 3],
        ]),
        format: SourcePlaybackFormat.mp4,
        contentType: 'video/mp4',
        contentLength: null,
        cancel: cancel,
        write: (bytes) async => written.addAll(bytes),
        onProgress: (_, _) => cancel.cancel(),
      ),
      throwsA(
        isA<SourceException>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect(written, mp4);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:inkbox/data/db/app_database.dart';
import 'package:inkbox/features/online/legado_engine.dart';
import 'package:inkbox/features/online/qingyue_engine.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_playback.dart';
import 'package:inkbox/features/online/source_script.dart';
import 'package:inkbox/features/online/source_transport.dart';

class _PlaybackTransport implements SourceTransport {
  final requests = <Uri>[];

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    cancel.check();
    requests.add(request.uri);
    return SourceResponse(
      Uri.parse('https://source.example/redirected/chapter'),
      '<main><a href="tracks/episode.MP3?sig=test">Listen</a></main>',
    );
  }
}

class _Runtime implements SourceScriptRuntime {
  String? expression;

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
    this.expression = expression;
    return '<video><source src="//cdn.example/episode.mp4"></video>';
  }
}

OnlineSource _source(String engine, {bool rule = true}) => OnlineSource(
  id: 7,
  engine: engine,
  identity: 'https://source.example',
  name: 'Fixture',
  sourceUrl: 'https://source.example',
  sourceGroup: '',
  original: jsonEncode({
    'bookSourceType': 1,
    if (rule) 'ruleContent': {'content': '@css:main a@href'},
  }),
  sourceHtml: '<script>function content() { return ""; }</script>',
  revision: 1,
  enabled: true,
  discoverEnabled: true,
  searchable: false,
  discoverable: false,
);

const _audio = SourceBook(
  7,
  '/book/audio',
  'Audio',
  mediaKind: SourceMediaKind.audio,
);
const _video = SourceBook(
  7,
  '/book/video',
  'Video',
  mediaKind: SourceMediaKind.video,
);

void main() {
  final base = Uri.parse('https://source.example/chapter/index');

  test('direct files resolve against the chapter and keep signed queries', () {
    final resource = SourcePlaybackResource.parse(
      '../media/Episode.M4A?token=short%2Blived#start',
      base: base,
      kind: SourceMediaKind.audio,
    );
    expect(resource.format, SourcePlaybackFormat.m4a);
    expect(resource.kind, SourceMediaKind.audio);
    expect(
      resource.uri.toString(),
      'https://source.example/media/Episode.M4A?token=short%2Blived',
    );
  });

  test('only the declared media element is read and HTML is never run', () {
    final resource = SourcePlaybackResource.parse(
      '@html:<base href="https://elsewhere.example/">'
      '<audio src="/audio.mp3"></audio><video onload="ignored()">'
      '<source src="stream.m3u8"><source src="film.webm"></video>',
      base: base,
      kind: SourceMediaKind.video,
    );
    expect(resource.uri.toString(), 'https://source.example/chapter/film.webm');
    expect(resource.format, SourcePlaybackFormat.webm);
  });

  test(
    'rejects pages, streaming manifests, credentials and unsupported formats',
    () {
      for (final value in [
        '/watch.html?url=film.mp4',
        '/stream.m3u8',
        '/stream.mpd',
        '/wrong-kind.mp3',
        'file:///tmp/movie.mp4',
        'https://user:secret@source.example/video.mp4',
        'http://localhost/movie.mp4',
        '/video.mp4,{"headers":{"Referer":"x"}}',
        '<iframe src="/movie.mp4"></iframe>',
        '{"url":"/movie.mp4"}',
      ]) {
        expect(
          () => SourcePlaybackResource.parse(
            value,
            base: base,
            kind: SourceMediaKind.video,
          ),
          throwsA(isA<SourceException>()),
          reason: value,
        );
      }
    },
  );

  test(
    'Reading R uses the resource rule and the redirected chapter URL',
    () async {
      final transport = _PlaybackTransport();
      final engine = LegadoEngine(transport, _Runtime());
      final media = await engine.playbackChapter(
        _source('legado'),
        _audio,
        const SourceChapter('/chapter/one', 'One', 0),
        SearchCancellation(),
      );
      expect(transport.requests.single.path, '/chapter/one');
      expect(
        media.uri.toString(),
        'https://source.example/redirected/tracks/episode.MP3?sig=test',
      );

      final direct = await engine.playbackChapter(
        _source('legado', rule: false),
        _audio,
        const SourceChapter('/media/two.mp3', 'Two', 1),
        SearchCancellation(),
      );
      expect(direct.uri.path, '/media/two.mp3');
      expect(transport.requests.length, 1);
    },
  );

  test(
    'Qingyue passes its chapter arguments and does not fetch the CDN',
    () async {
      final transport = _PlaybackTransport();
      final runtime = _Runtime();
      final engine = QingyueEngine(runtime, QingyueBridge(transport));
      final media = await engine.playbackChapter(
        _source('qingyue'),
        _video,
        const SourceChapter('episode-1', 'One', 1),
        SearchCancellation(),
      );
      expect(
        runtime.expression,
        contains('content(...["episode-1","/book/video",1])'),
      );
      expect(media.uri.toString(), 'https://cdn.example/episode.mp4');
      expect(transport.requests, isEmpty);

      await expectLater(
        engine.playbackChapter(
          _source('qingyue'),
          _video,
          const SourceChapter('episode-2', 'Locked', 2, locked: true),
          SearchCancellation(),
        ),
        throwsA(
          isA<SourceException>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.locked,
          ),
        ),
      );
    },
  );
}

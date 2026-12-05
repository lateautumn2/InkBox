// Run from app/: flutter run -d <android-device> -t tool/online_playback_smoke.dart
// Uses MDN's public CC0 media examples; no external source account is needed.
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import 'package:inkbox/features/online/online_media_file.dart';
import 'package:inkbox/features/online/source_engine.dart';
import 'package:inkbox/features/online/source_playback.dart';

void main() => runApp(
  const MaterialApp(
    home: Scaffold(body: Center(child: _Smoke())),
  ),
);

class _Smoke extends StatefulWidget {
  const _Smoke();
  @override
  State<_Smoke> createState() => _SmokeState();
}

class _SmokeState extends State<_Smoke> {
  final _cancel = SearchCancellation();
  String _status = 'Testing InkBox direct media playback…';
  VideoPlayerController? _video;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void dispose() {
    _cancel.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    final base = Uri.https('interactive-examples.mdn.mozilla.net');
    final downloader = OnlineMediaDownloader();
    const offline = bool.fromEnvironment('INKBOX_SMOKE_OFFLINE');
    final cache = await getTemporaryDirectory();
    try {
      for (final (kind, path) in [
        (SourceMediaKind.audio, '/media/cc0-audio/t-rex-roar.mp3'),
        (SourceMediaKind.video, '/media/cc0-videos/flower.mp4'),
      ]) {
        final resource = SourcePlaybackResource.parse(
          path,
          base: base,
          kind: kind,
        );
        final media = offline ? null : await downloader.load(resource, _cancel);
        final file =
            media?.file ??
            File('${cache.path}/inkbox-smoke.${resource.format.extension}');
        final controller = VideoPlayerController.file(file);
        try {
          await controller.initialize().timeout(const Duration(seconds: 20));
          final value = controller.value;
          if (value.duration <= const Duration(milliseconds: 700) ||
              (kind == SourceMediaKind.video && value.size.isEmpty)) {
            throw StateError('Player did not report usable metadata');
          }
          if (mounted && kind == SourceMediaKind.video) {
            setState(() => _video = controller);
          }
          await controller.seekTo(const Duration(milliseconds: 300));
          await controller.play();
          await Future<void>.delayed(const Duration(milliseconds: 400));
          await controller.pause();
          final position = (await controller.position)?.inMilliseconds ?? 0;
          if (controller.value.hasError || position <= 300) {
            throw StateError('Player did not advance after seeking');
          }
          debugPrint(
            'INKBOX_MEDIA_SMOKE PASS ${kind.name} durationMs=${value.duration.inMilliseconds} positionMs=$position',
          );
        } finally {
          if (mounted) setState(() => _video = null);
          await controller.dispose();
          await media?.dispose();
        }
        if (!offline && await file.exists()) {
          throw StateError('Temporary media was not removed');
        }
      }
      if (mounted) setState(() => _status = 'Smoke test passed');
      debugPrint(
        'INKBOX_MEDIA_SMOKE PASS all ${offline ? 'offline' : 'online'}',
      );
    } catch (error) {
      if (mounted) setState(() => _status = 'Smoke test failed');
      debugPrint('INKBOX_MEDIA_SMOKE FAIL $error');
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(_status),
      if (_video case final player?)
        SizedBox(
          width: 240,
          child: AspectRatio(
            aspectRatio: player.value.aspectRatio,
            child: VideoPlayer(player),
          ),
        ),
    ],
  );
}

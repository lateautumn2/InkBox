import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

import '../../core/l10n/l10n_helpers.dart';
import '../../data/db/app_database.dart';
import 'online_library.dart';
import 'online_media_file.dart';
import 'source_engine.dart';
import 'source_site_actions.dart';

bool get supportsOnlinePlayback =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

bool isPlaybackKind(SourceMediaKind kind) =>
    kind == SourceMediaKind.audio || kind == SourceMediaKind.video;

typedef _Playback = ({
  OnlineEdition edition,
  SourceMediaKind kind,
  List<SourceChapter> chapters,
  int index,
  VideoPlayerController controller,
  OnlineMediaFile media,
});

class OnlinePlaybackReaderPage extends ConsumerStatefulWidget {
  const OnlinePlaybackReaderPage({super.key, required this.workId});
  final int workId;

  @override
  ConsumerState<OnlinePlaybackReaderPage> createState() =>
      _OnlinePlaybackReaderPageState();
}

class _OnlinePlaybackReaderPageState
    extends ConsumerState<OnlinePlaybackReaderPage> {
  late final OnlineLibrary _library = ref.read(onlineLibraryProvider);
  final _downloader = OnlineMediaDownloader();
  SearchCancellation? _operation;
  Future<void> _writes = Future.value();
  _Playback? _playback;
  String? _selection;
  List<SourceChapter> _chapters = const [];
  Object? _error;
  double? _progress;
  double? _seeking;
  int? _saved;

  @override
  void initState() {
    super.initState();
    if (supportsOnlinePlayback) unawaited(_load());
  }

  @override
  void dispose() {
    _operation?.cancel();
    final previous = _playback;
    _playback = null;
    if (previous != null) {
      _save(previous, force: true);
      unawaited(_release(previous.controller, previous.media));
    }
    super.dispose();
  }

  Future<void> _release(
    VideoPlayerController? controller,
    OnlineMediaFile? media,
  ) async {
    try {
      await controller?.dispose();
    } catch (_) {
      // The native player can already have been released after an error.
    } finally {
      await media?.dispose();
    }
  }

  Future<void> _load([String? selected]) async {
    _operation?.cancel();
    final cancel = _operation = SearchCancellation();
    final previous = _playback;
    if (previous != null) _save(previous, force: true);
    setState(() {
      _selection = selected;
      _playback = null;
      _error = null;
      _progress = null;
      _seeking = null;
      _saved = null;
    });
    OnlineSource? source;
    OnlineMediaFile? media;
    VideoPlayerController? controller;
    try {
      await _release(previous?.controller, previous?.media);
      await _writes;
      cancel.check();
      final work = await _library.workById(widget.workId);
      final edition = await _library.editionById(work.currentEdition!);
      final kind = _library.editionBook(edition).mediaKind;
      if (!isPlaybackKind(kind)) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Not a playable work',
        );
      }
      source = await _library.sourceById(edition.sourceId);
      final catalog = await _library.catalog(edition, source, cancel);
      final chapters = catalog.where((chapter) => !chapter.volume).toList();
      final saved = await _library.mediaPosition(edition, kind);
      final target = selected ?? saved?.chapterId;
      final found = chapters.indexWhere(
        (entry) => entry.id == target && !entry.locked,
      );
      final index = found >= 0
          ? found
          : chapters.indexWhere((entry) => !entry.locked);
      if (index < 0) {
        throw const SourceException(
          SourceErrorKind.locked,
          'No unlocked episodes',
        );
      }
      final chapter = chapters[index];
      cancel.check();
      setState(() {
        _chapters = chapters;
        _selection = chapter.id;
      });
      final resource = await _library.resolvePlaybackChapter(
        edition,
        source,
        chapter,
        cancel,
      );
      media = await _downloader.load(
        resource,
        cancel,
        onProgress: (bytes, total) {
          if (mounted && !cancel.cancelled && total != null && total > 0) {
            final value = (bytes / total).clamp(0.0, 1.0);
            if (_progress == null || value - _progress! >= .02) {
              setState(() => _progress = value);
            }
          }
        },
      );
      cancel.check();
      final player = controller = VideoPlayerController.file(media.file);
      await player.initialize().timeout(const Duration(seconds: 15));
      cancel.check();
      final resume = saved?.chapterId == chapter.id ? saved!.position : 0;
      final end = player.value.duration.inMilliseconds;
      if (resume > 0 && resume < end) {
        await player.seekTo(Duration(milliseconds: resume));
      }
      cancel.check();
      if (!mounted) return;
      final playback = (
        edition: edition,
        kind: kind,
        chapters: chapters,
        index: index,
        controller: player,
        media: media,
      );
      player.addListener(() {
        if (identical(_playback?.controller, playback.controller)) {
          _save(playback);
        }
      });
      setState(() => _playback = playback);
      media = null;
      controller = null;
    } catch (error) {
      if (!mounted || cancel.cancelled) return;
      setState(() => _error = error);
      final owner = source;
      if (owner != null && error is SourceVerificationRequired) {
        unawaited(
          showSourceVerificationDialog(
            context,
            source: owner,
            verification: error,
            retry: () => unawaited(_load(_selection)),
          ),
        );
      }
    } finally {
      await _release(controller, media);
    }
  }

  void _save(_Playback playback, {bool force = false}) {
    final value = playback.controller.value;
    if (!value.isInitialized || value.hasError || _seeking != null) return;
    final position = value.position.inMilliseconds;
    if (!force &&
        (_saved == null
            ? position < 3000
            : (position - _saved!).abs() < 3000)) {
      return;
    }
    if (_saved == position) return;
    _saved = position;
    final chapter = playback.chapters[playback.index].id;
    _writes = _writes
        .then(
          (_) => _library.saveMediaPosition(
            playback.edition,
            playback.kind,
            chapter,
            position,
          ),
        )
        .catchError((Object error) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(localizeError(context.l10n, error))),
            );
          }
        });
  }

  Future<void> _catalog() async {
    final chapters = _chapters;
    final operation = _operation;
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => ListView.builder(
        itemCount: chapters.length,
        itemBuilder: (context, index) {
          final chapter = chapters[index];
          return ListTile(
            title: Text(chapter.title),
            subtitle: chapter.locked ? Text(context.l10n.onlineLocked) : null,
            enabled: !chapter.locked,
            selected: chapter.id == _selection,
            onTap: chapter.locked
                ? null
                : () => Navigator.pop(context, chapter.id),
          );
        },
      ),
    );
    if (mounted && selected != null && identical(_operation, operation)) {
      unawaited(_load(selected));
    }
  }

  Future<void> _handleControl(
    _Playback playback,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } catch (error) {
      if (mounted && identical(_playback?.controller, playback.controller)) {
        setState(() => _error = error);
      }
    }
  }

  String _time(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = _playback;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          playback == null
              ? l10n.onlinePlaybackTitle
              : playback.chapters[playback.index].title,
        ),
        actions: [
          if (_chapters.isNotEmpty)
            IconButton(
              tooltip: l10n.onlinePlaybackChapters,
              icon: const Icon(Icons.list_alt),
              onPressed: _catalog,
            ),
        ],
      ),
      body: SafeArea(
        child: !supportsOnlinePlayback
            ? Center(child: Text(l10n.onlinePlaybackAndroidOnly))
            : _error != null
            ? _failure()
            : playback == null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(value: _progress),
                      const SizedBox(height: 16),
                      Text(l10n.onlinePlaybackPreparing),
                    ],
                  ),
                ),
              )
            : ValueListenableBuilder<VideoPlayerValue>(
                valueListenable: playback.controller,
                builder: (context, value, _) =>
                    value.hasError ? _failure() : _controls(playback, value),
              ),
      ),
    );
  }

  Widget _failure() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error is SourceException
                ? localizeError(context.l10n, _error!)
                : context.l10n.onlinePlaybackFailed,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: () => _load(_selection),
            child: Text(context.l10n.retry),
          ),
        ],
      ),
    ),
  );

  Widget _controls(_Playback playback, VideoPlayerValue value) {
    final l10n = context.l10n;
    final controller = playback.controller;
    final max = value.duration.inMilliseconds.toDouble();
    final position = (_seeking ?? value.position.inMilliseconds.toDouble())
        .clamp(0.0, max);
    final next = playback.chapters
        .skip(playback.index + 1)
        .where((c) => !c.locked)
        .firstOrNull;
    final previous = playback.chapters
        .take(playback.index)
        .where((c) => !c.locked)
        .lastOrNull;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (playback.kind == SourceMediaKind.video)
                ColoredBox(
                  color: Colors.black,
                  child: AspectRatio(
                    aspectRatio: value.aspectRatio,
                    child: VideoPlayer(controller),
                  ),
                )
              else
                Icon(
                  Icons.headphones_rounded,
                  size: 72,
                  color: Theme.of(context).colorScheme.primary,
                ),
              const SizedBox(height: 16),
              Slider(
                value: position,
                max: max > 0 ? max : 1,
                semanticFormatterCallback: (value) =>
                    _time(Duration(milliseconds: value.round())),
                onChanged: max > 0
                    ? (value) => setState(() => _seeking = value)
                    : null,
                onChangeEnd: (value) => _handleControl(playback, () async {
                  await controller.seekTo(
                    Duration(milliseconds: value.round()),
                  );
                  if (!mounted ||
                      !identical(_playback?.controller, playback.controller)) {
                    return;
                  }
                  setState(() => _seeking = null);
                  _save(playback, force: true);
                }),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_time(Duration(milliseconds: position.round()))),
                  Text(_time(value.duration)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  IconButton(
                    tooltip: l10n.prevChapter,
                    onPressed: previous == null
                        ? null
                        : () => _load(previous.id),
                    icon: const Icon(Icons.skip_previous),
                  ),
                  const SizedBox(width: 12),
                  IconButton.filled(
                    tooltip: value.isPlaying
                        ? l10n.onlinePlaybackPause
                        : l10n.onlinePlaybackPlay,
                    onPressed: () => _handleControl(playback, () async {
                      if (value.isPlaying) {
                        await controller.pause();
                        if (identical(
                          _playback?.controller,
                          playback.controller,
                        )) {
                          _save(playback, force: true);
                        }
                      } else {
                        if (value.isCompleted) {
                          await controller.seekTo(Duration.zero);
                        }
                        await controller.play();
                      }
                    }),
                    icon: Icon(
                      value.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                    ),
                  ),
                  const SizedBox(width: 12),
                  IconButton(
                    tooltip: l10n.nextChapter,
                    onPressed: next == null ? null : () => _load(next.id),
                    icon: const Icon(Icons.skip_next),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/db/app_database.dart';
import 'online_library.dart';

class OnlineCachedCover extends ConsumerStatefulWidget {
  const OnlineCachedCover({
    super.key,
    required OnlineSource this.source,
    required this.url,
    required this.placeholder,
    this.fit = BoxFit.cover,
  }) : sourceId = null;

  const OnlineCachedCover.byId({
    super.key,
    required int this.sourceId,
    required this.url,
    required this.placeholder,
    this.fit = BoxFit.cover,
  }) : source = null;

  final OnlineSource? source;
  final int? sourceId;
  final String url;
  final Widget placeholder;
  final BoxFit fit;

  @override
  ConsumerState<OnlineCachedCover> createState() => _OnlineCachedCoverState();
}

class _OnlineCachedCoverState extends ConsumerState<OnlineCachedCover> {
  (OnlineLibrary, int, int, String)? _key;
  Future<Uint8List>? _image;

  @override
  Widget build(BuildContext context) {
    final address = widget.url.trim();
    if (address.isEmpty) return widget.placeholder;
    final source =
        widget.source ??
        ref
            .watch(onlineSourcesProvider)
            .asData
            ?.value
            .where((source) => source.id == widget.sourceId)
            .firstOrNull;
    if (source == null) return widget.placeholder;
    final library = ref.watch(onlineLibraryProvider);
    final key = (library, source.id, source.revision, address);
    if (key != _key) {
      _key = key;
      _image = library.coverImage(source, address);
    }
    return FutureBuilder<Uint8List>(
      key: ValueKey(key),
      future: _image,
      builder: (context, snapshot) {
        final bytes = snapshot.data;
        if (bytes == null) return widget.placeholder;
        return Image.memory(
          bytes,
          fit: widget.fit,
          width: double.infinity,
          height: double.infinity,
          cacheWidth: 360,
          errorBuilder: (_, _, _) => widget.placeholder,
        );
      },
    );
  }
}

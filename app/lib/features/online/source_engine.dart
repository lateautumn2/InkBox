import 'dart:async';

import '../../data/db/app_database.dart';

const sourcePageReplayContext = #inkboxSourcePageReplay;

enum SourceEngineKind {
  legado('Legado', '阅'),
  qingyue('轻悦时光', '轻');

  const SourceEngineKind(this.label, this.badge);
  final String label;
  final String badge;

  static SourceEngineKind of(OnlineSource source) =>
      values.byName(source.engine);
}

/// Format-specific media types, separate from the source's genre labels.
enum SourceMediaKind {
  text,
  audio,
  comic,
  file,
  video,
  unknown;

  // Reading R uses bookSourceType on the source, not on individual results.
  static SourceMediaKind legado(Object? value) => switch (sourceString(value)) {
    _ when value == null => text,
    '0' => text,
    '1' => audio,
    '2' => comic,
    '3' => file,
    '4' => video,
    _ => unknown,
  };

  // Qingyue reports type per title; type 4 denotes short-form video.
  static SourceMediaKind qingyue(Object? value) => switch (sourceString(value)) {
    _ when value == null => text,
    '0' => text,
    '1' => audio,
    '2' => comic,
    '4' => video,
    _ => unknown,
  };

  static SourceMediaKind stored(Object? value) {
    if (value == null) return text; // Editions written before M5.
    return values.where((kind) => kind.name == value).firstOrNull ?? unknown;
  }
}

enum SourceErrorKind {
  unsupported,
  invalid,
  network,
  timeout,
  verification,
  cancelled,
  locked,
}

class SourceException implements Exception {
  const SourceException(this.kind, this.message);
  final SourceErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

class SourceVerificationRequired extends SourceException {
  SourceVerificationRequired(
    this.uri, {
    this.method = 'GET',
    Uri? requestUri,
    this.headers = const <String, String>{},
  }) : requestUri = requestUri ?? uri,
       super(SourceErrorKind.verification, uri.host);

  final Uri uri;
  final Uri requestUri;
  final String method;
  final Map<String, String> headers;
  final Object? pageReplay = Zone.current[sourcePageReplayContext];
}

class SearchCancellation {
  bool _cancelled = false;
  final _listeners = <void Function()>{};
  bool get cancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final callback in _listeners.toList()) {
      callback();
    }
    _listeners.clear();
  }

  void check() {
    if (_cancelled) {
      throw const SourceException(
        SourceErrorKind.cancelled,
        'Request cancelled',
      );
    }
  }

  void Function() listen(void Function() callback) {
    check();
    _listeners.add(callback);
    return () => _listeners.remove(callback);
  }
}

typedef SourceMap = Map<String, dynamic>;

String sourceString(Object? value) => switch (value) {
  String s => s,
  num n => n.toString(),
  _ => '',
};

SourceMap sourceMap(Object? value) =>
    value is Map<String, dynamic> ? value : const {};

class SourceBook {
  const SourceBook(
    this.sourceId,
    this.nativeId,
    this.title, {
    this.author = '',
    this.tocUrl = '',
    this.intro = '',
    this.cover = '',
    this.latest = '',
    this.kind = '',
    this.mediaKind = SourceMediaKind.text,
  });

  factory SourceBook.fromJson(
    int sourceId,
    SourceMap json, {
    SourceMediaKind? mediaKind,
  }) => SourceBook(
    sourceId,
    sourceString(json['bookUrl']),
    sourceString(json['name']),
    author: sourceString(json['author']),
    tocUrl: sourceString(json['tocUrl']),
    intro: sourceString(json['intro']),
    cover: sourceString(json['coverUrl']),
    latest: sourceString(json['latestChapterTitle']),
    kind: sourceString(json['kind']),
    mediaKind: mediaKind ?? SourceMediaKind.stored(json['mediaKind']),
  );

  final int sourceId;
  final String nativeId, title, author, tocUrl, intro, cover, latest, kind;
  final SourceMediaKind mediaKind;

  SourceMap toJson() => {
    'bookUrl': nativeId,
    'name': title,
    'author': author,
    'tocUrl': tocUrl,
    'intro': intro,
    'coverUrl': cover,
    'latestChapterTitle': latest,
    'kind': kind,
    if (mediaKind != SourceMediaKind.text) 'mediaKind': mediaKind.name,
  };

  SourceBook withNativeId(String id) => SourceBook(
    sourceId,
    id,
    title,
    author: author,
    tocUrl: tocUrl,
    intro: intro,
    cover: cover,
    latest: latest,
    kind: kind,
    mediaKind: mediaKind,
  );
}

class SourceChapter {
  const SourceChapter(
    this.id,
    this.title,
    this.index, {
    this.volume = false,
    this.locked = false,
    this.tag = '',
  });

  factory SourceChapter.fromJson(SourceMap json, int fallbackIndex) =>
      SourceChapter(
        sourceString(json['chapterId']),
        sourceString(json['name']),
        int.tryParse(sourceString(json['index'])) ?? fallbackIndex,
        volume: json['isVolume'] == true,
        locked: json['isVip'] == true && json['isPay'] != true,
        tag: sourceString(json['tag']),
      );

  final String id, title, tag;
  final int index;
  final bool volume, locked;

  SourceMap toJson() => {
    'chapterId': id,
    'name': title,
    'index': index,
    'isVolume': volume,
    'isVip': locked,
    'isPay': false,
    'tag': tag,
  };
}

class SourceDiscovery {
  const SourceDiscovery(
    this.title,
    this.url, {
    this.type = 0,
    this.width = 0,
    this.raw = const {},
  });
  final String title, url;
  final int type, width;
  final SourceMap raw;

  bool get listsBooks =>
      type == 0 && url.isNotEmpty && sourceString(raw['js']).trim().isEmpty;
}

abstract class SourceEngine {
  Future<List<SourceBook>> search(
    OnlineSource source,
    String key,
    int page,
    SearchCancellation cancel,
  );
  Future<SourceBook> detail(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  );
  Future<List<SourceChapter>> toc(
    OnlineSource source,
    SourceBook book,
    SearchCancellation cancel,
  );
  Future<String> content(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  );
  Future<List<SourceDiscovery>> discoverEntries(
    OnlineSource source,
    SearchCancellation cancel,
  );
  Future<List<SourceBook>> discoverBooks(
    OnlineSource source,
    SourceDiscovery entry,
    int page,
    SearchCancellation cancel,
  );
}

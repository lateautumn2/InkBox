class ReaderTextSearchHit {
  const ReaderTextSearchHit({
    required this.chapter,
    required this.offset,
    required this.before,
    required this.match,
    required this.after,
  });

  final int chapter;
  final int offset;
  final String before;
  final String match;
  final String after;
}

typedef ReaderTextSearchResult = ({
  List<ReaderTextSearchHit> hits,
  int unreadableChapters,
  bool truncated,
});

/// Searches the same formatted chapter text used by the page paginator.
/// Offsets stay in the original UTF-16 text, including before non-BMP symbols.
Future<ReaderTextSearchResult?> searchReaderText({
  required String query,
  required int chapterCount,
  required Future<String> Function(int index) loadChapter,
  required bool Function() isCancelled,
  void Function(int checked)? onProgress,
  int maxResults = 100,
}) async {
  assert(maxResults > 0);
  final trimmed = query.trim();
  if (trimmed.isEmpty || maxResults < 1) {
    return (
      hits: const <ReaderTextSearchHit>[],
      unreadableChapters: 0,
      truncated: false,
    );
  }
  final pattern = RegExp(
    RegExp.escape(trimmed),
    caseSensitive: false,
    unicode: true,
  );
  final hits = <ReaderTextSearchHit>[];
  var unreadable = 0;
  for (var index = 0; index < chapterCount; index++) {
    // Native chapter loading is synchronous internally. Yield between chapters
    // so search progress can paint and a closed sheet can stop the next read.
    await Future<void>.delayed(Duration.zero);
    if (isCancelled()) return null;
    String? chapter;
    try {
      chapter = await loadChapter(index);
    } catch (_) {
      unreadable++;
    }
    if (isCancelled()) return null;
    if (chapter != null) {
      for (final match in pattern.allMatches(chapter)) {
        if (hits.length >= maxResults) {
          return (
            hits: List<ReaderTextSearchHit>.unmodifiable(hits),
            unreadableChapters: unreadable,
            truncated: true,
          );
        }
        var start = (match.start - 30).clamp(0, chapter.length);
        var end = (match.end + 42).clamp(0, chapter.length);
        if (start > 0 && _isLowSurrogate(chapter.codeUnitAt(start))) start--;
        if (end < chapter.length && _isLowSurrogate(chapter.codeUnitAt(end))) {
          end++;
        }
        hits.add(
          ReaderTextSearchHit(
            chapter: index,
            offset: match.start,
            before:
                "${start == 0 ? '' : '…'}${_preview(chapter.substring(start, match.start))}",
            match: _preview(chapter.substring(match.start, match.end)),
            after:
                "${_preview(chapter.substring(match.end, end))}${end == chapter.length ? '' : '…'}",
          ),
        );
      }
    }
    onProgress?.call(index + 1);
  }
  return (
    hits: List<ReaderTextSearchHit>.unmodifiable(hits),
    unreadableChapters: unreadable,
    truncated: false,
  );
}

bool _isLowSurrogate(int unit) => unit >= 0xdc00 && unit <= 0xdfff;
final _whitespace = RegExp(r'\s+');
String _preview(String text) => text.replaceAll(_whitespace, ' ');

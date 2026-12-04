import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;

import '../../data/db/app_database.dart';
import 'source_engine.dart';
import 'source_transport.dart';

/// Resource extraction is separate from novel text extraction and caching.
abstract interface class SourceComicEngine {
  Future<SourceComicChapter> comicChapter(
    OnlineSource source,
    SourceBook book,
    SourceChapter chapter,
    SourceChapter? next,
    SearchCancellation cancel,
  );
}

class SourceComicChapter {
  SourceComicChapter(Iterable<Uri> pages) : pages = List.unmodifiable(pages);
  final List<Uri> pages;
}

void requireComicChapter(SourceBook book, SourceChapter chapter) {
  if (book.mediaKind != SourceMediaKind.comic) {
    throw const SourceException(
      SourceErrorKind.unsupported,
      'The work is not a comic',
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
      'Comic chapter has no content address',
    );
  }
}

/// Converts inert rule results into ordered references, never rendering HTML
/// or fetching assets. Resource requests still need the guarded transport;
/// URL syntax checks alone are not sufficient to validate DNS and redirects.
class SourceComicPages {
  static const maxPages = 300;
  static const _maxPayload = 1024 * 1024;
  static const _maxAddress = 8192;
  final _pages = <Uri>[];
  var _payload = 0;

  void add(Object? value, Uri base, SearchCancellation cancel) {
    _add(value, base, cancel, 0);
  }

  void _add(Object? value, Uri base, SearchCancellation cancel, int depth) {
    cancel.check();
    if (depth > 8) throw _invalid;
    if (value == null) return;
    if (value is List) {
      if (value.length > maxPages) throw _tooLarge;
      for (final item in value) {
        _add(item, base, cancel, depth + 1);
      }
      return;
    }
    if (value is Element) {
      _readElements(value, base, cancel);
      return;
    }
    if (value is! String) throw _invalid;
    _payload += value.length;
    if (_payload > _maxPayload) throw _tooLarge;
    final text = value.trim();
    if (text.isEmpty) return;
    final fragment = text.startsWith('@html:')
        ? text.substring(6).trim()
        : text;
    if (fragment.startsWith('<')) {
      for (final img in html.parseFragment(fragment).querySelectorAll('img')) {
        _readImage(img, base, cancel);
      }
    } else if (text.startsWith('[')) {
      final Object? decoded;
      try {
        decoded = jsonDecode(text);
      } on FormatException {
        throw _invalid;
      }
      if (decoded is! List || decoded.any((item) => item is! String)) {
        throw _invalid;
      }
      _add(decoded, base, cancel, depth + 1);
    } else {
      for (final line in const LineSplitter().convert(text)) {
        final address = line.trim();
        if (address.isNotEmpty) _addAddress(address, base, cancel);
      }
    }
  }

  void _readElements(Element node, Uri base, SearchCancellation cancel) {
    if (node.localName == 'img') {
      _readImage(node, base, cancel);
    } else {
      for (final img in node.querySelectorAll('img')) {
        _readImage(img, base, cancel);
      }
    }
  }

  void _readImage(Element img, Uri base, SearchCancellation cancel) {
    final lazy = img.attributes['data-src']?.trim();
    final address =
        (lazy == null || lazy.isEmpty ? img.attributes['src'] : lazy)?.trim();
    if (address != null && address.isNotEmpty) {
      _addAddress(address, base, cancel);
    }
  }

  void _addAddress(String address, Uri base, SearchCancellation cancel) {
    cancel.check();
    if (address.length > _maxAddress || _pages.length == maxPages) {
      throw _tooLarge;
    }
    if (RegExp(r',\s*\{').hasMatch(address)) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Custom comic image request options are not supported yet',
      );
    }
    if (address.startsWith('#') || RegExp(r'\s|[<>{}"\\]').hasMatch(address)) {
      throw _invalid;
    }
    final link = Uri.tryParse(address);
    if (link == null || (!link.hasAuthority && link.path.isEmpty)) {
      throw _invalid;
    }
    _pages.add(publicSourceUri(base.resolveUri(link).toString()));
  }

  SourceComicChapter finish() {
    if (_pages.isEmpty) throw _invalid;
    return SourceComicChapter(_pages);
  }

  static const _invalid = SourceException(
    SourceErrorKind.invalid,
    'Comic chapter did not contain valid image references',
  );
  static const _tooLarge = SourceException(
    SourceErrorKind.unsupported,
    'Comic chapter exceeds its resource limits',
  );
}

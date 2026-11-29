import 'package:flutter/services.dart';

final _jquery3 = RegExp(
  r'^jquery-3\.\d+\.\d+(?:\.min)?\.js$',
  caseSensitive: false,
);

/// Some Qingyue definitions refer to jQuery on a third-party CDN. Resolve
/// that dependency from the app bundle; the declared URL is never fetched.
Future<String?> bundledSourceScript(String address) async {
  final uri = Uri.tryParse(address);
  if (uri == null ||
      uri.pathSegments.isEmpty ||
      !_jquery3.hasMatch(uri.pathSegments.last)) {
    return null;
  }
  return rootBundle.loadString('assets/source_runtime/jquery-3.7.1.min.js');
}

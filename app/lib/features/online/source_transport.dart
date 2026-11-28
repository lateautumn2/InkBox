import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';

import 'source_engine.dart';

Uri publicSourceUri(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.host == 'localhost' ||
      !uri.host.contains('.') ||
      (uri.hasPort && uri.port != 80 && uri.port != 443)) {
    throw const SourceException(
      SourceErrorKind.invalid,
      'A public HTTP(S) URL is required',
    );
  }
  return uri.removeFragment();
}

class SourceRequest {
  const SourceRequest(
    this.uri, {
    this.method = 'GET',
    this.headers = const {},
    this.body,
    this.charset,
    this.followRedirects = true,
    this.allowHttpErrors = false,
  });

  final Uri uri;
  final String method;
  final Map<String, String> headers;
  final String? body, charset;
  final bool followRedirects, allowHttpErrors;
}

class SourceResponse {
  const SourceResponse(
    this.uri,
    this.text, {
    this.bytes = const [],
    this.status = 200,
    this.message = 'OK',
    this.headers = const {},
  });

  final Uri uri;
  final String text, message;
  final List<int> bytes;
  final int status;
  final Map<String, List<String>> headers;
}

abstract class SourceTransport {
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  );
}

class PublicSourceTransport implements SourceTransport {
  static const _limit = 6 * 1024 * 1024;
  static const _timeout = Duration(seconds: 12);

  static bool _publicAddress(InternetAddress address) {
    if (address.type != InternetAddressType.IPv4) return false;
    final [a, b, c, _] = address.rawAddress;
    return a > 0 &&
        a < 224 &&
        a != 10 &&
        a != 127 &&
        !(a == 100 && b >= 64 && b <= 127) &&
        !(a == 169 && b == 254) &&
        !(a == 172 && b >= 16 && b <= 31) &&
        !(a == 192 &&
            (b == 168 ||
                (b == 0 && (c == 0 || c == 2)) ||
                (b == 88 && c == 99))) &&
        !(a == 198 && (b == 18 || b == 19 || (b == 51 && c == 100))) &&
        !(a == 203 && b == 0 && c == 113);
  }

  @override
  Future<SourceResponse> request(
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (uri, _, _) async {
      publicSourceUri(uri.toString());
      final addresses = await InternetAddress.lookup(
        uri.host,
        type: InternetAddressType.IPv4,
      );
      cancel.check();
      if (addresses.isEmpty ||
          addresses.any((address) => !_publicAddress(address))) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Private or unsupported network address',
        );
      }
      return Socket.startConnect(addresses.first, uri.port);
    };
    final remove = cancel.listen(() => client.close(force: true));
    try {
      return await _send(client, request, cancel).timeout(_timeout);
    } on SourceException {
      rethrow;
    } on TimeoutException {
      throw const SourceException(SourceErrorKind.timeout, 'Request timed out');
    } on FormatException {
      throw const SourceException(
        SourceErrorKind.invalid,
        'Cannot decode source response',
      );
    } catch (_) {
      cancel.check();
      throw const SourceException(
        SourceErrorKind.network,
        'Cannot reach the source',
      );
    } finally {
      remove();
      client.close(force: true);
    }
  }

  Future<SourceResponse> _send(
    HttpClient client,
    SourceRequest request,
    SearchCancellation cancel,
  ) async {
    var uri = publicSourceUri(request.uri.toString());
    var method = request.method.toUpperCase();
    var body = request.body;
    final headers = Map.of(request.headers);
    if (!const {
      'GET',
      'POST',
      'HEAD',
      'PUT',
      'DELETE',
      'PATCH',
      'OPTIONS',
    }.contains(method)) {
      throw const SourceException(
        SourceErrorKind.unsupported,
        'Unsupported HTTP method',
      );
    }
    for (var redirects = 0; redirects <= 5; redirects++) {
      cancel.check();
      final pending = await client.openUrl(method, uri);
      pending.followRedirects = false;
      headers.forEach((key, value) {
        if (!const {
          'host',
          'content-length',
          'connection',
          'transfer-encoding',
          'upgrade',
          'proxy-authorization',
          'proxy-connection',
          'expect',
        }.contains(key.toLowerCase())) {
          pending.headers.set(key, value);
        }
      });
      if (body != null) pending.add(utf8.encode(body));
      final response = await pending.close();
      final status = response.statusCode;
      final location = response.headers.value('location');
      if (request.followRedirects &&
          location != null &&
          const {301, 302, 303, 307, 308}.contains(status)) {
        final target = publicSourceUri(uri.resolve(location).toString());
        if (target.origin != uri.origin) {
          headers.clear();
          if (body != null && (status == 307 || status == 308)) {
            throw const SourceException(
              SourceErrorKind.unsupported,
              'Cross-origin body redirect',
            );
          }
        }
        if (status == 303 ||
            ((status == 301 || status == 302) && method == 'POST')) {
          method = 'GET';
          body = null;
        }
        uri = target;
        continue;
      }
      if (!request.allowHttpErrors && (status < 200 || status >= 300)) {
        throw SourceException(SourceErrorKind.network, 'HTTP $status');
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        cancel.check();
        if (bytes.length + chunk.length > _limit) {
          throw const SourceException(
            SourceErrorKind.unsupported,
            'Source response exceeds 6 MiB',
          );
        }
        bytes.add(chunk);
      }
      final data = bytes.takeBytes();
      final allHeaders = <String, List<String>>{};
      response.headers.forEach((key, values) => allHeaders[key] = values);
      return SourceResponse(
        uri,
        decodeSourceText(
          data,
          charset: request.charset ?? response.headers.contentType?.charset,
        ),
        bytes: data,
        status: status,
        message: response.reasonPhrase,
        headers: allHeaders,
      );
    }
    throw const SourceException(SourceErrorKind.network, 'Too many redirects');
  }
}

String decodeSourceText(List<int> data, {String? charset}) {
  final sniff = latin1.decode(data.take(2048).toList());
  final declared = RegExp(
    r'''charset\s*=\s*["']?\s*([\w-]+)''',
    caseSensitive: false,
  ).firstMatch(sniff)?.group(1);
  final name = (charset ?? declared ?? 'utf-8').toLowerCase();
  final encoding = Charset.getByName(name);
  if (encoding == null) {
    throw SourceException(
      SourceErrorKind.unsupported,
      'Unsupported encoding $name',
    );
  }
  return encoding.decode(data).replaceFirst('\uFEFF', '');
}

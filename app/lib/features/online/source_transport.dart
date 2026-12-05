import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:charset/charset.dart';

import '../../data/db/app_database.dart';
import 'source_engine.dart';

class SourceAddressException extends SourceException {
  const SourceAddressException(String message)
    : super(SourceErrorKind.invalid, message);
}

class NonPublicSourceAddress extends SourceException {
  const NonPublicSourceAddress()
    : super(
        SourceErrorKind.unsupported,
        'The host resolves to a non-public IP address',
      );
}

Uri publicSourceUri(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null ||
      !const {'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.host == 'localhost' ||
      !uri.host.contains('.') ||
      (uri.hasPort && uri.port != 80 && uri.port != 443)) {
    throw const SourceAddressException('A public HTTP(S) URL is required');
  }
  return uri.removeFragment();
}

const _multiPartPublicSuffixes = {
  'com.cn',
  'net.cn',
  'org.cn',
  'gov.cn',
  'edu.cn',
  'ac.cn',
  'com.hk',
  'com.tw',
  'co.uk',
  'org.uk',
  'ac.uk',
  'co.jp',
  'com.au',
};

/// Returns whether [a] and [b] share the same HTTPS registrable site domain
/// (e.g. `vip.qingtian618.com` and `v1.qingtian618.com`), while rejecting
/// HTTP, unrelated domains, or shared multi-part public suffixes like `.com.cn`.
bool sameSourceSiteHttps(Uri a, Uri b) {
  if (!a.isScheme('https') || !b.isScheme('https')) return false;
  if (a.origin == b.origin) return true;
  final pa = a.host.toLowerCase().split('.');
  final pb = b.host.toLowerCase().split('.');
  if (pa.length < 2 || pb.length < 2) return false;
  String siteKey(List<String> parts) {
    final tail2 = '${parts[parts.length - 2]}.${parts[parts.length - 1]}';
    if (_multiPartPublicSuffixes.contains(tail2)) {
      if (parts.length < 3) return parts.join('.');
      return '${parts[parts.length - 3]}.$tail2';
    }
    return tail2;
  }

  return siteKey(pa) == siteKey(pb);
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
    this.binary = false,
    this.source,
    this.allowedOrigin,
  });

  final Uri uri;
  final OnlineSource? source;
  final Uri? allowedOrigin;
  final String method;
  final Map<String, String> headers;
  final String? body, charset;
  final bool followRedirects, allowHttpErrors;
  final bool binary;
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

/// A non-null header map means this reply belongs to an authorized account
/// jar. Its Set-Cookie headers are handed to the jar, never to source scripts.
abstract interface class SourceCookieSession {
  Future<Map<String, String>?> headersFor(
    Uri uri,
    Map<String, String> supplied,
  );
  Future<void> store(Uri uri, List<String> values);
}

class PublicSourceTransport implements SourceTransport {
  PublicSourceTransport({
    this.lookup = _lookupIpv4,
    this.lookupPublic = _lookupPublicIpv4,
  });

  final Future<List<InternetAddress>> Function(String host) lookup;
  final Future<List<InternetAddress>> Function(
    String host,
    SearchCancellation cancel,
  )
  lookupPublic;
  static const _limit = 6 * 1024 * 1024;
  static const _timeout = Duration(seconds: 12);

  static Future<List<InternetAddress>> _lookupIpv4(String host) =>
      InternetAddress.lookup(host, type: InternetAddressType.IPv4);

  static bool _proxyAddress(InternetAddress address) {
    final bytes = address.rawAddress;
    return address.type == InternetAddressType.IPv4 &&
        bytes[0] == 198 &&
        (bytes[1] == 18 || bytes[1] == 19);
  }

  static bool _publicDnsName(String host) {
    final name = host.toLowerCase().replaceFirst(RegExp(r'\.$'), '');
    if (InternetAddress.tryParse(name) != null) return false;
    final labels = name.split('.');
    if (name.length > 253 ||
        labels.length < 2 ||
        !RegExp(r'^[a-z]').hasMatch(labels.last)) {
      return false;
    }
    if (!labels.every(
      (part) =>
          RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(part),
    )) {
      return false;
    }
    return !const {
      'arpa',
      'local',
      'localhost',
      'localdomain',
      'lan',
      'home',
      'internal',
      'corp',
      'private',
      'intranet',
      'onion',
      'invalid',
      'test',
      'example',
      'alt',
    }.contains(labels.last);
  }

  static Future<List<InternetAddress>> _lookupPublicIpv4(
    String host,
    SearchCancellation cancel,
  ) async {
    // The fixed HTTPS endpoint has a certificate for this public IP, so
    // reaching the resolver never depends on the system's synthetic DNS.
    final client = HttpClient()
      ..connectionTimeout = _timeout
      ..findProxy = (_) => 'DIRECT';
    final remove = cancel.listen(() => client.close(force: true));
    try {
      final request = await client.getUrl(
        Uri.https('223.5.5.5', '/resolve', {'name': host, 'type': 'A'}),
      );
      request.followRedirects = false;
      final response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw const SourceException(
          SourceErrorKind.network,
          'Public DNS lookup failed',
        );
      }
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response) {
        cancel.check();
        if (bytes.length + chunk.length > 65535) {
          throw const SourceException(
            SourceErrorKind.network,
            'Invalid public DNS response',
          );
        }
        bytes.add(chunk);
      }
      final message = sourceMap(jsonDecode(utf8.decode(bytes.takeBytes())));
      final answers = message['Answer'];
      if (message['Status'] != 0 || answers is! List) {
        throw const SourceException(
          SourceErrorKind.network,
          'Public DNS lookup failed',
        );
      }
      return [
        for (final row in answers.map(sourceMap))
          if (row['type'] == 1)
            ?InternetAddress.tryParse(sourceString(row['data'])),
      ];
    } on FormatException {
      throw const SourceException(
        SourceErrorKind.network,
        'Invalid public DNS response',
      );
    } finally {
      remove();
      client.close(force: true);
    }
  }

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
    SearchCancellation cancel, {
    SourceCookieSession? cookieSession,
  }) => _perform(
    request,
    cancel,
    (uri, response, cancel, hasAccount) =>
        _bufferedResponse(uri, response, cancel, hasAccount, request),
    cookieSession: cookieSession,
    maxDuration: _timeout,
  );

  /// Consumes a direct, anonymous media response through the same checked
  /// sockets and redirect handling as source requests. Never passes cookies
  /// or login headers to the media server.
  Future<T> readAnonymousMedia<T>(
    Uri uri,
    SearchCancellation cancel,
    Future<T> Function(HttpClientResponse response, SearchCancellation cancel)
    consume,
  ) => _perform(
    SourceRequest(
      uri,
      binary: true,
      headers: const {
        'Accept': 'audio/*, video/*, application/octet-stream',
        'Accept-Encoding': 'identity',
      },
    ),
    cancel,
    (_, response, operation, _) => consume(response, operation),
    maxDuration: const Duration(minutes: 4),
  );

  Future<T> _perform<T>(
    SourceRequest request,
    SearchCancellation cancel,
    Future<T> Function(Uri, HttpClientResponse, SearchCancellation, bool)
    consume, {
    SourceCookieSession? cookieSession,
    required Duration maxDuration,
  }) async {
    cancel.check();
    final operation = SearchCancellation();
    final remove = cancel.listen(operation.cancel);
    final client = HttpClient()..connectionTimeout = _timeout;
    client.findProxy = (_) => 'DIRECT';
    client.connectionFactory = (uri, _, _) async {
      publicSourceUri(uri.toString());
      var addresses = await lookup(uri.host).timeout(_timeout);
      operation.check();
      if (addresses.isNotEmpty &&
          addresses.every(_proxyAddress) &&
          _publicDnsName(uri.host)) {
        addresses = await lookupPublic(uri.host, operation).timeout(_timeout);
        operation.check();
      }
      if (addresses.isEmpty) {
        throw const SourceException(
          SourceErrorKind.network,
          'No IPv4 address for the source',
        );
      }
      if (addresses.any((address) => !_publicAddress(address))) {
        throw const NonPublicSourceAddress();
      }
      final tcp = await Socket.startConnect(addresses.first, uri.port);
      if (!uri.isScheme('https')) return tcp;
      // A custom connectionFactory owns the TLS handshake. Use the checked
      // socket for transport and the original host for SNI and certificates.
      return ConnectionTask.fromSocket(
        tcp.socket.then(
          (socket) => SecureSocket.secure(socket, host: uri.host),
        ),
        tcp.cancel,
      );
    };
    operation.listen(() => client.close(force: true));
    var expired = false;
    final deadline = Timer(maxDuration, () {
      expired = true;
      operation.cancel();
    });
    try {
      final result = await _send(
        client,
        request,
        operation,
        cookieSession,
        consume,
      );
      operation.check();
      return result;
    } on SourceException {
      cancel.check();
      if (expired) {
        throw const SourceException(
          SourceErrorKind.timeout,
          'Request timed out',
        );
      }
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
      if (expired) {
        throw const SourceException(
          SourceErrorKind.timeout,
          'Request timed out',
        );
      }
      throw const SourceException(
        SourceErrorKind.network,
        'Cannot reach the source',
      );
    } finally {
      deadline.cancel();
      remove();
      operation.cancel();
    }
  }

  Future<T> _send<T>(
    HttpClient client,
    SourceRequest request,
    SearchCancellation cancel,
    SourceCookieSession? cookieSession,
    Future<T> Function(Uri, HttpClientResponse, SearchCancellation, bool)
    consume,
  ) async {
    var uri = publicSourceUri(request.uri.toString());
    void checkOrigin(Uri next) {
      if (request.allowedOrigin case final origin?
          when !sameSourceSiteHttps(next, origin)) {
        throw const SourceException(
          SourceErrorKind.unsupported,
          'Login request leaves the source origin',
        );
      }
    }

    checkOrigin(uri);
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
      final accountHeaders = await cookieSession?.headersFor(uri, headers);
      cancel.check();
      final pending = await client.openUrl(method, uri).timeout(_timeout);
      pending.followRedirects = false;
      (accountHeaders ?? headers).forEach((key, value) {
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
      final response = await pending.close().timeout(_timeout);
      cancel.check();
      final setCookies = response.headers[HttpHeaders.setCookieHeader];
      if (accountHeaders != null &&
          setCookies != null &&
          setCookies.isNotEmpty) {
        await cookieSession!.store(uri, setCookies);
        cancel.check();
      }
      final status = response.statusCode;
      final location = response.headers.value('location');
      if (request.followRedirects &&
          location != null &&
          const {301, 302, 303, 307, 308}.contains(status)) {
        final target = publicSourceUri(uri.resolve(location).toString());
        checkOrigin(target);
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
      if (!request.allowHttpErrors &&
          response.headers.value('cf-mitigated')?.toLowerCase() ==
              'challenge') {
        throw SourceVerificationRequired(
          uri,
          method: request.method.toUpperCase(),
          requestUri: request.uri,
        );
      }
      if (!request.allowHttpErrors && (status < 200 || status >= 300)) {
        throw SourceException(SourceErrorKind.network, 'HTTP $status');
      }
      return consume(uri, response, cancel, accountHeaders != null);
    }
    throw const SourceException(SourceErrorKind.network, 'Too many redirects');
  }

  Future<SourceResponse> _bufferedResponse(
    Uri uri,
    HttpClientResponse response,
    SearchCancellation cancel,
    bool hasAccount,
    SourceRequest request,
  ) async {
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
    response.headers.forEach((key, values) {
      if (!hasAccount || key.toLowerCase() != HttpHeaders.setCookieHeader) {
        allHeaders[key] = values;
      }
    });
    return SourceResponse(
      uri,
      request.binary
          ? ''
          : decodeSourceText(
              data,
              charset: response.headers.contentType?.charset,
              fallbackCharset: request.charset,
            ),
      bytes: data,
      status: response.statusCode,
      message: response.reasonPhrase,
      headers: allHeaders,
    );
  }
}

String decodeSourceText(
  List<int> data, {
  String? charset,
  String? fallbackCharset,
}) {
  final sniff = latin1.decode(data.take(2048).toList());
  final declared = RegExp(
    r'''charset\s*=\s*["']?\s*([\w-]+)''',
    caseSensitive: false,
  ).firstMatch(sniff)?.group(1);
  final name = (charset ?? declared ?? fallbackCharset ?? 'utf-8')
      .toLowerCase();
  final encoding = Charset.getByName(name);
  if (encoding == null) {
    throw SourceException(
      SourceErrorKind.unsupported,
      'Unsupported encoding $name',
    );
  }
  return encoding.decode(data).replaceFirst('\uFEFF', '');
}

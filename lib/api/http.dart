import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../l10n.dart';

class ApiException implements Exception {
  /// [message] is the English text (used as-is for `en` and as the fallback).
  /// When [key] is set, [toString] resolves the error table for the current
  /// language instead, substituting `{name}` from [args]; dynamic text the
  /// panel itself returned is passed without a [key] so it stays verbatim.
  ApiException(this.message, {this.statusCode, this.key, this.args});

  final String message;
  final int? statusCode;
  final String? key;
  final Map<String, Object?>? args;

  @override
  String toString() => key == null ? message : resolveError(key!, args, message);
}

class NotFoundException extends ApiException {
  NotFoundException(String path) : super('Not found: $path', statusCode: 404);
}

/// The panel wants a two-factor code to sign in.
class TwoFactorRequired extends ApiException {
  TwoFactorRequired()
      : super('This panel needs a two-factor code to sign in.', statusCode: 401,
            key: 'err_twofactor');
}

/// One file sent as multipart/form-data, with optional text fields.
class Upload {
  const Upload(this.field, this.name, this.bytes, [this.fields = const {}]);

  final String field, name;
  final Uint8List bytes;
  final Map<String, String> fields;
}

class HttpResult {
  HttpResult(this.status, this.bytes, [this.disposition]);

  final int status;
  final Uint8List bytes;

  /// The Content-Disposition header, when the server sends a file.
  final String? disposition;

  late final String body = utf8.decode(bytes, allowMalformed: true);

  /// File name suggested by the server.
  String? get fileName =>
      RegExp(r'filename="?([^";]+)"?').firstMatch(disposition ?? '')?.group(1)?.trim();

  bool get ok => status >= 200 && status < 300;

  dynamic get json {
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }
}

/// Thin wrapper over dart:io HttpClient with a cookie jar and optional
/// acceptance of self-signed certificates.
class PanelHttp {
  PanelHttp({bool allowInsecure = false, this.timeout = const Duration(seconds: 20)})
      : _client = HttpClient() {
    _client.connectionTimeout = timeout;
    _client.userAgent = 'XUI-Manager';
    if (allowInsecure) {
      _client.badCertificateCallback = (cert, host, port) => true;
    }
  }

  final HttpClient _client;
  final Duration timeout;
  final Map<String, String> cookies = {};

  Future<HttpResult> send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? json,
    Map<String, Object>? form,
    Upload? upload,
    Duration? timeout,
  }) async {
    try {
      return await _send(method, uri, headers, json, form, upload)
          .timeout(timeout ?? this.timeout);
    } on TimeoutException {
      throw ApiException('Connection timed out (${uri.host}).',
          key: 'err_timeout', args: {'host': uri.host});
    } on HandshakeException catch (e) {
      throw ApiException(
          'TLS error: ${e.message}. For self-signed certificates enable "Allow insecure TLS".',
          key: 'err_tls',
          args: {'detail': e.message});
    } on SocketException catch (e) {
      final detail = e.osError?.message ?? e.message;
      throw ApiException('Network error: $detail',
          key: 'err_network', args: {'detail': detail});
    } on HttpException catch (e) {
      throw ApiException('HTTP error: ${e.message}',
          key: 'err_http', args: {'detail': e.message});
    }
  }

  Future<HttpResult> _send(String method, Uri uri, Map<String, String>? headers,
      Object? json, Map<String, Object>? form, Upload? upload) async {
    final req = await _client.openUrl(method, uri);
    req.followRedirects = false;
    req.headers.set(HttpHeaders.acceptHeader, 'application/json');
    headers?.forEach((k, v) => req.headers.set(k, v));
    if (cookies.isNotEmpty) {
      req.headers.set(HttpHeaders.cookieHeader,
          cookies.entries.map((e) => '${e.key}=${e.value}').join('; '));
    }
    List<int>? body;
    if (upload != null) {
      final boundary = '----xui${DateTime.now().microsecondsSinceEpoch}';
      req.headers.contentType =
          ContentType('multipart', 'form-data', parameters: {'boundary': boundary});
      final b = BytesBuilder();
      upload.fields.forEach((k, v) => b.add(utf8.encode(
          '--$boundary\r\nContent-Disposition: form-data; name="$k"\r\n\r\n$v\r\n')));
      b.add(utf8.encode('--$boundary\r\nContent-Disposition: form-data; name="${upload.field}"; '
          'filename="${upload.name}"\r\nContent-Type: application/octet-stream\r\n\r\n'));
      b.add(upload.bytes);
      b.add(utf8.encode('\r\n--$boundary--\r\n'));
      body = b.takeBytes();
    } else if (json != null) {
      req.headers.contentType = ContentType.json;
      body = utf8.encode(jsonEncode(json));
    } else if (form != null) {
      req.headers.contentType =
          ContentType('application', 'x-www-form-urlencoded', charset: 'utf-8');
      // A list is sent as repeated keys.
      body = utf8.encode([
        for (final e in form.entries)
          for (final v in e.value is Iterable ? e.value as Iterable : [e.value])
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent('$v')}'
      ].join('&'));
    }
    if (body != null) {
      req.contentLength = body.length;
      req.add(body);
    } else if (method != 'GET' && method != 'DELETE') {
      req.contentLength = 0;
    }
    final res = await req.close();
    try {
      for (final c in res.cookies) {
        cookies[c.name] = c.value;
      }
    } catch (_) {
      // Ignore malformed Set-Cookie headers.
    }
    final out = BytesBuilder(copy: false);
    await res.forEach(out.add);
    return HttpResult(
        res.statusCode, out.takeBytes(), res.headers.value('content-disposition'));
  }

  void close() => _client.close(force: true);
}

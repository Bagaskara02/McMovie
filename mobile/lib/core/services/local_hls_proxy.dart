import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class _ProxyTarget {
  final String url;
  final Map<String, String> headers;
  const _ProxyTarget(this.url, this.headers);
}

/// On-device loopback HLS proxy that:
/// 1) Gives ExoPlayer/AVPlayer a proper `.m3u8` / `.ts` URL with upstream Referer/Origin headers
/// 2) Strips disguised PNG/WebP/GIF headers (e.g. 64-byte PNG prefix on Nova 4K/1080p segments)
///    before serving pure MPEG-TS (`video/mp2t`) to the native player.
class LocalHlsProxy {
  LocalHlsProxy._();
  static final LocalHlsProxy instance = LocalHlsProxy._();

  HttpServer? _server;
  final http.Client _client = http.Client();
  final Map<String, _ProxyTarget> _targets = {};
  int _seq = 0;

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  String _register(String url, Map<String, String> headers) {
    if (_targets.length > 6000) {
      final dropCount = _targets.length - 3000;
      final keysToRemove = _targets.keys.take(dropCount).toList();
      for (final k in keysToRemove) {
        _targets.remove(k);
      }
    }
    final id = 't${++_seq}';
    _targets[id] = _ProxyTarget(url, headers);
    return id;
  }

  /// Returns true for streams that benefit from the local loopback HLS proxy
  /// (extensionless URLs or hosts known to prepend fake PNG/WebP headers on TS segments).
  static bool needsLocalProxy(String url, String type) {
    if (type != 'hls') return false;
    final lower = url.toLowerCase();
    if (lower.contains('planetaryodyssey.xyz') ||
        lower.contains('ngcloud.app') ||
        lower.contains('vixsrc.to')) {
      return true;
    }
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return !path.endsWith('.m3u8');
  }

  Future<String> buildProxyUrl(
    String upstreamUrl, {
    Map<String, String>? headers,
  }) async {
    await _ensureStarted();
    final port = _server!.port;
    final id = _register(upstreamUrl, Map<String, String>.from(headers ?? const {}));
    return 'http://127.0.0.1:$port/hls.m3u8?id=$id';
  }

  Future<void> _handleRequest(HttpRequest req) async {
    try {
      final id = req.uri.queryParameters['id'];
      final target = id != null ? _targets[id] : null;
      if (target == null) {
        req.response.statusCode = HttpStatus.notFound;
        await req.response.close();
        return;
      }

      if (req.uri.path == '/hls.m3u8') {
        await _servePlaylist(req, target);
      } else if (req.uri.path == '/seg.ts') {
        await _serveSegment(req, target);
      } else {
        await _serveRaw(req, target);
      }
    } catch (e) {
      debugPrint('LocalHlsProxy error: $e');
      try {
        req.response.statusCode = HttpStatus.badGateway;
        await req.response.close();
      } catch (_) {}
    }
  }

  Future<void> _servePlaylist(HttpRequest req, _ProxyTarget target) async {
    final res = await _client
        .get(Uri.parse(target.url), headers: target.headers)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      req.response.statusCode = res.statusCode;
      await req.response.close();
      return;
    }

    final baseUri = res.request?.url ?? Uri.parse(target.url);
    final port = _server!.port;
    final lines = res.body.split(RegExp(r'\r?\n'));
    final out = StringBuffer();
    bool nextLineIsVariant = false;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        out.writeln();
        continue;
      }
      if (line.startsWith('#')) {
        if (line.startsWith('#EXT-X-STREAM-INF')) {
          nextLineIsVariant = true;
        }
        if (line.contains('URI="')) {
          final rewritten = line.replaceAllMapped(
            RegExp(r'URI="([^"]+)"'),
            (m) {
              final resolved = baseUri.resolve(m.group(1)!).toString();
              final childId = _register(resolved, target.headers);
              final isPlaylist = line.contains('TYPE=AUDIO') ||
                  line.contains('TYPE=SUBTITLES') ||
                  resolved.toLowerCase().contains('.m3u8');
              final path = isPlaylist ? '/hls.m3u8' : '/raw';
              return 'URI="http://127.0.0.1:$port$path?id=$childId"';
            },
          );
          out.writeln(rewritten);
        } else {
          out.writeln(line);
        }
        continue;
      }

      final resolved = baseUri.resolve(line).toString();
      final childId = _register(resolved, target.headers);
      if (nextLineIsVariant || resolved.toLowerCase().contains('.m3u8')) {
        out.writeln('http://127.0.0.1:$port/hls.m3u8?id=$childId');
        nextLineIsVariant = false;
      } else {
        out.writeln('http://127.0.0.1:$port/seg.ts?id=$childId');
      }
    }

    final bodyBytes = Uint8List.fromList(out.toString().codeUnits);
    req.response.statusCode = HttpStatus.ok;
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'application/vnd.apple.mpegurl');
    req.response.headers.set(HttpHeaders.contentLengthHeader, bodyBytes.length);
    req.response.add(bodyBytes);
    await req.response.close();
  }

  Future<void> _serveSegment(HttpRequest req, _ProxyTarget target) async {
    final res = await _client
        .get(Uri.parse(target.url), headers: target.headers)
        .timeout(const Duration(seconds: 12));
    if (res.statusCode != 200) {
      req.response.statusCode = res.statusCode;
      await req.response.close();
      return;
    }

    var bytes = res.bodyBytes;
    final tsOffset = _findMpegTsOffset(bytes);
    if (tsOffset > 0) {
      bytes = Uint8List.sublistView(bytes, tsOffset);
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
    req.response.headers.set(HttpHeaders.contentLengthHeader, bytes.length);
    req.response.add(bytes);
    await req.response.close();
  }

  Future<void> _serveRaw(HttpRequest req, _ProxyTarget target) async {
    final res = await _client
        .get(Uri.parse(target.url), headers: target.headers)
        .timeout(const Duration(seconds: 10));
    req.response.statusCode = res.statusCode;
    final ct = res.headers['content-type'];
    if (ct != null && ct.isNotEmpty) {
      req.response.headers.set(HttpHeaders.contentTypeHeader, ct);
    }
    req.response.headers.set(HttpHeaders.contentLengthHeader, res.bodyBytes.length);
    req.response.add(res.bodyBytes);
    await req.response.close();
  }

  static int _findMpegTsOffset(Uint8List bytes) {
    if (bytes.length < 377) return 0;
    if (bytes[0] == 0x47 && bytes[188] == 0x47) return 0;
    final limit = bytes.length - 377 < 4096 ? bytes.length - 377 : 4096;
    for (int i = 1; i < limit; i++) {
      if (bytes[i] == 0x47 && bytes[i + 188] == 0x47 && bytes[i + 376] == 0x47) {
        return i;
      }
    }
    return 0;
  }
}

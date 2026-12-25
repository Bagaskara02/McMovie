import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class _ProxyTarget {
  final String url;
  final Map<String, String> headers;
  final String preferredAudioLang;
  final int? lockedHeight;
  final int minAutoHeight;
  const _ProxyTarget(
    this.url,
    this.headers, {
    this.preferredAudioLang = '',
    this.lockedHeight,
    this.minAutoHeight = 0,
  });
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
  final HttpClient _ioClient = HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..idleTimeout = const Duration(seconds: 30);
  final Map<String, _ProxyTarget> _targets = {};
  int _seq = 0;

  Future<void> _ensureStarted() async {
    if (_server != null) return;
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_handleRequest);
  }

  String _register(
    String url,
    Map<String, String> headers, {
    String preferredAudioLang = '',
    int? lockedHeight,
    int minAutoHeight = 0,
  }) {
    if (_targets.length > 6000) {
      final dropCount = _targets.length - 3000;
      final keysToRemove = _targets.keys.take(dropCount).toList();
      for (final k in keysToRemove) {
        _targets.remove(k);
      }
    }
    final id = 't${++_seq}';
    _targets[id] = _ProxyTarget(
      url,
      headers,
      preferredAudioLang: preferredAudioLang,
      lockedHeight: lockedHeight,
      minAutoHeight: minAutoHeight,
    );
    return id;
  }

  /// Returns true for streams that benefit from the local loopback HLS proxy
  /// (extensionless URLs or hosts requiring Referer/Origin headers or PNG header stripping).
  static bool needsLocalProxy(String url, String type) {
    if (type != 'hls') return false;
    final lower = url.toLowerCase();
    if (lower.contains('planetaryodyssey.xyz') ||
        lower.contains('ngcloud.app') ||
        lower.contains('doomsday.mom') ||
        lower.contains('hscow.com') ||
        lower.contains('fcxmb.com') ||
        lower.contains('vixsrc.to')) {
      return true;
    }
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? '';
    return !path.endsWith('.m3u8');
  }

  Future<String> buildProxyUrl(
    String upstreamUrl, {
    Map<String, String>? headers,
    String preferredAudioLang = '',
    int? lockedHeight,
    int minAutoHeight = 0,
  }) async {
    await _ensureStarted();
    final port = _server!.port;
    final id = _register(
      upstreamUrl,
      Map<String, String>.from(headers ?? const {}),
      preferredAudioLang: preferredAudioLang,
      lockedHeight: lockedHeight,
      minAutoHeight: minAutoHeight,
    );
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
    final rawLines = res.body.split(RegExp(r'\r?\n'));
    final isMaster = rawLines.any((l) => l.trim().startsWith('#EXT-X-STREAM-INF'));

    // Collect master variants to optionally lock resolution or drop low SD (<minAutoHeight)
    final filteredLines = <String>[];
    if (isMaster && (target.lockedHeight != null || target.minAutoHeight > 0)) {
      final headerLines = <String>[];
      final variants = <({String infLine, String uriLine, int height, int bandwidth})>[];

      for (int i = 0; i < rawLines.length; i++) {
        final trimmed = rawLines[i].trim();
        if (trimmed.startsWith('#EXT-X-STREAM-INF')) {
          String? uriLine;
          int nextIdx = i;
          for (int j = i + 1; j < rawLines.length; j++) {
            final cand = rawLines[j].trim();
            if (cand.isEmpty) continue;
            if (!cand.startsWith('#')) {
              uriLine = cand;
              nextIdx = j;
            }
            break;
          }
          if (uriLine != null) {
            final resMatch =
                RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false).firstMatch(trimmed);
            final bwMatch =
                RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false).firstMatch(trimmed);
            final w = resMatch != null ? int.tryParse(resMatch.group(1)!) ?? 0 : 0;
            final h = resMatch != null ? int.tryParse(resMatch.group(2)!) ?? 0 : 0;
            final height = (w >= 3400 || h >= 2000)
                ? 2160
                : (w >= 1800 || h >= 1000)
                    ? 1080
                    : (w >= 1200 || h >= 700)
                        ? 720
                        : h;
            final bw = bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
            variants.add((infLine: trimmed, uriLine: uriLine, height: height, bandwidth: bw));
            i = nextIdx;
            continue;
          }
        }
        headerLines.add(rawLines[i]);
      }

      List<({String infLine, String uriLine, int height, int bandwidth})> kept = variants;
      if (variants.isNotEmpty) {
        if (target.lockedHeight != null) {
          final want = target.lockedHeight!;
          final exact = variants.where((v) => v.height == want).toList();
          if (exact.isNotEmpty) {
            exact.sort((a, b) => b.bandwidth.compareTo(a.bandwidth));
            kept = [exact.first];
          } else {
            final gte = variants.where((v) => v.height >= want).toList();
            if (gte.isNotEmpty) {
              gte.sort((a, b) {
                final cmpH = a.height.compareTo(b.height);
                return cmpH != 0 ? cmpH : b.bandwidth.compareTo(a.bandwidth);
              });
              kept = [gte.first];
            } else {
              final sorted = [...variants]..sort((a, b) {
                  final cmpH = b.height.compareTo(a.height);
                  return cmpH != 0 ? cmpH : b.bandwidth.compareTo(a.bandwidth);
                });
              kept = [sorted.first];
            }
          }
        } else if (target.minAutoHeight > 0 &&
            variants.any((v) => v.height >= target.minAutoHeight)) {
          kept = variants
              .where((v) => v.height == 0 || v.height >= target.minAutoHeight)
              .toList();
        }
      }

      filteredLines.addAll(headerLines);
      for (final v in kept) {
        filteredLines.add(v.infLine);
        filteredLines.add(v.uriLine);
      }
    } else {
      filteredLines.addAll(rawLines);
    }

    final out = StringBuffer();
    bool nextLineIsVariant = false;

    // Determine if master playlist has an audio track matching preferredAudioLang (e.g. 'ko' -> 'kor'/'Korean')
    final prefLang = target.preferredAudioLang.trim().toLowerCase();
    bool matchesPrefAudio(String line) {
      if (prefLang.isEmpty) return false;
      final low = line.toLowerCase();
      switch (prefLang) {
        case 'ko':
          return low.contains('language="kor"') || low.contains('language="ko"') || low.contains('name="korean"');
        case 'en':
          return low.contains('language="eng"') || low.contains('language="en"') || low.contains('name="english"');
        case 'ja':
          return low.contains('language="jpn"') || low.contains('language="ja"') || low.contains('name="japanese"');
        case 'zh':
        case 'cn':
          return low.contains('language="chi"') || low.contains('language="zho"') || low.contains('name="chinese"');
        case 'id':
          return low.contains('language="ind"') || low.contains('language="id"') || low.contains('name="indonesian"');
        default:
          return false;
      }
    }

    final hasMatchingAudio = prefLang.isNotEmpty &&
        filteredLines.any((l) => l.trim().startsWith('#EXT-X-MEDIA:TYPE=AUDIO') && matchesPrefAudio(l));

    for (final rawLine in filteredLines) {
      var line = rawLine.trim();
      if (line.isEmpty) {
        out.writeln();
        continue;
      }
      // STRIP embedded HLS subtitle tracks (e.g. VixSrc Italian/English) so ExoPlayer NEVER renders dual subs!
      if (line.startsWith('#EXT-X-MEDIA:') && line.contains('TYPE=SUBTITLES')) {
        continue;
      }
      if (line.startsWith('#')) {
        if (line.startsWith('#EXT-X-STREAM-INF')) {
          nextLineIsVariant = true;
          line = line.replaceAll(RegExp(r',?SUBTITLES="[^"]*"'), '');
        }
        // Force original language audio (e.g. Korean on K-Dramas, English on Hollywood) as DEFAULT=YES
        if (hasMatchingAudio && line.startsWith('#EXT-X-MEDIA:TYPE=AUDIO')) {
          final isMatch = matchesPrefAudio(line);
          line = line
              .replaceAll(RegExp(r'DEFAULT=(?:YES|NO)'), 'DEFAULT=${isMatch ? 'YES' : 'NO'}')
              .replaceAll(RegExp(r'AUTOSELECT=(?:YES|NO)'), 'AUTOSELECT=${isMatch ? 'YES' : 'NO'}');
        }
        if (line.contains('URI="')) {
          final rewritten = line.replaceAllMapped(
            RegExp(r'URI="([^"]+)"'),
            (m) {
              final resolved = baseUri.resolve(m.group(1)!).toString();
              final childId = _register(
                resolved,
                target.headers,
                preferredAudioLang: target.preferredAudioLang,
              );
              final isPlaylist = line.contains('TYPE=AUDIO') ||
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
      final childId = _register(
        resolved,
        target.headers,
        preferredAudioLang: target.preferredAudioLang,
      );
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
    Uint8List? cleanBytes;
    int lastStatus = HttpStatus.serviceUnavailable;

    final segHeaders = Map<String, String>.from(target.headers);
    segHeaders['Cache-Control'] = 'no-cache';
    segHeaders['Pragma'] = 'no-cache';

    final isPngWrappedHost = target.url.toLowerCase().contains('planetaryodyssey.xyz');

    if (!isPngWrappedHost) {
      final rangeHeader = req.headers.value(HttpHeaders.rangeHeader);
      int lastIoStatus = HttpStatus.serviceUnavailable;
      for (int attempt = 0; attempt < 3; attempt++) {
        try {
          final upReq = await _ioClient
              .getUrl(Uri.parse(target.url))
              .timeout(const Duration(seconds: 12));
          segHeaders.forEach((k, v) => upReq.headers.set(k, v));
          if (rangeHeader != null && rangeHeader.isNotEmpty) {
            upReq.headers.set(HttpHeaders.rangeHeader, rangeHeader);
          }
          if (attempt > 0) {
            upReq.headers.set(HttpHeaders.connectionHeader, 'close');
          }
          final upRes = await upReq.close().timeout(const Duration(seconds: 25));
          lastIoStatus = upRes.statusCode;
          if (upRes.statusCode >= 500 && attempt < 2) {
            await upRes.drain<void>().catchError((_) {});
            await Future.delayed(Duration(milliseconds: 220 * (attempt + 1)));
            continue;
          }
          if (upRes.statusCode != HttpStatus.ok &&
              upRes.statusCode != HttpStatus.partialContent) {
            await upRes.drain<void>().catchError((_) {});
            req.response.statusCode = upRes.statusCode;
            await req.response.close();
            return;
          }
          req.response.statusCode = upRes.statusCode;
          req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
          if (upRes.contentLength >= 0) {
            req.response.headers.set(HttpHeaders.contentLengthHeader, upRes.contentLength);
          }
          final cr = upRes.headers.value(HttpHeaders.contentRangeHeader);
          if (cr != null && cr.isNotEmpty) {
            req.response.headers.set(HttpHeaders.contentRangeHeader, cr);
          }
          try {
            await upRes.pipe(req.response);
          } catch (_) {
            // Client aborted or seeked mid-segment; swallow safely
            try {
              await req.response.close();
            } catch (_) {}
          }
          return;
        } catch (_) {
          if (attempt < 2) {
            await Future.delayed(Duration(milliseconds: 250 * (attempt + 1)));
          }
        }
      }
      req.response.statusCode = lastIoStatus;
      await req.response.close();
      return;
    }

    // Retry up to 6 times if Nova CDN returns a 72-byte dummy WebP decoy or transient 5xx/timeout.
    for (int attempt = 0; attempt < 6; attempt++) {
      try {
        final attemptHeaders = Map<String, String>.from(segHeaders);
        if (attempt > 0) {
          attemptHeaders['Connection'] = 'close';
        }
        final res = await _client
            .get(Uri.parse(target.url), headers: attemptHeaders)
            .timeout(const Duration(seconds: 12));
        lastStatus = res.statusCode;
        if (res.statusCode != 200) {
          if (attempt < 5) {
            await Future.delayed(Duration(milliseconds: 250 * (attempt + 1)));
            continue;
          }
          break;
        }

        final raw = res.bodyBytes;

        final tsOffset = _findMpegTsOffset(raw);
        if (tsOffset < 0) {
          // 72-byte dummy WebP decoy from Nova CDN edge -> retry with backoff, NEVER poison ExoPlayer!
          lastStatus = HttpStatus.serviceUnavailable;
          if (attempt < 5) {
            await Future.delayed(Duration(milliseconds: 280 * (attempt + 1)));
            continue;
          }
          break;
        }

        // Strip BOTH leading PNG/WebP header (64B) AND trailing PNG IEND footer (16B)
        // so the segment is an exact multiple of 188-byte MPEG-TS packets.
        final remaining = raw.length - tsOffset;
        final alignedLen = (remaining ~/ 188) * 188;
        if (alignedLen >= 188) {
          cleanBytes = Uint8List.sublistView(raw, tsOffset, tsOffset + alignedLen);
          break;
        }
      } catch (_) {
        if (attempt < 5) {
          await Future.delayed(Duration(milliseconds: 300 * (attempt + 1)));
        }
      }
    }

    if (cleanBytes == null || cleanBytes.isEmpty) {
      req.response.statusCode = lastStatus;
      await req.response.close();
      return;
    }

    req.response.statusCode = HttpStatus.ok;
    req.response.headers.set(HttpHeaders.contentTypeHeader, 'video/mp2t');
    req.response.headers.set(HttpHeaders.contentLengthHeader, cleanBytes.length);
    req.response.add(cleanBytes);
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

  /// Returns byte offset of the first valid 188-byte MPEG-TS packet, or -1 if no TS sync found.
  static int _findMpegTsOffset(Uint8List bytes) {
    if (bytes.length < 377) return -1;
    if (bytes[0] == 0x47 && bytes[188] == 0x47 && bytes[376] == 0x47) return 0;
    final limit = bytes.length - 377 < 4096 ? bytes.length - 377 : 4096;
    for (int i = 1; i < limit; i++) {
      if (bytes[i] == 0x47 && bytes[i + 188] == 0x47 && bytes[i + 376] == 0x47) {
        return i;
      }
    }
    return -1;
  }
}

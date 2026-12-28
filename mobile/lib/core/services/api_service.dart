import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:pointycastle/export.dart' as pc;
import '../../models/media_item.dart';
import '../constants/app_constants.dart';

class ApiService {
  static int _tmdbKeyIndex = 0;
  static List<MediaItem>? _cachedDubIndo;
  static List<String>? _cachedIndomaxMirrors;
  static DateTime? _indomaxMirrorsExpiry;

  static const String _websiteMirrorsUrl =
      'https://raw.githubusercontent.com/Asm0d3usX/CloudX/builds/Website.json';

  /// Pure-Dart Dean Edwards P.A.C.K.E.R unpacker (matches api/_cloudxCore.js).
  static String unpackPacker(String html) {
    if (html.isEmpty || !html.contains('eval(function(p,a,c,k,e,')) return '';
    final regex = RegExp(
      r"eval\(function\(p,a,c,k,e,[dr]\)\{[\s\S]*?\}\('([\s\S]*?)',\s*(\d+)\s*,\s*(\d+)\s*,\s*'([\s\S]*?)'\.split\('\|'\)",
    );
    final outputs = <String>[];

    for (final match in regex.allMatches(html)) {
      try {
        final p = match
            .group(1)!
            .replaceAll(r"\'", "'")
            .replaceAll(r'\\', r'\');
        final radix = int.tryParse(match.group(2)!) ?? 0;
        final count = int.tryParse(match.group(3)!) ?? 0;
        if (radix < 2 || radix > 62 || count <= 0 || count > 50000) continue;
        final keywords = match.group(4)!.split('|');

        String encodeBase(int n) {
          final prefix = n < radix ? '' : encodeBase(n ~/ radix);
          final rem = n % radix;
          final ch = rem > 35
              ? String.fromCharCode(rem + 29)
              : rem.toRadixString(36);
          return '$prefix$ch';
        }

        final dict = <String, String>{};
        for (int i = count - 1; i >= 0; i--) {
          final token = encodeBase(i);
          final kw = i < keywords.length ? keywords[i] : '';
          dict[token] = kw.isNotEmpty ? kw : token;
        }

        outputs.add(
          p.replaceAllMapped(
            RegExp(r'\b\w+\b'),
            (m) => dict[m.group(0)!] ?? m.group(0)!,
          ),
        );
      } catch (_) {}
    }
    return outputs.join('\n');
  }

  /// Normalizes legacy StreamHG/HGCloud/StreamWish/PlayerWish/DHCPlay/short.icu embed URLs
  /// to `imaxstreams.net/e/<id>` (matches `api/_cloudxCore.js`).
  static String? normalizeCloudXEmbedUrl(String rawUrl) {
    var u = rawUrl.trim();
    if (u.startsWith('//')) u = 'https:$u';
    if (!u.startsWith('http')) return null;

    final parsed = Uri.tryParse(u);
    if (parsed == null || (parsed.scheme != 'http' && parsed.scheme != 'https')) {
      return null;
    }
    if (parsed.userInfo.isNotEmpty) return null;

    final host = parsed.host.toLowerCase();
    const legacyPrefixes = [
      'hgcloud.',
      'hglink.',
      'streamwish.',
      'playerwish.',
      'dhcplay.',
    ];
    final isLegacyImax = host == 'short.icu' ||
        host.endsWith('.short.icu') ||
        legacyPrefixes.any((p) => host.startsWith(p) || host.contains('.$p'));

    if (isLegacyImax) {
      final path = parsed.path.replaceFirst(
        RegExp(r'^/(d|download|file|f|v|embed)/'),
        '/e/',
      );
      return parsed.replace(scheme: 'https', host: 'imaxstreams.net', path: path).toString();
    }

    if (host.contains('imaxstreams') &&
        RegExp(r'^/(d|download|file|f|v|embed)/').hasMatch(parsed.path)) {
      final path = parsed.path.replaceFirst(
        RegExp(r'^/(d|download|file|f|v|embed)/'),
        '/e/',
      );
      return parsed.replace(path: path).toString();
    }

    return parsed.toString();
  }

  static Future<List<String>> _getIndomaxMirrors() async {
    final now = DateTime.now();
    if (_cachedIndomaxMirrors != null &&
        _indomaxMirrorsExpiry != null &&
        now.isBefore(_indomaxMirrorsExpiry!)) {
      return _cachedIndomaxMirrors!;
    }

    final mirrors = <String>[
      'https://akses16.indomax21.xyz',
      'https://idmxl.ink',
    ];
    try {
      final res = await http
          .get(
            Uri.parse(_websiteMirrorsUrl),
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final json = jsonDecode(res.body);
        if (json is Map && json['indomax'] is List) {
          for (final item in json['indomax'] as List) {
            if (item is String && item.startsWith('https://')) {
              final clean = item.replaceAll(RegExp(r'/+$'), '');
              if (clean.isNotEmpty && !mirrors.contains(clean)) {
                mirrors.insert(0, clean);
              }
            }
          }
        }
      }
    } catch (_) {}

    _cachedIndomaxMirrors = mirrors;
    _indomaxMirrorsExpiry = now.add(const Duration(minutes: 10));
    return mirrors;
  }

  static final RegExp _spamRegex = RegExp(
    r'\+?\d[\d\-\s]{7,}|1-888|1-800|ticket\s*\+|call\s*now|celebrity roast',
    caseSensitive: false,
  );

  static const List<String> _indoMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun',
    'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des',
  ];

  static String _todayIso() => DateTime.now().toIso8601String().substring(0, 10);

  static String _pastIso(int daysAgo) =>
      DateTime.now().subtract(Duration(days: daysAgo)).toIso8601String().substring(0, 10);

  /// Returns true when `dateStr` (`YYYY-MM-DD`) falls inclusively within `[minDate, maxDate]`.
  static bool isRecentReleaseDate(String dateStr, String minDate, String maxDate) {
    final clean = dateStr.trim();
    if (clean.length < 10) return false;
    final d = clean.substring(0, 10);
    return d.compareTo(minDate) >= 0 && d.compareTo(maxDate) <= 0;
  }

  /// Interleaves two media lists 1:1, deduplicating by `mediaType_id` up to `limit`.
  static List<MediaItem> interleaveMediaLists(
    List<MediaItem> primary,
    List<MediaItem> secondary, {
    int limit = 20,
  }) {
    final out = <MediaItem>[];
    final seen = <String>{};
    final maxLen = primary.length > secondary.length ? primary.length : secondary.length;
    for (int i = 0; i < maxLen && out.length < limit; i++) {
      if (i < primary.length) {
        final item = primary[i];
        if (seen.add('${item.mediaType}_${item.id}')) {
          out.add(item);
        }
      }
      if (out.length >= limit) break;
      if (i < secondary.length) {
        final item = secondary[i];
        if (seen.add('${item.mediaType}_${item.id}')) {
          out.add(item);
        }
      }
    }
    return out;
  }

  static String formatIndoMonthBadge(String dateStr, {String fallback = 'ID'}) {
    if (dateStr.length < 7) return fallback;
    final year = dateStr.substring(0, 4);
    final monthIdx = int.tryParse(dateStr.substring(5, 7)) ?? 0;
    if (monthIdx < 1 || monthIdx > 12) return year.isNotEmpty ? year : fallback;
    return '${_indoMonths[monthIdx - 1]} $year';
  }

  static bool isBrokenHost(String? url) {
    if (url == null || url.isEmpty) return true;
    final lower = url.toLowerCase();
    return lower.contains('cdnsync.cloud') ||
        lower.contains('uvideoweb') ||
        lower.contains('hakunaymatata');
  }

  static bool _isCleanTmdbItem(Map<String, dynamic> raw, {bool allowUnreleased = false}) {
    final poster = (raw['poster_path'] as String?) ?? '';
    if (poster.isEmpty) return false;
    final title = ((raw['title'] ?? raw['name'] ?? '') as String).trim();
    if (title.isEmpty || _spamRegex.hasMatch(title)) return false;
    if (!allowUnreleased) {
      final rel = ((raw['release_date'] ?? raw['first_air_date'] ?? '') as String).trim();
      if (rel.isNotEmpty && rel.compareTo(_todayIso()) > 0) return false;
    }
    return true;
  }

  static Future<Map<String, dynamic>?> _tmdbGet(
    String endpoint, [
    Map<String, String>? params,
  ]) async {
    for (int attempt = 0; attempt < AppConstants.tmdbApiKeys.length; attempt++) {
      final key = AppConstants.tmdbApiKeys[
          (_tmdbKeyIndex + attempt) % AppConstants.tmdbApiKeys.length];
      final query = <String, String>{'api_key': key, ...?params};
      final uri = Uri.parse('${AppConstants.tmdbBaseUrl}$endpoint')
          .replace(queryParameters: query);
      try {
        final res = await http.get(uri).timeout(const Duration(seconds: 7));
        if (res.statusCode == 200) {
          return jsonDecode(res.body) as Map<String, dynamic>;
        }
        if (res.statusCode == 401 || res.statusCode == 429) {
          _tmdbKeyIndex++;
          continue;
        }
      } catch (e) {
        debugPrint('TMDB error $endpoint: $e');
      }
    }
    return null;
  }

  static Future<List<MediaItem>> getTrending({String timeWindow = 'week'}) async {
    final data = await _tmdbGet('/trending/all/$timeWindow', {'language': 'en-US'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => (r['media_type'] == 'movie' || r['media_type'] == 'tv') && _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, badge: 'Trending'))
        .toList();
  }

  static Future<List<MediaItem>> getTrendingToday() async {
    final day = await getTrending(timeWindow: 'day');
    if (day.length >= 10) return day;
    return getTrending(timeWindow: 'week');
  }

  static Future<List<MediaItem>> getTrendingMoviesToday() async {
    final data = await _tmdbGet('/trending/movie/day', {'language': 'en-US'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Trending'))
        .toList();
  }

  static Future<List<MediaItem>> getTrendingTVToday() async {
    final data = await _tmdbGet('/trending/tv/day', {'language': 'en-US'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Trending'))
        .toList();
  }

  static Future<List<MediaItem>> getOnTheAirTV() async {
    final today = _todayIso();
    final minDate = _pastIso(365);
    final res = await Future.wait([
      _tmdbGet('/discover/tv', {
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'without_genres': '10763,10764,10766,10767',
        'vote_count.gte': '15',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
      }),
      _tmdbGet('/discover/tv', {
        'with_networks': '213',
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'without_genres': '10763,10764,10766,10767',
        'vote_count.gte': '10',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
      }),
    ]);
    final seen = <String>{};
    final out = <MediaItem>[];
    final pairs = [
      (res[0], 'Series Terbaru'),
      (res[1], 'Netflix'),
    ];
    for (final (data, badge) in pairs) {
      for (final r in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        if (!_isCleanTmdbItem(r)) continue;
        final airDate = (r['first_air_date'] as String?) ?? '';
        if (!isRecentReleaseDate(airDate, minDate, today)) continue;
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: badge));
      }
    }
    out.sort((a, b) => b.popularity.compareTo(a.popularity));
    return out;
  }

  static Future<List<MediaItem>> getNowPlaying2026({int page = 1}) async {
    final today = _todayIso();
    final minDate = _pastIso(365);
    final year = DateTime.now().year;
    final res = await Future.wait([
      _tmdbGet('/movie/now_playing', {
        'language': 'en-US',
        'region': 'ID',
        'page': '$page',
      }),
      _tmdbGet('/discover/movie', {
        'primary_release_date.gte': _pastIso(150),
        'primary_release_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'en-US',
        'page': '$page',
      }),
    ]);

    final seen = <String>{};
    final out = <MediaItem>[];
    for (final data in res) {
      for (final r in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        if (!_isCleanTmdbItem(r)) continue;
        final relDate = (r['release_date'] as String?) ?? '';
        if (!isRecentReleaseDate(relDate, minDate, today)) continue;
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Bioskop $year'));
      }
    }
    out.sort((a, b) => b.popularity.compareTo(a.popularity));
    return out;
  }

  /// Mixed rail: newest releases (last 12 months) with high TMDB ratings (Movies + Series 1:1).
  static Future<List<MediaItem>> getLatestHighRatedMixed() async {
    final today = _todayIso();
    final minDate = _pastIso(365);
    final res = await Future.wait([
      _tmdbGet('/discover/movie', {
        'primary_release_date.gte': minDate,
        'primary_release_date.lte': today,
        'vote_average.gte': '7.2',
        'vote_count.gte': '150',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
      }),
      _tmdbGet('/discover/tv', {
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'without_genres': '10763,10764,10766,10767',
        'vote_average.gte': '7.5',
        'vote_count.gte': '30',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
      }),
    ]);

    final movies = ((res[0]?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) =>
            _isCleanTmdbItem(r) &&
            isRecentReleaseDate((r['release_date'] as String?) ?? '', minDate, today))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Top Film'))
        .toList()
      ..sort((a, b) {
        final cmp = b.rating.compareTo(a.rating);
        return cmp != 0 ? cmp : b.popularity.compareTo(a.popularity);
      });

    final series = ((res[1]?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) =>
            _isCleanTmdbItem(r) &&
            isRecentReleaseDate((r['first_air_date'] as String?) ?? '', minDate, today))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Top Series'))
        .toList()
      ..sort((a, b) {
        final cmp = b.rating.compareTo(a.rating);
        return cmp != 0 ? cmp : b.popularity.compareTo(a.popularity);
      });

    return interleaveMediaLists(movies, series, limit: 20);
  }

  static Future<List<MediaItem>> getPopularMovies({int page = 1}) async {
    final data = await _tmdbGet('/movie/popular', {'language': 'en-US', 'page': '$page'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Populer'))
        .toList();
  }

  static Future<List<MediaItem>> getTopRatedMovies({int page = 1}) async {
    final data = await _tmdbGet('/movie/top_rated', {'language': 'en-US', 'page': '$page'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Top Rated'))
        .toList();
  }

  static Future<List<MediaItem>> getMoviesByGenre(int genreId, {int page = 1}) async {
    final data = await _tmdbGet('/discover/movie', {
      'with_genres': '$genreId',
      'sort_by': 'popularity.desc',
      'language': 'en-US',
      'page': '$page',
    });
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie'))
        .toList();
  }

  static Future<List<MediaItem>> getNetflixGlobalSeries({int page = 1}) async {
    final today = _todayIso();
    final minDate = _pastIso(450);
    final data = await _tmdbGet('/discover/tv', {
      'with_networks': '213',
      'first_air_date.gte': minDate,
      'first_air_date.lte': today,
      'without_genres': '10763,10764,10766,10767',
      'vote_count.gte': '10',
      'sort_by': 'popularity.desc',
      'language': 'en-US',
      'page': '$page',
    });
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) =>
            _isCleanTmdbItem(r) &&
            isRecentReleaseDate((r['first_air_date'] as String?) ?? '', minDate, today))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Netflix'))
        .toList();
  }

  static Future<List<MediaItem>> getPopularTV({int page = 1}) async {
    final data = await _tmdbGet('/tv/popular', {'language': 'en-US', 'page': '$page'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Series'))
        .toList();
  }

  static Future<List<MediaItem>> getTopRatedTV({int page = 1}) async {
    final data = await _tmdbGet('/tv/top_rated', {'language': 'en-US', 'page': '$page'});
    final results = (data?['results'] as List?) ?? [];
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Top Series'))
        .toList();
  }

  static Future<List<MediaItem>> getIndoNetflixLatest() async {
    final today = _todayIso();
    final minDate = _pastIso(540); // 18 bulan terakhir, 100% dinamis

    final results = await Future.wait([
      _tmdbGet('/discover/movie', {
        'with_origin_country': 'ID',
        'with_watch_providers': '8',
        'watch_region': 'ID',
        'primary_release_date.gte': minDate,
        'primary_release_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
      _tmdbGet('/discover/movie', {
        'with_origin_country': 'ID',
        'with_watch_providers': '8',
        'watch_region': 'ID',
        'primary_release_date.gte': minDate,
        'primary_release_date.lte': today,
        'sort_by': 'primary_release_date.desc',
        'language': 'id-ID',
      }),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'ID',
        'with_watch_providers': '8',
        'watch_region': 'ID',
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'ID',
        'with_watch_providers': '8',
        'watch_region': 'ID',
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'sort_by': 'first_air_date.desc',
        'language': 'id-ID',
      }),
    ]);

    final seen = <String>{};
    final items = <Map<String, dynamic>>[];

    final discoverPairs = [
      (results[0]?['results'] as List?, 'movie'),
      (results[1]?['results'] as List?, 'movie'),
      (results[2]?['results'] as List?, 'tv'),
      (results[3]?['results'] as List?, 'tv'),
    ];
    for (final (list, mType) in discoverPairs) {
      for (final raw in (list ?? []).whereType<Map<String, dynamic>>()) {
        final id = (raw['id'] as num?)?.toInt() ?? 0;
        if (AppConstants.excludedIndoIds.contains(id)) continue;
        if (!_isCleanTmdbItem(raw)) continue;
        final vc = (raw['vote_count'] as num?)?.toInt() ?? 0;
        final pop = (raw['popularity'] as num?)?.toDouble() ?? 0.0;
        if (vc < 1 && pop < 1.5) continue;
        final key = '${mType}_$id';
        if (!seen.add(key)) continue;
        final rel = ((raw['release_date'] ?? raw['first_air_date'] ?? '') as String);
        items.add({
          'item': MediaItem.fromTmdbJson(
            raw,
            forcedType: mType,
            badge: 'Netflix ${formatIndoMonthBadge(rel)}',
            provider: 'netflix',
          ),
          'month': rel.length >= 7 ? rel.substring(0, 7) : '2025-01',
        });
      }
    }

    items.sort((a, b) {
      final ma = a['month'] as String;
      final mb = b['month'] as String;
      if (mb != ma) return mb.compareTo(ma);
      return (b['item'] as MediaItem).popularity.compareTo((a['item'] as MediaItem).popularity);
    });

    return items.map((e) => e['item'] as MediaItem).toList();
  }

  static Future<List<MediaItem>> getIndoBioskopLatest() async {
    final today = _todayIso();
    final minYear = '${DateTime.now().year - 1}';
    final res = await Future.wait([
      _tmdbGet('/discover/movie', {
        'with_origin_country': 'ID',
        'primary_release_date.gte': _pastIso(240),
        'primary_release_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
      _tmdbGet('/discover/movie', {
        'with_origin_country': 'ID',
        'primary_release_date.gte': '$minYear-01-01',
        'primary_release_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
    ]);

    final seen = <int>{};
    final out = <MediaItem>[];
    for (final data in res) {
      for (final raw in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        final id = (raw['id'] as num?)?.toInt() ?? 0;
        if (seen.contains(id) || AppConstants.excludedIndoIds.contains(id)) continue;
        if (!_isCleanTmdbItem(raw)) continue;
        if (((raw['vote_count'] as num?)?.toInt() ?? 0) < 1) continue;
        seen.add(id);
        final rel = (raw['release_date'] as String?) ?? '';
        out.add(MediaItem.fromTmdbJson(
          raw,
          forcedType: 'movie',
          badge: 'Bioskop ${formatIndoMonthBadge(rel)}',
        ));
      }
    }
    out.sort((a, b) {
      final ma = a.releaseDate.length >= 7 ? a.releaseDate.substring(0, 7) : '2025-01';
      final mb = b.releaseDate.length >= 7 ? b.releaseDate.substring(0, 7) : '2025-01';
      if (mb != ma) return mb.compareTo(ma);
      return b.popularity.compareTo(a.popularity);
    });
    return out;
  }

  static Future<List<MediaItem>> getIndoSeriesLatest() async {
    final today = _todayIso();
    final year = DateTime.now().year;
    final res = await Future.wait([
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'ID',
        'first_air_date.gte': '$year-01-01',
        'first_air_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'ID',
        'first_air_date.gte': '${year - 1}-01-01',
        'first_air_date.lte': today,
        'sort_by': 'popularity.desc',
        'language': 'id-ID',
      }),
    ]);

    final seen = <int>{};
    final out = <MediaItem>[];
    for (final data in res) {
      for (final raw in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        final id = (raw['id'] as num?)?.toInt() ?? 0;
        if (seen.contains(id) || AppConstants.excludedIndoIds.contains(id)) continue;
        if (!_isCleanTmdbItem(raw)) continue;
        if (((raw['vote_count'] as num?)?.toInt() ?? 0) < 1) continue;
        seen.add(id);
        final rel = (raw['first_air_date'] as String?) ?? '';
        out.add(MediaItem.fromTmdbJson(
          raw,
          forcedType: 'tv',
          badge: 'Series ${formatIndoMonthBadge(rel)}',
        ));
      }
    }
    out.sort((a, b) {
      final ma = a.releaseDate.length >= 7 ? a.releaseDate.substring(0, 7) : '2024-01';
      final mb = b.releaseDate.length >= 7 ? b.releaseDate.substring(0, 7) : '2024-01';
      if (mb != ma) return mb.compareTo(ma);
      return b.popularity.compareTo(a.popularity);
    });
    return out;
  }

  static Future<List<MediaItem>> getAnimeSeries() async {
    final data = await _tmdbGet('/discover/tv', {
      'with_genres': '16',
      'with_original_language': 'ja',
      'sort_by': 'popularity.desc',
      'language': 'en-US',
    });
    return ((data?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Anime'))
        .toList();
  }

  static Future<List<MediaItem>> getAnimeMovies() async {
    final data = await _tmdbGet('/discover/movie', {
      'with_genres': '16',
      'with_original_language': 'ja',
      'sort_by': 'popularity.desc',
      'language': 'en-US',
    });
    return ((data?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Anime Movie'))
        .toList();
  }

  /// Drakor viral minggu ini + populer dinamis dari TMDB
  static Future<List<MediaItem>> getKDrama() async {
    final res = await Future.wait([
      _tmdbGet('/trending/tv/week', {'language': 'en-US'}),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'KR',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
        'page': '1',
      }),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'KR',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
        'page': '2',
      }),
    ]);

    final seen = <String>{};
    final out = <MediaItem>[];

    // Utamakan drakor yang sedang trending global minggu ini
    for (final r in ((res[0]?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
      final lang = (r['original_language'] ?? '').toString().toLowerCase();
      final origins = (r['origin_country'] is List)
          ? (r['origin_country'] as List).map((e) => e.toString().toUpperCase()).toList()
          : const <String>[];
      if (lang != 'ko' && !origins.contains('KR')) continue;
      if (!_isCleanTmdbItem(r)) continue;
      final id = (r['id'] ?? '').toString();
      if (id.isEmpty || !seen.add(id)) continue;
      out.add(MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Drakor Viral'));
    }

    for (final data in [res[1], res[2]]) {
      for (final r in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        if (!_isCleanTmdbItem(r)) continue;
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'K-Drama'));
      }
    }
    return out;
  }

  /// Drakor on-going & rilisan terbaru (12 bulan terakhir, tanpa variety/talk) secara dinamis
  static Future<List<MediaItem>> getLatestKDrama() async {
    final today = _todayIso();
    final minDate = _pastIso(365);
    final res = await Future.wait([
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'KR',
        'with_original_language': 'ko',
        'first_air_date.gte': minDate,
        'air_date.gte': _pastIso(90),
        'air_date.lte': today,
        'without_genres': '10763,10764,10766,10767',
        'sort_by': 'popularity.desc',
        'language': 'en-US',
      }),
      _tmdbGet('/discover/tv', {
        'with_origin_country': 'KR',
        'with_original_language': 'ko',
        'first_air_date.gte': minDate,
        'first_air_date.lte': today,
        'without_genres': '10763,10764,10766,10767',
        'sort_by': 'popularity.desc',
        'vote_count.gte': '5',
        'language': 'en-US',
      }),
    ]);

    final seen = <String>{};
    final out = <MediaItem>[];
    for (final data in res) {
      for (final r in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        if (!_isCleanTmdbItem(r)) continue;
        final airDate = (r['first_air_date'] as String?) ?? '';
        if (!isRecentReleaseDate(airDate, minDate, today)) continue;
        final id = (r['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        out.add(MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Drakor Terbaru'));
      }
    }
    out.sort((a, b) => b.popularity.compareTo(a.popularity));
    return out;
  }

  static Future<List<MediaItem>> getKoreanMoviesPopular() async {
    final data = await _tmdbGet('/discover/movie', {
      'with_origin_country': 'KR',
      'primary_release_date.gte': _pastIso(730),
      'primary_release_date.lte': _todayIso(),
      'sort_by': 'popularity.desc',
      'language': 'en-US',
    });
    return ((data?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'movie', badge: 'Film Korea'))
        .toList();
  }

  static Future<List<MediaItem>> getRecommendedKDrama() async {
    final data = await _tmdbGet('/discover/tv', {
      'with_original_language': 'ko',
      'sort_by': 'vote_average.desc',
      'vote_count.gte': '150',
      'language': 'en-US',
    });
    return ((data?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'Rekomendasi'))
        .toList();
  }

  static Future<List<MediaItem>> getCDrama() async {
    final data = await _tmdbGet('/discover/tv', {
      'with_origin_country': 'CN',
      'sort_by': 'popularity.desc',
      'language': 'en-US',
    });
    return ((data?['results'] as List?) ?? [])
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: 'tv', badge: 'C-Drama'))
        .toList();
  }

  static List<MediaItem>? _cachedMarvel;

  /// Koleksi lengkap Marvel Studios live-action (3 halaman paralel: 54 film, termasuk seluruh MCU + Avengers terbaru)
  static Future<List<MediaItem>> getMarvelCollection() async {
    if (_cachedMarvel != null && _cachedMarvel!.isNotEmpty) {
      return _cachedMarvel!;
    }
    final today = _todayIso();
    final res = await Future.wait([
      for (int p = 1; p <= 3; p++)
        _tmdbGet('/discover/movie', {
          'with_companies': '420',
          'without_genres': '99,16',
          'vote_count.gte': '200',
          'primary_release_date.lte': today,
          'sort_by': 'primary_release_date.desc',
          'language': 'en-US',
          'page': '$p',
        }),
    ]);

    final seen = <String>{};
    final list = <MediaItem>[];
    for (final data in res) {
      for (final d in ((data?['results'] as List?) ?? []).whereType<Map<String, dynamic>>()) {
        if (!_isCleanTmdbItem(d)) continue;
        final id = (d['id'] ?? '').toString();
        if (id.isEmpty || !seen.add(id)) continue;
        list.add(MediaItem.fromTmdbJson(d, forcedType: 'movie', badge: 'Marvel'));
      }
    }
    list.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
    if (list.isNotEmpty) {
      _cachedMarvel = list;
    }
    return list;
  }

  /// Returns true if `bytes` contains three consecutive 188-byte MPEG-TS `0x47` sync bytes.
  static bool hasValidMpegTsSync(Uint8List bytes) {
    if (bytes.length < 377) return false;
    final limit = bytes.length - 377 < 4096 ? bytes.length - 377 : 4096;
    for (int i = 0; i <= limit; i++) {
      if (bytes[i] == 0x47 && bytes[i + 188] == 0x47 && bytes[i + 376] == 0x47) {
        return true;
      }
    }
    return false;
  }

  /// Maps CinemaScope (e.g. `1920x800`) and standard video dimensions to canonical height buckets.
  static int effectiveResolutionHeight(int width, int height) {
    if (width >= 3400 || height >= 2000) return 2160;
    if (width >= 1800 || height >= 1000) return 1080;
    if (width >= 1200 || height >= 700) return 720;
    if (width >= 800 || height >= 460) return 480;
    if (width >= 500 || height >= 340) return 360;
    return height;
  }

  static String qualityLabelFromDimensions(int width, int height, {String fallback = 'HD'}) {
    final eff = effectiveResolutionHeight(width, height);
    if (eff >= 2000) return '4K';
    if (eff >= 1000) return '1080p';
    if (eff >= 700) return '720p';
    if (eff >= 460) return '480p';
    if (eff >= 340) return '360p';
    return fallback;
  }

  /// Pure-Dart H.264 SPS parser for MPEG-TS segments (including PNG-prefixed segments).
  static ({int width, int height})? detectH264ResolutionFromTs(Uint8List bytes) {
    if (bytes.length < 377) return null;
    var off = -1;
    final limit = bytes.length - 377 < 4096 ? bytes.length - 377 : 4096;
    for (int i = 0; i <= limit; i++) {
      if (bytes[i] == 0x47 && bytes[i + 188] == 0x47 && bytes[i + 376] == 0x47) {
        off = i;
        break;
      }
    }
    if (off < 0) return null;

    final byPid = <int, List<int>>{};
    final end = (off + 131072) < bytes.length ? (off + 131072) : bytes.length;
    for (int p = off; p + 188 <= end; p += 188) {
      if (bytes[p] != 0x47) continue;
      final pid = ((bytes[p + 1] & 0x1F) << 8) | bytes[p + 2];
      if (pid == 0 || pid == 17 || pid == 0x1000) continue;
      final afc = (bytes[p + 3] >> 4) & 3;
      var idx = p + 4;
      if (afc == 2 || afc == 3) {
        if (idx >= p + 188) continue;
        idx += 1 + bytes[idx];
      }
      if ((afc == 1 || afc == 3) && idx < p + 188) {
        byPid.putIfAbsent(pid, () => <int>[]).addAll(bytes.sublist(idx, p + 188));
      }
    }

    for (final buf in byPid.values) {
      final len = buf.length;
      for (int i = 0; i + 10 < len; i++) {
        if (buf[i] == 0x00 && buf[i + 1] == 0x00 && buf[i + 2] == 0x01) {
          final nal = buf[i + 3];
          if ((nal & 0x1F) == 7) {
            final spsEnd = (i + 68) < len ? (i + 68) : len;
            final dims = _parseH264Sps(buf.sublist(i + 4, spsEnd));
            if (dims != null) return dims;
          }
          i += 2;
        }
      }
    }
    return null;
  }

  static ({int width, int height})? _parseH264Sps(List<int> raw) {
    try {
      final clean = <int>[];
      for (int i = 0; i < raw.length; i++) {
        if (i + 2 < raw.length && raw[i] == 0 && raw[i + 1] == 0 && raw[i + 2] == 3) {
          clean.add(0);
          clean.add(0);
          i += 2;
        } else {
          clean.add(raw[i]);
        }
      }
      final br = _H264BitReader(clean);
      final profileIdc = br.readBits(8);
      br.readBits(8); // constraints
      br.readBits(8); // level_idc
      br.readUe(); // seq_parameter_set_id

      const highProfiles = {100, 110, 122, 244, 44, 83, 86, 118, 128, 138, 139, 134, 135};
      if (highProfiles.contains(profileIdc)) {
        final chromaFormatIdc = br.readUe();
        if (chromaFormatIdc == 3) br.readBit();
        br.readUe(); // bit_depth_luma_minus8
        br.readUe(); // bit_depth_chroma_minus8
        br.readBit(); // qpprime_y_zero_transform_bypass_flag
        if (br.readBit() == 1) {
          final count = chromaFormatIdc != 3 ? 8 : 12;
          for (int idx = 0; idx < count; idx++) {
            if (br.readBit() == 1) {
              final size = idx < 6 ? 16 : 64;
              var last = 8;
              var next = 8;
              for (int j = 0; j < size; j++) {
                if (next != 0) {
                  next = (last + br.readSe() + 256) % 256;
                }
                last = next == 0 ? last : next;
              }
            }
          }
        }
      }

      br.readUe(); // log2_max_frame_num_minus4
      final pocType = br.readUe();
      if (pocType == 0) {
        br.readUe(); // log2_max_pic_order_cnt_lsb_minus4
      } else if (pocType == 1) {
        br.readBit();
        br.readSe();
        br.readSe();
        final nRef = br.readUe();
        if (nRef > 256) return null;
        for (int i = 0; i < nRef; i++) {
          br.readSe();
        }
      }
      br.readUe(); // max_num_ref_frames
      br.readBit(); // gaps_in_frame_num_value_allowed_flag
      final picWInMbs = br.readUe() + 1;
      final picHInMapUnits = br.readUe() + 1;
      final frameMbsOnly = br.readBit();
      if (frameMbsOnly == 0) br.readBit();
      br.readBit(); // direct_8x8_inference_flag
      var cl = 0, cr = 0, ct = 0, cb = 0;
      if (br.readBit() == 1) {
        cl = br.readUe();
        cr = br.readUe();
        ct = br.readUe();
        cb = br.readUe();
      }
      final w = picWInMbs * 16 - (cl + cr) * 2;
      final h = (2 - frameMbsOnly) * picHInMapUnits * 16 - (ct + cb) * 2;
      if (w >= 160 && w <= 4096 && h >= 120 && h <= 2160) {
        return (width: w, height: h);
      }
    } catch (_) {}
    return null;
  }

  static Future<List<MediaItem>> getSimilarMedia(String id, String mediaType) async {
    final type = mediaType == 'tv' ? 'tv' : 'movie';
    var data = await _tmdbGet('/$type/$id/recommendations', {'language': 'en-US', 'page': '1'});
    var results = (data?['results'] as List?) ?? [];
    if (results.isEmpty) {
      data = await _tmdbGet('/$type/$id/similar', {'language': 'en-US', 'page': '1'});
      results = (data?['results'] as List?) ?? [];
    }
    return results
        .whereType<Map<String, dynamic>>()
        .where((r) => _isCleanTmdbItem(r))
        .take(15)
        .map((r) => MediaItem.fromTmdbJson(r, forcedType: type, badge: type == 'tv' ? 'Series' : 'Film'))
        .toList();
  }

  static Future<MediaItem?> getDetails(String id, String mediaType) async {
    final type = mediaType == 'tv' ? 'tv' : 'movie';
    final d = await _tmdbGet('/$type/$id', {'language': 'en-US'});
    if (d == null || d['id'] == null) return null;
    return MediaItem.fromTmdbJson(d, forcedType: type);
  }

  static Future<List<EpisodeItem>> getSeasonEpisodes(String tvId, int seasonNumber) async {
    final d = await _tmdbGet('/tv/$tvId/season/$seasonNumber', {'language': 'en-US'});
    final eps = (d?['episodes'] as List?) ?? [];
    return eps
        .whereType<Map<String, dynamic>>()
        .map((e) => EpisodeItem.fromTmdbJson(e, seasonNumber))
        .toList();
  }

  static Future<dynamic> _fetchStaticJson(String filename) async {
    final urls = [
      'https://raw.githubusercontent.com/bagaskaradf2/McMovie/main/public/data/$filename',
      '${AppConstants.baseApiUrl}/data/$filename',
    ];
    for (final rawUrl in urls) {
      try {
        final uri = Uri.parse(rawUrl);
        final headers = rawUrl.startsWith(AppConstants.baseApiUrl)
            ? AppConstants.apiHeaders
            : const {'User-Agent': 'Mozilla/5.0'};
        final res = await http.get(uri, headers: headers).timeout(const Duration(seconds: 8));
        if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
          return jsonDecode(res.body);
        }
      } catch (e) {
        debugPrint('Static JSON error $filename ($rawUrl): $e');
      }
    }
    return null;
  }

  static String _cleanDubTitle(String raw) {
    var c = raw.replaceAll(RegExp(r'[\u200B-\u200D\uFEFF\u2060]'), '');
    c = c.replaceAll(
      RegExp(r'\b(dub\s*indo(?:nesia)?|dubbing\s*indo+nesia|indo+\s*dub|sub\s*indo|bahasa\s*indo+nesia|dubb\s*indo+nesia|by\s*@\S+)\b', caseSensitive: false),
      '',
    );
    c = c.replaceAll(RegExp(r'\[\s*(1080p|720p|480p|hd|web-dl|blu\s*ray|remastered)\s*\]', caseSensitive: false), '');
    c = c.replaceAll(RegExp(r'\b(1080p|720p|480p|hd|web-dl|blu\s*ray|remastered|full\s*movie)\b', caseSensitive: false), '');
    c = c.replaceAll(RegExp(r'^[\-_–—:.,\s]+|[\-_–—:.,\s]+$'), '');
    c = c.replaceAll(RegExp(r'\s+'), ' ').trim();
    return c.isNotEmpty ? c : raw;
  }

  static String _extractDubSeriesBase(String raw) {
    var s = raw.replaceAll(RegExp(r'[\u200B-\u200D\uFEFF\u2060]'), '');
    s = s.replaceAll(RegExp(r'\[[^\]]*\]'), ' ');
    s = s.replaceAll(RegExp(r'\(\s*(?:s\d{1,2}|season\s*\d+|musim\s*\d+|book[^)]*|dub[^)]*|bahasa[^)]*|\d{4}|\s*)\)', caseSensitive: false), ' ');
    s = s.replaceAll(RegExp(r'\s*[-–—|:]?\s*\b(?:s\d{1,2}\s*[-.]?\s*e\d{1,3}|s\d{1,2}\b|season\s*\d+|musim\s*\d+|episode\b|eps\.?\b|ep\.?\s*\d+|bagian\s*\d+|part\s*\d+|vol\.?\s*\d+)[\s\S]*$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s*[-–—|:]?\s*\b(?:dub\s*indo(?:nesia)?|dubbing\s*(?:bahasa\s*)?indo(?:nesia)?|dubb\s*indo(?:nesia)?|indo+\s*dub|bahasa\s*indo(?:nesia)?|dub\s*malay|sub\s*indo|jalur\s*audio)\b[\s\S]*$', caseSensitive: false), '');
    s = s.replaceAll(RegExp(r'\s*[-–—#]\s*\d{1,3}\s*$'), '');
    s = s.replaceAll(RegExp(r'\b(1080p|720p|480p|hd|web-dl|bluray|blu\s*ray|remastered|tamat|end|complete[d]?|full\s*movie|pilot|rtv)\b', caseSensitive: false), ' ');
    s = s.replaceAll(RegExp(r'''^['"`\-_–—:.,|/\s]+|['"`\-_–—:.,|/\s]+$'''), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    final lower = s.toLowerCase();
    if (lower.startsWith('spongebob')) return 'SpongeBob SquarePants';
    if (lower.startsWith('avatar the legend of aang')) return 'Avatar: The Last Airbender';
    if (lower.startsWith('the legend of korra')) return 'The Legend of Korra';
    if (lower.startsWith('courage')) return 'Courage the Cowardly Dog';
    if (lower.startsWith('we bare bears')) return 'We Bare Bears';
    if (lower.startsWith('cars toon')) return "Cars Toon: Mater's Tall Tales";
    if (lower.startsWith('kera sakti')) return 'Journey to the West';
    if (lower.startsWith('ksatria baja hitam rx')) return 'Kamen Rider Black RX';
    if (lower.startsWith('omar')) return 'Omar';
    if (lower.startsWith('squid game, the challenge') || lower.startsWith('squid game the challenge')) {
      return 'Squid Game: The Challenge';
    }
    if (lower.startsWith('marvel ultimate spider')) return 'Ultimate Spider-Man';
    if (lower.startsWith('transformers prime')) return 'Transformers: Prime';
    return s;
  }

  static Future<String?> _resolveDubPlayableUrl(String rawUrl) async {
    if (isBrokenHost(rawUrl)) return null;
    if (rawUrl.contains('files.indodub.my.id/redirect.php')) {
      try {
        final req = http.Request('GET', Uri.parse(rawUrl));
        req.headers['Range'] = 'bytes=0-10';
        req.headers['User-Agent'] = AppConstants.apiHeaders['User-Agent']!;
        final streamed = await req.send().timeout(const Duration(seconds: 7));
        final ct = (streamed.headers['content-type'] ?? '').toLowerCase();
        final finalUrl = streamed.request?.url.toString() ?? '';
        await streamed.stream.drain<void>().catchError((_) {});
        if (streamed.statusCode >= 200 &&
            streamed.statusCode < 400 &&
            finalUrl.isNotEmpty &&
            !isBrokenHost(finalUrl) &&
            (ct.contains('video') ||
                finalUrl.contains('wasabisys.com') ||
                finalUrl.contains('workers.dev'))) {
          return finalUrl;
        }
        return null;
      } catch (_) {
        return null;
      }
    }
    return rawUrl;
  }

  /// Fast static JSON Dub Indo loader (identical to Web dubIndoService.js!)
  static Future<List<MediaItem>> getDubIndoList({bool forceRefresh = false}) async {
    if (!forceRefresh && _cachedDubIndo != null && _cachedDubIndo!.isNotEmpty) {
      return _cachedDubIndo!;
    }
    try {
      final fetched = await Future.wait([
        _fetchStaticJson('top.json'),
        _fetchStaticJson('netflix.json'),
        _fetchStaticJson('disney.json'),
        _fetchStaticJson('series.json'),
        _fetchStaticJson('stream_sources.json'),
        _fetchStaticJson('dub_tmdb_map.json'),
        _fetchStaticJson('dub_series_tmdb_map.json'),
      ]);

      final sources = (fetched[4] is Map)
          ? Map<String, dynamic>.from(fetched[4] as Map)
          : <String, dynamic>{};
      final tmdbMap = (fetched[5] is Map)
          ? Map<String, dynamic>.from(fetched[5] as Map)
          : <String, dynamic>{};
      final seriesTmdbMap = (fetched[6] is Map)
          ? Map<String, dynamic>.from(fetched[6] as Map)
          : <String, dynamic>{};

      final moviesOut = <MediaItem>[];
      final seenMovieKeys = <String>{};

      for (final rawArr in [fetched[0], fetched[1], fetched[2]]) {
        if (rawArr is! List) continue;
        for (final item in rawArr.whereType<Map<String, dynamic>>()) {
          final rawId = (item['id'] ?? item['url'] ?? '').toString();
          if (rawId.isEmpty) continue;
          final rawStream = (sources[rawId] ?? sources[item['url']?.toString() ?? ''])?.toString();
          if (rawStream == null || isBrokenHost(rawStream)) continue;

          final mapEntry = tmdbMap[rawId] is Map
              ? Map<String, dynamic>.from(tmdbMap[rawId] as Map)
              : null;
          final posterPath = mapEntry?['poster_path']?.toString() ?? '';
          if (posterPath.isEmpty) continue;

          final title = (mapEntry?['title']?.toString().isNotEmpty == true)
              ? mapEntry!['title'].toString()
              : _cleanDubTitle((item['title'] ?? '').toString());
          final key = title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          if (key.isEmpty || seenMovieKeys.contains(key)) continue;
          seenMovieKeys.add(key);

          final fullPoster = posterPath.startsWith('http')
              ? posterPath
              : '${AppConstants.tmdbImageBase}/w342$posterPath';
          final backdropPath = mapEntry?['backdrop_path']?.toString() ?? '';
          final fullBackdrop = backdropPath.isNotEmpty
              ? (backdropPath.startsWith('http')
                  ? backdropPath
                  : '${AppConstants.tmdbImageBase}/w780$backdropPath')
              : fullPoster;

          moviesOut.add(MediaItem(
            id: 'dub_$rawId',
            tmdbId: mapEntry?['tmdbId']?.toString(),
            title: title,
            originalTitle: title,
            mediaType: 'movie',
            overview: (mapEntry?['overview'] ?? 'Film audio dubbing Bahasa Indonesia kualitas HD.').toString(),
            posterUrl: fullPoster,
            backdropUrl: fullBackdrop,
            releaseDate: (mapEntry?['year'] ?? '2024').toString(),
            rating: double.tryParse((mapEntry?['vote_average'] ?? '8.4').toString()) ?? 8.4,
            badge: 'Dub Indo',
            provider: 'dubindo',
            isDubIndo: true,
            streamUrl: rawStream,
          ));
        }
      }

      final seriesGroups = <String, List<Map<String, dynamic>>>{};
      if (fetched[3] is List) {
        for (final item in (fetched[3] as List).whereType<Map<String, dynamic>>()) {
          final rawId = (item['id'] ?? item['url'] ?? '').toString();
          if (rawId.isEmpty) continue;
          final rawStream = (sources[rawId] ?? sources[item['url']?.toString() ?? ''])?.toString();
          if (rawStream == null || isBrokenHost(rawStream)) continue;
          final rawTitle = (item['title'] ?? '').toString();
          final base = _extractDubSeriesBase(rawTitle);
          if (base.length < 2) continue;
          final key = base.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
          if (key.isEmpty) continue;
          seriesGroups.putIfAbsent(key, () => []).add({
            ...item,
            '_base': base,
            '_stream': rawStream,
            '_rawId': rawId,
          });
        }
      }

      final seriesOut = <MediaItem>[];
      seriesGroups.forEach((normKey, list) {
        final first = list.first;
        final baseTitle = first['_base'] as String;
        final sMap = (seriesTmdbMap[normKey] ??
                seriesTmdbMap[baseTitle] ??
                seriesTmdbMap[baseTitle.toLowerCase()]) as Map?;
        final posterPath = sMap?['poster_path']?.toString() ?? '';
        final fallbackThumb = (first['thumbnail'] ?? '')
            .toString()
            .replaceAll('https://stream.dubbindo.site/', 'https://ik.imagekit.io/uvideo/')
            .replaceAll('http://stream.dubbindo.site/', 'https://ik.imagekit.io/uvideo/');
        final fullPoster = posterPath.isNotEmpty
            ? (posterPath.startsWith('http')
                ? posterPath
                : '${AppConstants.tmdbImageBase}/w342$posterPath')
            : fallbackThumb;
        if (fullPoster.isEmpty) return;

        final backdropPath = sMap?['backdrop_path']?.toString() ?? '';
        final fullBackdrop = backdropPath.isNotEmpty
            ? (backdropPath.startsWith('http')
                ? backdropPath
                : '${AppConstants.tmdbImageBase}/w780$backdropPath')
            : fullPoster;

        final eps = <EpisodeItem>[];
        for (int i = 0; i < list.length; i++) {
          final e = list[i];
          eps.add(EpisodeItem(
            episodeNumber: i + 1,
            name: _cleanDubTitle((e['title'] ?? 'Episode ${i + 1}').toString()),
            stillUrl: fullPoster,
            streamUrl: e['_stream'] as String,
            directId: e['_rawId'] as String,
          ));
        }

        seriesOut.add(MediaItem(
          id: 'dub_series_${first['_rawId']}',
          tmdbId: sMap?['tmdbId']?.toString(),
          title: (sMap?['title']?.toString().isNotEmpty == true)
              ? sMap!['title'].toString()
              : baseTitle,
          originalTitle: baseTitle,
          mediaType: 'tv',
          overview: (sMap?['overview'] ?? 'Serial audio dubbing Bahasa Indonesia (${eps.length} episode).').toString(),
          posterUrl: fullPoster,
          backdropUrl: fullBackdrop,
          releaseDate: (sMap?['year'] ?? '2024').toString(),
          rating: double.tryParse((sMap?['vote_average'] ?? '8.5').toString()) ?? 8.5,
          badge: 'Dub Indo • ${eps.length} Eps',
          provider: 'dubindo',
          isDubIndo: true,
          streamUrl: eps.first.streamUrl,
          dubEpisodes: eps,
        ));
      });

      final combined = [...moviesOut, ...seriesOut];
      _cachedDubIndo = combined;
      return combined;
    } catch (e) {
      debugPrint('getDubIndoList error: $e');
      return [];
    }
  }

  static Future<List<MediaItem>> getLatestUpdates() async {
    try {
      final uri = Uri.parse('${AppConstants.baseApiUrl}/api/cloudx-feed');
      final res = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body);
      final list = (data is Map ? (data['items'] ?? []) : data) as List;
      return list.whereType<Map<String, dynamic>>().map((raw) {
        final poster = (raw['poster'] ?? raw['poster_path'] ?? '').toString();
        final fullPoster = poster.startsWith('http')
            ? poster
            : (poster.startsWith('/') ? '${AppConstants.tmdbImageBase}/w500$poster' : '');
        return MediaItem(
          id: (raw['tmdbId'] ?? raw['id'] ?? raw['title']).toString(),
          tmdbId: raw['tmdbId']?.toString(),
          title: (raw['title'] ?? '').toString(),
          mediaType: raw['type'] == 'tv' ? 'tv' : 'movie',
          posterUrl: fullPoster,
          backdropUrl: fullPoster,
          releaseDate: (raw['year'] ?? '').toString(),
          rating: double.tryParse((raw['rating'] ?? '0').toString()) ?? 0.0,
          badge: (raw['providerLabel'] ?? raw['provider'] ?? 'Update').toString(),
          provider: (raw['provider'] ?? 'cloudx').toString(),
        );
      }).where((m) => m.title.isNotEmpty && m.posterUrl.isNotEmpty).toList();
    } catch (e) {
      debugPrint('CloudX feed error: $e');
      return [];
    }
  }

  static bool _editDistLeq1(String a, String b) {
    if (a == b) return true;
    if ((a.length - b.length).abs() > 1) return false;
    int i = 0, j = 0, edits = 0;
    while (i < a.length && j < b.length) {
      if (a.codeUnitAt(i) == b.codeUnitAt(j)) {
        i++;
        j++;
      } else {
        edits++;
        if (edits > 1) return false;
        if (a.length > b.length) {
          i++;
        } else if (b.length > a.length) {
          j++;
        } else {
          i++;
          j++;
        }
      }
    }
    if (i < a.length || j < b.length) edits++;
    return edits <= 1;
  }

  static bool _fuzzyMatches(String title, String query) {
    final hay = title.toLowerCase();
    final q = query
        .toLowerCase()
        .replaceAll(
          RegExp(r'\b(encore|extended|imax|remastered|sub\s*indo|dub\s*indo)\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (q.isEmpty) return false;
    if (hay.contains(q)) return true;
    final qTokens = q
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    final tTokens = hay
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (qTokens.isEmpty || tTokens.isEmpty) return false;
    int hits = 0;
    for (final qt in qTokens) {
      if (tTokens.any(
        (tt) => tt.contains(qt) || (qt.length >= 5 && tt.length >= 5 && _editDistLeq1(qt, tt)),
      )) {
        hits++;
      }
    }
    return hits == qTokens.length;
  }

  static Future<List<MediaItem>> _searchLiveCloudX(String query) async {
    try {
      final uri = Uri.parse('${AppConstants.baseApiUrl}/api/cloudx-search')
          .replace(queryParameters: {'q': query});
      final res = await http
          .get(uri, headers: AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 7));
      if (res.statusCode != 200) return [];
      final data = jsonDecode(res.body);
      final items = (data is Map ? (data['items'] ?? []) : []) as List;
      return items.whereType<Map<String, dynamic>>().map((raw) {
        final poster = (raw['poster_path'] ?? raw['poster'] ?? '').toString();
        final backdrop = (raw['backdrop_path'] ?? poster).toString();
        final fullPoster = poster.startsWith('http')
            ? poster
            : (poster.startsWith('/') ? '${AppConstants.tmdbImageBase}/w500$poster' : '');
        final fullBackdrop = backdrop.startsWith('http')
            ? backdrop
            : (backdrop.startsWith('/') ? '${AppConstants.tmdbImageBase}/w1280$backdrop' : fullPoster);
        final isCustom = raw['isCustomEdition'] == true;
        return MediaItem(
          id: (raw['id'] ?? raw['title']).toString(),
          tmdbId: isCustom ? null : raw['tmdbId']?.toString(),
          subTmdbId: raw['baseTmdbId']?.toString(),
          title: (raw['title'] ?? '').toString(),
          originalTitle: (raw['original_title'] ?? raw['title'] ?? '').toString(),
          mediaType: raw['media_type'] == 'tv' ? 'tv' : 'movie',
          overview: (raw['overview'] ?? '').toString(),
          posterUrl: fullPoster,
          backdropUrl: fullBackdrop,
          releaseDate: (raw['release_date'] ?? raw['year'] ?? '').toString(),
          rating: double.tryParse((raw['vote_average'] ?? '8.0').toString()) ?? 8.0,
          badge: (raw['badge'] ?? 'Sub Indo').toString(),
          provider: (raw['provider'] ?? 'indomax').toString(),
        );
      }).where((m) => m.title.isNotEmpty && m.posterUrl.isNotEmpty).toList();
    } catch (_) {
      return [];
    }
  }

  static Future<List<MediaItem>> searchAll(String query) async {
    final q = query.trim();
    if (q.isEmpty) return [];
    final results = await Future.wait([
      _tmdbGet('/search/multi', {'query': q, 'language': 'en-US'}),
      getDubIndoList(),
      _searchLiveCloudX(q),
    ]);

    var tmdbData = results[0] as Map<String, dynamic>?;
    final dubAll = results[1] as List<MediaItem>;
    final liveCx = results[2] as List<MediaItem>;

    List<MediaItem> parseTmdb(Map<String, dynamic>? d) {
      return ((d?['results'] as List?) ?? [])
          .whereType<Map<String, dynamic>>()
          .where((r) =>
              (r['media_type'] == 'movie' || r['media_type'] == 'tv') &&
              _isCleanTmdbItem(r, allowUnreleased: true))
          .map((r) => MediaItem.fromTmdbJson(r))
          .toList();
    }

    var tmdbItems = parseTmdb(tmdbData);
    if (tmdbItems.isEmpty) {
      final stripped = q
          .replaceAll(
            RegExp(r'\b(encore|extended|imax|remastered|sub\s*indo|dub\s*indo)\b', caseSensitive: false),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final firstWord = stripped.split(' ').first;
      final fbQuery = stripped.isNotEmpty && stripped.toLowerCase() != q.toLowerCase()
          ? stripped
          : (firstWord.length >= 3 ? firstWord : '');
      if (fbQuery.isNotEmpty) {
        final fbData = await _tmdbGet('/search/multi', {'query': fbQuery, 'language': 'en-US'});
        tmdbItems = parseTmdb(fbData);
      }
    }

    final dubMatches = dubAll.where((d) => _fuzzyMatches(d.title, q)).take(16).toList();

    final seenSub = <String>{};
    final subOut = <MediaItem>[];
    for (final item in [...liveCx, ...tmdbItems]) {
      final key =
          '${item.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '')}_${item.year}';
      if (seenSub.add(key)) {
        subOut.add(item);
      }
    }

    return [...dubMatches, ...subOut];
  }

  static String _decryptVidrockToken(String rawB64Url) {
    var normalized = rawB64Url.replaceAll('-', '+').replaceAll('_', '/');
    while (normalized.length % 4 != 0) {
      normalized += '=';
    }
    final bytes = base64Decode(normalized);
    if (bytes.length < 28) {
      throw const FormatException('Vidrock ciphertext too short');
    }
    const hexKey =
        '7f3e9c2a8b5d1f4e6a9c3b7d2e5f8a1c4b6d9e2f5a8c1b4d7e9f2a5c8b1d4e7f';
    final keyBytes = Uint8List(hexKey.length ~/ 2);
    for (int i = 0; i < keyBytes.length; i++) {
      keyBytes[i] = int.parse(hexKey.substring(i * 2, i * 2 + 2), radix: 16);
    }
    final iv = bytes.sublist(0, 12);
    final payload = bytes.sublist(12);
    final cipher = pc.GCMBlockCipher(pc.AESEngine())
      ..init(
        false,
        pc.AEADParameters(
          pc.KeyParameter(keyBytes),
          128,
          iv,
          Uint8List(0),
        ),
      );
    final plain = cipher.process(payload);
    return utf8.decode(plain);
  }

  static bool _matchesOriginalLanguage(String streamLang, String origLang) {
    final l = streamLang.toLowerCase();
    final o = origLang.toLowerCase();
    if (l.contains('original')) return true;
    switch (o) {
      case 'ko':
        return l.contains('korean') || l.contains('korea');
      case 'ja':
        return l.contains('japanese') || l.contains('japan');
      case 'zh':
      case 'cn':
        return l.contains('chinese') || l.contains('mandarin') || l.contains('cantonese');
      case 'id':
        return l.contains('indo');
      case 'en':
        return l.contains('english');
      default:
        return false;
    }
  }

  static Future<List<StreamSource>> _extractFromVidrock(
    String? tmdbId, {
    required bool isSeries,
    int season = 1,
    int episode = 1,
    String originalLanguage = '',
  }) async {
    if (tmdbId == null || !RegExp(r'^\d+$').hasMatch(tmdbId)) return [];
    const ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
    try {
      final apiUrl = isSeries
          ? 'https://vidrock.net/api/tv/$tmdbId/$season/$episode'
          : 'https://vidrock.net/api/movie/$tmdbId';
      final res = await http
          .get(
            Uri.parse(apiUrl),
            headers: {'User-Agent': ua, 'Referer': 'https://vidrock.net/'},
          )
          .timeout(const Duration(seconds: 9));
      if (res.statusCode != 200) return [];
      final decodedJson = jsonDecode(res.body);
      if (decodedJson is! Map) return [];

      final candidates = <({
        String srv,
        String url,
        String type,
        String lang,
        bool isRegionalDub,
        bool isOrigLang,
        int rank,
      })>[];
      // Atlas serves verified true 1080p Blu-ray H.264+AAC; Nova serves multi-variant 4K/1080p (probed live to drop 72B WebP decoys)
      const rankMap = {
        'Atlas': 9,
        'Nova': 8,
        'Astra': 6,
        'Lyra': 5,
        'Vega': 3,
        'Elara': 2,
        'Aether': 2,
        'Solara': 1,
      };

      for (final entry in decodedJson.entries) {
        final srv = entry.key.toString();
        final val = entry.value;
        if (val is! Map || val['url'] is! String) continue;
        String decUrl;
        try {
          decUrl = _decryptVidrockToken(val['url'] as String);
        } catch (_) {
          continue;
        }
        if (!decUrl.startsWith('http') || decUrl.contains('cdn.ngcloud.app')) {
          continue;
        }
        final lang = (val['language'] ?? 'Original').toString().trim();
        final isRegional = RegExp(
          r'\b(hindi|tamil|telugu|malayalam|kannada|bengali|punjabi|marathi)\b',
          caseSensitive: false,
        ).hasMatch(lang);
        final origIsIndian = const {'hi', 'ta', 'te', 'ml', 'kn', 'bn', 'pa', 'mr'}
            .contains(originalLanguage.toLowerCase());
        // Never serve random Hindi/Tamil/Telugu/Malayalam/Kannada dubs for non-Indian titles
        if (isRegional && !origIsIndian) {
          continue;
        }
        final isOrig = originalLanguage.isNotEmpty &&
            _matchesOriginalLanguage(lang, originalLanguage);
        final rawType = (val['type'] ?? 'hls').toString().toLowerCase();
        var score = rankMap[srv] ?? 0;
        if (isOrig) score += 50;
        if (decUrl.contains('/1080/')) {
          score += 12;
        } else if (decUrl.contains('/480/')) {
          score -= 12;
        } else if (decUrl.contains('/360/')) {
          score -= 18;
        }
        candidates.add((
          srv: srv,
          url: decUrl,
          type: (rawType == 'mp4' && !decUrl.contains('.m3u8')) ? 'mp4' : 'hls',
          lang: lang,
          isRegionalDub: isRegional,
          isOrigLang: isOrig,
          rank: score,
        ));
      }

      candidates.sort((a, b) {
        if (a.isRegionalDub != b.isRegionalDub) return a.isRegionalDub ? 1 : -1;
        return b.rank.compareTo(a.rank);
      });

      const vidrockHdrs = {
        'User-Agent': ua,
        'Referer': 'https://vidrock.net/',
        'Origin': 'https://vidrock.net',
      };

      Future<Uint8List?> probeSegment(String segUrl) async {
        try {
          final sr = await http
              .get(
                Uri.parse(segUrl),
                headers: {...vidrockHdrs, 'Range': 'bytes=0-131071'},
              )
              .timeout(const Duration(seconds: 5));
          if (sr.statusCode == 200 || sr.statusCode == 206) {
            return sr.bodyBytes;
          }
        } catch (_) {}
        return null;
      }

      // Verify top 6 candidates IN PARALLEL including real segment TS/SPS probing!
      final checked = await Future.wait(
        candidates.take(6).map((c) async {
          try {
            final check = await http
                .get(Uri.parse(c.url), headers: vidrockHdrs)
                .timeout(const Duration(seconds: 7));
            if (check.statusCode != 200) {
              debugPrint('vidrock ${c.srv} (${c.lang}) playlist status=${check.statusCode}');
              return null;
            }
            final body = check.body;
            if (c.type == 'hls' && !body.trimLeft().startsWith('#EXTM3U')) {
              return null;
            }
            final baseUri = check.request?.url ?? Uri.parse(c.url);
            String detectedQuality = 'HD';

            if (c.type == 'hls' && body.contains('#EXT-X-STREAM-INF')) {
              // Master playlist (e.g. Nova): verify up to 2 HD/4K variants actually return valid MPEG-TS
              final lines = body.split(RegExp(r'\r?\n'));
              final variants = <({int effH, String uri})>[];
              for (int i = 0; i < lines.length; i++) {
                final line = lines[i].trim();
                if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
                String? nextUri;
                for (int j = i + 1; j < lines.length; j++) {
                  final cand = lines[j].trim();
                  if (cand.isEmpty) continue;
                  if (!cand.startsWith('#')) {
                    nextUri = cand;
                  }
                  break;
                }
                if (nextUri == null) continue;
                final rm = RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false).firstMatch(line);
                final w = rm != null ? int.tryParse(rm.group(1)!) ?? 0 : 0;
                final h = rm != null ? int.tryParse(rm.group(2)!) ?? 0 : 0;
                variants.add((effH: effectiveResolutionHeight(w, h), uri: baseUri.resolve(nextUri).toString()));
              }

              final probeOrder = <({int effH, String uri})>[];
              final v1080 = variants.where((v) => v.effH == 1080).toList();
              final v4k = variants.where((v) => v.effH >= 2000).toList();
              final v720 = variants.where((v) => v.effH == 720).toList();
              if (v1080.isNotEmpty) {
                probeOrder.add(v1080.first);
                if (v720.isNotEmpty) {
                  probeOrder.add(v720.first);
                } else if (v4k.isNotEmpty) {
                  probeOrder.add(v4k.first);
                }
              } else if (v4k.isNotEmpty) {
                probeOrder.add(v4k.first);
                if (v720.isNotEmpty) {
                  probeOrder.add(v720.first);
                }
              } else if (v720.isNotEmpty) {
                probeOrder.add(v720.first);
              } else if (variants.isNotEmpty) {
                probeOrder.add(variants.first);
              }

              int? verifiedEffH;
              for (final v in probeOrder.take(2)) {
                try {
                  final vr = await http
                      .get(Uri.parse(v.uri), headers: vidrockHdrs)
                      .timeout(const Duration(seconds: 5));
                  if (vr.statusCode != 200) continue;
                  final vBase = vr.request?.url ?? Uri.parse(v.uri);
                  final firstSeg = vr.body
                      .split(RegExp(r'\r?\n'))
                      .map((l) => l.trim())
                      .firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
                  if (firstSeg.isEmpty) continue;
                  final segBytes = await probeSegment(vBase.resolve(firstSeg).toString());
                  if (segBytes != null && hasValidMpegTsSync(segBytes)) {
                    verifiedEffH = v.effH;
                    break;
                  }
                } catch (_) {}
              }
              if (verifiedEffH == null) {
                return null;
              }
              detectedQuality = verifiedEffH >= 2000
                  ? '4K'
                  : verifiedEffH >= 1000
                      ? '1080p'
                      : verifiedEffH >= 700
                          ? '720p'
                          : 'HD';
            } else if (c.type == 'hls') {
              // Single-variant media playlist (e.g. Atlas, Lyra): probe seg[0] and decode H.264 SPS
              final firstSeg = body
                  .split(RegExp(r'\r?\n'))
                  .map((l) => l.trim())
                  .firstWhere((l) => l.isNotEmpty && !l.startsWith('#'), orElse: () => '');
              if (firstSeg.isEmpty) return null;
              final segBytes = await probeSegment(baseUri.resolve(firstSeg).toString());
              if (segBytes == null || !hasValidMpegTsSync(segBytes)) {
                debugPrint('vidrock ${c.srv} (${c.lang}) segProbe failed: bytes=${segBytes?.length} first4=${segBytes?.take(4).toList()}');
                return null;
              }
              final dims = detectH264ResolutionFromTs(segBytes);
              if (dims != null) {
                detectedQuality = qualityLabelFromDimensions(dims.width, dims.height);
              } else {
                detectedQuality = c.url.contains('/1080/')
                    ? '1080p'
                    : c.url.contains('/720/')
                        ? '720p'
                        : c.url.contains('/480/')
                            ? '480p'
                            : c.url.contains('/360/')
                                ? '360p'
                                : 'HD';
              }
            }

            final origTag = c.isOrigLang ? ' Ori' : '';
            return StreamSource(
              id: 'vidrock_client_${c.srv.toLowerCase()}',
              label: 'Global ${c.srv} (${c.lang}$origTag)',
              url: c.url,
              type: c.type,
              provider: 'vidrock',
              quality: detectedQuality,
              headers: vidrockHdrs,
            );
          } catch (e) {
            debugPrint('vidrock ${c.srv} (${c.lang}) err=$e');
            return null;
          }
        }),
      );
      return checked.whereType<StreamSource>().toList();
    } catch (e) {
      debugPrint('vidrock extract error: $e');
      return [];
    }
  }

  static Future<({StreamSource? stream, List<SubtitleItem> subtitles})> _extractFromVixSrc(
    String? tmdbId, {
    required bool isSeries,
    int season = 1,
    int episode = 1,
  }) async {
    if (tmdbId == null || !RegExp(r'^\d+$').hasMatch(tmdbId)) {
      return (stream: null, subtitles: const <SubtitleItem>[]);
    }
    const ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
    try {
      final apiUrl = isSeries
          ? 'https://vixsrc.to/api/tv/$tmdbId/$season/$episode?lang=en'
          : 'https://vixsrc.to/api/movie/$tmdbId?lang=en';
      final res = await http
          .get(
            Uri.parse(apiUrl),
            headers: {'User-Agent': ua, 'Referer': 'https://vixsrc.to/'},
          )
          .timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }
      final data = jsonDecode(res.body);
      if (data is! Map || data['src'] is! String) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }

      final rawSrc = data['src'] as String;
      final embedUrl =
          rawSrc.startsWith('http') ? rawSrc : 'https://vixsrc.to$rawSrc';
      final embedRes = await http
          .get(
            Uri.parse(embedUrl),
            headers: {'User-Agent': ua, 'Referer': 'https://vixsrc.to/'},
          )
          .timeout(const Duration(seconds: 5));
      if (embedRes.statusCode != 200) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }

      final html = embedRes.body;
      final idx = html.indexOf('window.masterPlaylist');
      if (idx == -1) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }

      final end = (idx + 700) <= html.length ? idx + 700 : html.length;
      final blk = html.substring(idx, end);
      final urlMatch =
          RegExp(r'''url:\s*['"]([^'"]+)['"]''').firstMatch(blk);
      final tokMatch =
          RegExp(r'''['"]token['"]:\s*['"]([^'"]+)['"]''').firstMatch(blk);
      final expMatch =
          RegExp(r'''['"]expires['"]:\s*['"]([^'"]+)['"]''').firstMatch(blk);
      if (urlMatch == null || tokMatch == null || expMatch == null) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }

      final canFhd = RegExp(
        r'window\.canPlayFHD\s*=\s*true',
        caseSensitive: false,
      ).hasMatch(blk);
      final baseUri = Uri.parse(urlMatch.group(1)!);
      final qp = Map<String, String>.from(baseUri.queryParameters);
      qp['token'] = tokMatch.group(1)!;
      qp['expires'] = expMatch.group(1)!;
      if (canFhd) {
        qp['h'] = '1';
      }
      final masterUri = baseUri.replace(queryParameters: qp);

      // Verify master playlist is actually reachable and read true max resolution + embedded subtitles
      final check = await http
          .get(
            masterUri,
            headers: {'User-Agent': ua, 'Referer': embedUrl},
          )
          .timeout(const Duration(seconds: 5));
      if (check.statusCode != 200 ||
          !check.body.trimLeft().startsWith('#EXTM3U')) {
        return (stream: null, subtitles: const <SubtitleItem>[]);
      }

      final vixSubs = <SubtitleItem>[];
      for (final line in check.body.split(RegExp(r'\r?\n'))) {
        if (!line.startsWith('#EXT-X-MEDIA:') || !line.contains('TYPE=SUBTITLES')) {
          continue;
        }
        final uriM = RegExp(r'URI="([^"]+)"').firstMatch(line);
        if (uriM == null) continue;
        final subUri = masterUri.resolve(uriM.group(1)!).toString();
        final langM = RegExp(r'LANGUAGE="([^"]+)"', caseSensitive: false).firstMatch(line);
        final nameM = RegExp(r'NAME="([^"]+)"', caseSensitive: false).firstMatch(line);
        final code = (langM?.group(1) ?? '').toLowerCase();
        final name = (nameM?.group(1) ?? '').trim();
        if (code == 'ind' || code == 'id' || name.toLowerCase().contains('indonesian')) {
          vixSubs.add(SubtitleItem(label: 'Indonesia (VixSrc Synced)', url: subUri, lang: 'id'));
        } else if ((code == 'eng' || code == 'en') && !name.toLowerCase().contains('forced')) {
          vixSubs.add(SubtitleItem(label: 'English ($name)', url: subUri, lang: 'en'));
        } else if (code == 'may' || code == 'ms' || name.toLowerCase().contains('malay')) {
          vixSubs.add(SubtitleItem(label: 'Malay (VixSrc)', url: subUri, lang: 'ms'));
        }
      }

      var maxEffH = 0;
      for (final m in RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false)
          .allMatches(check.body)) {
        final w = int.tryParse(m.group(1)!) ?? 0;
        final h = int.tryParse(m.group(2)!) ?? 0;
        final effH = effectiveResolutionHeight(w, h);
        if (effH > maxEffH) maxEffH = effH;
      }
      final quality = maxEffH >= 2000
          ? '4K'
          : maxEffH >= 1000
              ? '1080p'
              : maxEffH >= 700
                  ? '720p'
                  : maxEffH >= 460
                      ? '480p'
                      : maxEffH >= 340
                          ? '360p'
                          : (canFhd ? '1080p' : '720p');

      final stream = StreamSource(
        id: 'vixsrc_global',
        label: 'Global HD (Native)',
        url: masterUri.toString(),
        type: 'hls',
        provider: 'vixsrc',
        quality: quality,
        headers: {
          'User-Agent': ua,
          'Referer': embedUrl,
        },
      );
      return (stream: stream, subtitles: vixSubs);
    } catch (e) {
      debugPrint('vixsrc extract error: $e');
      return (stream: null, subtitles: const <SubtitleItem>[]);
    }
  }

  static Map<String, dynamic>? _decodeVoePayload(String html) {
    final m = RegExp(
      r'''<script[^>]*type=["']application/json["'][^>]*>([\s\S]*?)</script>''',
      caseSensitive: false,
    ).firstMatch(html);
    if (m == null) return null;
    try {
      final arr = jsonDecode(m.group(1)!.trim());
      if (arr is! List || arr.isEmpty || arr[0] is! String) return null;
      final raw = arr[0] as String;
      if (raw.length < 16) return null;
      final rot13 = raw.replaceAllMapped(RegExp(r'[a-zA-Z]'), (ch) {
        final code = ch.group(0)!.codeUnitAt(0);
        final base = code <= 90 ? 65 : 97;
        return String.fromCharCode(((code - base + 13) % 26) + base);
      });
      final stripped = rot13.replaceAll(RegExp(r'@\$|\^\^|~@|%\?|\*~|!!|#&'), '');
      final b1 = utf8.decode(base64Decode(base64.normalize(stripped)));
      final shifted = String.fromCharCodes(
        b1.codeUnits.map((c) => c - 3).toList().reversed,
      );
      final decoded = jsonDecode(utf8.decode(base64Decode(base64.normalize(shifted))));
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  static Future<List<StreamSource>> _extractFromIndomax(
    String title, {
    required bool isSeries,
    int season = 1,
    int episode = 1,
    String originalLanguage = '',
  }) async {
    if (title.trim().isEmpty) return const [];
    const ua =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
    try {
      final slug = title
          .toLowerCase()
          .replaceAll(RegExp(r'[^a-z0-9\s]'), '')
          .trim()
          .replaceAll(RegExp(r'\s+'), '-');
      final mirrors = await _getIndomaxMirrors();
      String? targetPageUrl;
      String matchedBase = mirrors.first;

      for (final base in mirrors.take(3)) {
        final escapedHost = RegExp.escape(Uri.parse(base).host);
        try {
          if (isSeries) {
            final directEp = '$base/eps/$slug-season-$season-episode-$episode/';
            final directRes = await http
                .get(Uri.parse(directEp), headers: const {'User-Agent': ua})
                .timeout(const Duration(seconds: 4));
            if (directRes.statusCode == 200 && directRes.body.contains('<iframe')) {
              targetPageUrl = directEp;
              matchedBase = base;
              break;
            }
          }

          final searchUrl = '$base/?s=${Uri.encodeQueryComponent(title)}';
          final sRes = await http
              .get(Uri.parse(searchUrl), headers: const {'User-Agent': ua})
              .timeout(const Duration(seconds: 5));
          if (sRes.statusCode != 200) continue;

          final allLinks = RegExp(
            'href=["\'](https?://$escapedHost/[^"\']+)["\']',
            caseSensitive: false,
          )
              .allMatches(sRes.body)
              .map((m) => m.group(1)!)
              .toSet();
          final escapedSlug = RegExp.escape(slug);
          if (isSeries) {
            // Strict exact slug match so "love-in-disguise" NEVER matches "true-love-in-disguise"!
            final exactEpRegex = RegExp(
              '/eps/$escapedSlug(?:-\\d{4})?-season-$season-episode-$episode(?:/|\$)',
              caseSensitive: false,
            );
            final exactSeriesRegex = RegExp(
              '/(?:tv|series)/$escapedSlug(?:-\\d{4})?(?:/|\$)',
              caseSensitive: false,
            );
            var candidate = allLinks.firstWhere(
              (u) => exactEpRegex.hasMatch(u),
              orElse: () => '',
            );
            if (candidate.isEmpty) {
              final seriesLink = allLinks.firstWhere(
                (u) => exactSeriesRegex.hasMatch(u),
                orElse: () => '',
              );
              if (seriesLink.isNotEmpty) {
                final sr = await http
                    .get(Uri.parse(seriesLink), headers: const {'User-Agent': ua})
                    .timeout(const Duration(seconds: 4));
                if (sr.statusCode == 200) {
                  final epSuffixRegex = RegExp(
                    'season-$season-episode-$episode(?:/|\$)',
                    caseSensitive: false,
                  );
                  candidate = RegExp(
                    'href=["\'](https?://$escapedHost/eps/[^"\']+)["\']',
                    caseSensitive: false,
                  )
                      .allMatches(sr.body)
                      .map((m) => m.group(1)!)
                      .firstWhere((u) => epSuffixRegex.hasMatch(u), orElse: () => '');
                }
              }
            }
            if (candidate.isNotEmpty) {
              targetPageUrl = candidate;
              matchedBase = base;
              break;
            }
          } else {
            final exactMovieRegex = RegExp(
              '/$escapedSlug(?:-\\d{4})?(?:/|\$)',
              caseSensitive: false,
            );
            final candidate = allLinks.firstWhere(
              (u) => !u.contains('/eps/') && !u.contains('/category/') && exactMovieRegex.hasMatch(u),
              orElse: () => '',
            );
            if (candidate.isNotEmpty) {
              targetPageUrl = candidate;
              matchedBase = base;
              break;
            }
          }
        } catch (_) {}
      }

      if (targetPageUrl == null || targetPageUrl.isEmpty) return const [];
      final pageUrls = [
        targetPageUrl,
        '$targetPageUrl?player=2',
        '$targetPageUrl?player=3',
      ];
      final pages = await Future.wait(
        pageUrls.map((u) async {
          try {
            final r = await http
                .get(Uri.parse(u), headers: {'User-Agent': ua, 'Referer': '$matchedBase/'})
                .timeout(const Duration(seconds: 4));
            return r.statusCode == 200 ? r.body : '';
          } catch (_) {
            return '';
          }
        }),
      );

      final embedUrls = <String>{};
      for (final html in pages) {
        for (final m in RegExp(r'''<iframe[^>]+(?:data-)?src=["']([^"']+)["']''', caseSensitive: false).allMatches(html)) {
          final norm = normalizeCloudXEmbedUrl(m.group(1)!);
          if (norm == null) continue;
          if (norm.contains('voe.') ||
              norm.contains('imaxstreams') ||
              norm.contains('hgcloud') ||
              norm.contains('hglink') ||
              norm.contains('streamwish') ||
              norm.contains('playerwish') ||
              norm.contains('smoothpre.') ||
              norm.contains('cybervynx.') ||
              norm.contains('peytonepre.') ||
              norm.contains('/e/')) {
            embedUrls.add(norm);
          }
        }
      }

      final out = <StreamSource>[];
      await Future.wait(
        embedUrls.take(4).map((embedUrl) async {
          try {
            var res = await http
                .get(Uri.parse(embedUrl), headers: {'User-Agent': ua, 'Referer': '$matchedBase/'})
                .timeout(const Duration(seconds: 5));
            if (res.statusCode >= 400) return;
            var html = res.body;
            final redir = RegExp(
              r'''window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]''',
              caseSensitive: false,
            ).firstMatch(html);
            var finalUrl = embedUrl;
            if (redir != null && html.length < 3000) {
              final nextUrl = normalizeCloudXEmbedUrl(redir.group(1)!);
              if (nextUrl != null) {
                finalUrl = nextUrl;
                res = await http
                    .get(Uri.parse(finalUrl), headers: {'User-Agent': ua, 'Referer': embedUrl})
                    .timeout(const Duration(seconds: 5));
                if (res.statusCode >= 400) return;
                html = res.body;
              }
            }

            final origin = Uri.parse(finalUrl).origin;
            final unpacked = unpackPacker(html);
            final corpus = unpacked.isNotEmpty ? '$html\n$unpacked' : html;

            String? hlsUrl;
            final voe = _decodeVoePayload(corpus);
            if (voe != null && voe['source'] is String && (voe['source'] as String).contains('.m3u8')) {
              hlsUrl = voe['source'] as String;
            }
            if (hlsUrl == null) {
              final linksM = RegExp(r'var\s+links\s*=\s*(\{[\s\S]*?\});').firstMatch(corpus);
              if (linksM != null) {
                try {
                  final obj = jsonDecode(linksM.group(1)!);
                  if (obj is Map) {
                    for (final k in const ['hls2', 'hls4', 'hls']) {
                      final v = obj[k]?.toString() ?? '';
                      if (v.isNotEmpty && !v.endsWith('.txt')) {
                        hlsUrl = Uri.parse(finalUrl).resolve(v.replaceAll(r'\/', '/')).toString();
                        break;
                      }
                    }
                  }
                } catch (_) {}
              }
            }
            if (hlsUrl == null) {
              final candidates = RegExp(r'''["'](https?://[^"'\s<>\\]+\.m3u8[^"'\s<>\\]*)["']''')
                  .allMatches(corpus)
                  .map((m) => m.group(1)!.replaceAll(r'\/', '/'))
                  .toList();
              if (candidates.isNotEmpty) {
                hlsUrl = candidates.firstWhere(
                  (u) => u.contains('premilkyway.com') || u.contains('/hls2/'),
                  orElse: () => candidates.firstWhere(
                    (u) => !u.contains('/stream/'),
                    orElse: () => candidates.first,
                  ),
                );
              }
            }
            if (hlsUrl == null || !hlsUrl.startsWith('http')) return;

            final check = await http
                .get(Uri.parse(hlsUrl), headers: {'User-Agent': ua, 'Referer': '$origin/', 'Origin': origin})
                .timeout(const Duration(seconds: 4));
            if (check.statusCode != 200 || !check.body.trimLeft().startsWith('#EXTM3U')) return;

            var maxEffH = 0;
            for (final m in RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false).allMatches(check.body)) {
              final w = int.tryParse(m.group(1)!) ?? 0;
              final h = int.tryParse(m.group(2)!) ?? 0;
              final effH = effectiveResolutionHeight(w, h);
              if (effH > maxEffH) maxEffH = effH;
            }
            final qLabel = maxEffH >= 2000
                ? '4K'
                : maxEffH >= 1000
                    ? '1080p'
                    : maxEffH >= 700
                        ? '720p'
                        : maxEffH >= 460
                            ? '480p'
                            : maxEffH >= 340
                                ? '360p'
                                : 'HD';
            final isKo = originalLanguage.toLowerCase() == 'ko';
            out.add(StreamSource(
              id: 'indomax_${out.length}',
              label: isKo ? 'Indomax (Korean Ori / Sub Indo)' : 'Indomax (Sub Indo)',
              url: hlsUrl,
              type: 'hls',
              provider: 'indomax',
              quality: qLabel,
              headers: {'User-Agent': ua, 'Referer': '$origin/', 'Origin': origin},
            ));
          } catch (_) {}
        }),
      );
      return out;
    } catch (_) {
      return const [];
    }
  }

  static Future<({List<StreamSource> streams, List<SubtitleItem> subtitles})> extractStreams(
    MediaItem item, {
    int season = 1,
    int episode = 1,
    String? episodeStreamUrl,
  }) async {
    final sources = <StreamSource>[];
    final subtitles = <SubtitleItem>[];

    var origLang = item.originalLanguage.trim().toLowerCase();
    if (origLang.isEmpty) {
      final b = item.badge.toLowerCase();
      if (b.contains('drakor') || b.contains('k-drama') || b.contains('korea')) {
        origLang = 'ko';
      } else if (b.contains('anime')) {
        origLang = 'ja';
      } else if (b.contains('c-drama')) {
        origLang = 'zh';
      }
    }
    // Always resolve original_language from TMDB when missing (e.g. opened from History/Search/Trending)
    if (origLang.isEmpty &&
        item.tmdbId != null &&
        RegExp(r'^\d+$').hasMatch(item.tmdbId!)) {
      final meta = await getDetails(item.tmdbId!, item.isSeries ? 'tv' : 'movie');
      if (meta != null && meta.originalLanguage.isNotEmpty) {
        origLang = meta.originalLanguage.trim().toLowerCase();
      }
    }

    final Future<({StreamSource? stream, List<SubtitleItem> subtitles})> vixFuture = !item.isDubIndo
        ? _extractFromVixSrc(
            item.tmdbId,
            isSeries: item.isSeries,
            season: season,
            episode: episode,
          )
        : Future.value((stream: null, subtitles: const <SubtitleItem>[]));

    final Future<List<StreamSource>> vidrockFuture = !item.isDubIndo
        ? _extractFromVidrock(
            item.tmdbId,
            isSeries: item.isSeries,
            season: season,
            episode: episode,
            originalLanguage: origLang,
          )
        : Future<List<StreamSource>>.value(const []);

    final Future<List<StreamSource>> indomaxFuture = !item.isDubIndo
        ? _extractFromIndomax(
            item.title,
            isSeries: item.isSeries,
            season: season,
            episode: episode,
            originalLanguage: origLang,
          )
        : Future<List<StreamSource>>.value(const []);

    final Future<List<SubtitleItem>> fallbackSubsFuture = !item.isDubIndo
        ? fetchFallbackSubtitles(
            item.tmdbId ?? item.id,
            isSeries: item.isSeries,
            season: season,
            episode: episode,
          )
        : Future<List<SubtitleItem>>.value(const []);

    // Resolve Dub Indo direct URLs (validating 302 redirects on files.indodub.my.id)
    final directCandidates = [
      if (episodeStreamUrl != null) ('dub_ep_$episode', 'Dub Indo Direct (HD)', episodeStreamUrl),
      if (item.directWasabiUrl != null) ('dub_wasabi', 'Dub Indo Direct (HD)', item.directWasabiUrl!),
      if (item.streamUrl != null)
        ('direct_stream', item.isDubIndo ? 'Dub Indo Mirror' : 'Direct Stream HD', item.streamUrl!),
    ];
    for (final (sid, sLabel, rawUrl) in directCandidates) {
      final resolved = await _resolveDubPlayableUrl(rawUrl);
      if (resolved != null && !sources.any((s) => s.url == resolved)) {
        sources.add(StreamSource(
          id: sid,
          label: sLabel,
          url: resolved,
          type: resolved.contains('.m3u8') ? 'hls' : 'mp4',
          provider: item.isDubIndo ? 'dubindo' : item.provider,
          quality: 'HD',
        ));
      }
    }

    // Ensure English title when title has non-ASCII (Korean/Japanese/Chinese) so CloudX mirrors match!
    var searchTitle = item.title;
    var origTitle = item.originalTitle;
    if (RegExp(r'[^\x00-\x7F]').hasMatch(searchTitle) &&
        item.tmdbId != null &&
        RegExp(r'^\d+$').hasMatch(item.tmdbId!)) {
      final enDetails = await getDetails(item.tmdbId!, item.isSeries ? 'tv' : 'movie');
      if (enDetails != null && enDetails.title.isNotEmpty) {
        searchTitle = enDetails.title;
        if (enDetails.originalTitle.isNotEmpty) origTitle = enDetails.originalTitle;
      }
    }

    try {
      final qp = <String, String>{
        'title': searchTitle,
        if (origTitle.isNotEmpty) 'originalTitle': origTitle,
        if (item.year.isNotEmpty) 'year': item.year,
        'type': item.isSeries ? 'tv' : 'movie',
        if (item.tmdbId != null && RegExp(r'^\d+$').hasMatch(item.tmdbId!)) 'tmdbId': item.tmdbId!,
        if (item.subTmdbId != null && RegExp(r'^\d+$').hasMatch(item.subTmdbId!))
          'subTmdbId': item.subTmdbId!,
        if (item.isSeries) ...{'season': '$season', 'episode': '$episode'},
        if (item.provider.isNotEmpty && item.provider != 'tmdb') 'provider': item.provider,
      };
      final uri = Uri.parse('${AppConstants.baseApiUrl}/api/extract').replace(queryParameters: qp);
      final res = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 5));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final rawStreams = (data['streams'] as List?) ?? [];
        final extCandidates = <StreamSource>[];
        for (int i = 0; i < rawStreams.length; i++) {
          final s = rawStreams[i];
          if (s is! Map) continue;
          var url = (s['url'] ?? '').toString().trim();
          if (url.isEmpty || isBrokenHost(url)) continue;
          if (url.startsWith('/')) {
            url = '${AppConstants.baseApiUrl}$url';
          }
          final prov = (s['providerLabel'] ?? s['provider'] ?? 'Server ${i + 1}').toString();
          final quality = (s['quality'] ?? 'HD').toString();
          extCandidates.add(StreamSource(
            id: 'ext_$i',
            label: '$prov ($quality)',
            url: url,
            type: (s['type'] == 'mp4' && !url.contains('.m3u8')) ? 'mp4' : 'hls',
            provider: (s['provider'] ?? 'cloudx').toString(),
            quality: quality,
          ));
        }

        // Verify /api/extract streams in parallel and drop dead/erroring sources
        final verifiedExt = await Future.wait(
          extCandidates.map((cand) async {
            try {
              final hdrs = cand.url.startsWith(AppConstants.baseApiUrl)
                  ? AppConstants.apiHeaders
                  : const {
                      'User-Agent':
                          'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
                    };
              if (cand.type == 'mp4') {
                final probe = await http
                    .get(Uri.parse(cand.url), headers: {...hdrs, 'Range': 'bytes=0-1024'})
                    .timeout(const Duration(seconds: 4));
                return (probe.statusCode == 200 || probe.statusCode == 206) ? cand : null;
              }
              final probe = await http
                  .get(Uri.parse(cand.url), headers: hdrs)
                  .timeout(const Duration(seconds: 4));
              if (probe.statusCode == 200 && probe.body.trimLeft().startsWith('#EXTM3U')) {
                return cand;
              }
            } catch (_) {}
            return null;
          }),
        );
        for (final valid in verifiedExt.whereType<StreamSource>()) {
          if (!sources.any((s) => s.url == valid.url)) {
            sources.add(valid);
          }
        }

        final rawSubs = (data['subtitles'] as List?) ?? [];
        for (final sub in rawSubs) {
          if (sub is! Map) continue;
          var subUrl = (sub['url'] ?? '').toString().trim();
          if (subUrl.isEmpty) continue;
          if (subUrl.startsWith('/')) subUrl = '${AppConstants.baseApiUrl}$subUrl';
          subtitles.add(SubtitleItem(
            label: (sub['label'] ?? sub['lang'] ?? 'Indonesia').toString(),
            url: subUrl,
            lang: (sub['lang'] ?? 'id').toString(),
            autoOffsetSec: double.tryParse((sub['autoOffsetSec'] ?? '0').toString()) ?? 0.0,
          ));
        }
      }
    } catch (e) {
      debugPrint('extractStreams error: $e');
    }

    final vidrockSources = await vidrockFuture;
    for (final vs in vidrockSources) {
      if (!sources.any((s) => s.provider == 'vidrock' && s.label == vs.label) &&
          !sources.any((s) => s.url == vs.url)) {
        sources.add(vs);
      }
    }

    final vixResult = await vixFuture;
    final vixSource = vixResult.stream;
    if (vixSource != null && !sources.any((s) => s.provider == 'vixsrc')) {
      sources.add(vixSource);
    }
    for (final vs in vixResult.subtitles) {
      if (!subtitles.any((s) => s.url == vs.url)) {
        subtitles.add(vs);
      }
    }

    final indomaxSources = await indomaxFuture;
    for (final im in indomaxSources) {
      if (!sources.any((s) => s.url == im.url)) {
        sources.add(im);
      }
    }

    if (!item.isDubIndo && !subtitles.any((s) => s.lang == 'id')) {
      final fallbackSubs = await fallbackSubsFuture;
      for (final fs in fallbackSubs) {
        if (!subtitles.any((s) => s.url == fs.url)) {
          subtitles.add(fs);
        }
      }
    }

    // Always ensure a synced Auto-Terjemah backup exists if any clean English track is available
    final engTrack = subtitles.where((s) => s.lang == 'en').firstOrNull;
    if (!item.isDubIndo &&
        engTrack != null &&
        !subtitles.any((s) => s.url.startsWith('translate://'))) {
      final hasIndo = subtitles.any((s) => s.lang == 'id');
      subtitles.add(
        SubtitleItem(
          label: hasIndo ? 'Indonesia (Auto-Terjemah Sinkron)' : 'Indonesia (Auto-Terjemah)',
          url: 'translate://id/${engTrack.url}',
          lang: 'id',
        ),
      );
    }

    subtitles.sort((a, b) {
      int rank(SubtitleItem s) {
        if (s.lang == 'id' && !s.url.startsWith('translate://')) return 0;
        if (s.lang == 'id') return 1;
        if (s.lang == 'en') {
          final low = s.label.toLowerCase();
          if (low.contains('vixsrc')) return 2;
          if (low.contains('bluray') || low.contains('web-dl')) return 3;
          if (!low.contains('hi')) return 4;
          return 5;
        }
        return 6;
      }
      return rank(a).compareTo(rank(b));
    });

    final hasSoftSubs = subtitles.any((s) => s.lang == 'id');

    // Prioritize smooth, verified 1080p/4K original-audio streams (e.g. Atlas 1080p) ahead of 720p/480p/360p.
    sources.sort((a, b) {
      int qualityScore(String q) {
        if (q.contains('4k') || q.contains('2160')) return 42;
        if (q.contains('1080')) return 40;
        if (q.contains('720')) return 16;
        if (q.contains('480')) return -10;
        if (q.contains('360')) return -30;
        return 10;
      }

      int rankSource(StreamSource s) {
        var score = 0;
        final isKo = origLang == 'ko';
        final isAsianOrig = isKo || origLang == 'ja' || origLang == 'zh';
        final q = (s.quality ?? '').toLowerCase();
        final isFullHdOr4k = q.contains('4k') || q.contains('2160') || q.contains('1080');
        if (s.provider == 'vixsrc') {
          if (isFullHdOr4k) {
            score += 105;
          } else if (q.contains('720')) {
            score += 70;
          } else if (q.contains('360')) {
            score -= 10;
          } else {
            score += 20;
          }
        } else if (s.provider == 'indomax') {
          score += (!hasSoftSubs && isKo) ? 110 : -40;
          score += qualityScore(q);
        } else {
          if (s.label.contains(' Ori')) score += isAsianOrig ? 95 : 50;
          if (s.id.contains('atlas')) score += 8;
          score += qualityScore(q);
        }
        return score;
      }
      return rankSource(b).compareTo(rankSource(a));
    });

    return (streams: sources, subtitles: subtitles);
  }

  static Future<List<SubtitleItem>> fetchFallbackSubtitles(
    String? tmdbId, {
    required bool isSeries,
    int season = 1,
    int episode = 1,
  }) async {
    if (tmdbId == null || !RegExp(r'^\d+$').hasMatch(tmdbId)) return const [];
    const chromeUa =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36';
    final out = <SubtitleItem>[];
    final seenUrls = <String>{};

    void addSub(String label, String url, String lang) {
      final clean = Uri.encodeFull(url.trim());
      if (clean.isEmpty || seenUrls.contains(clean)) return;
      seenUrls.add(clean);
      out.add(SubtitleItem(label: label, url: clean, lang: lang));
    }

    Future<void> loadGranite() async {
      try {
        final endpoint = isSeries
            ? 'https://sub.vdrk.site/v1/tv/$tmdbId/$season/$episode'
            : 'https://sub.vdrk.site/v1/movie/$tmdbId';
        final res = await http
            .get(Uri.parse(endpoint), headers: const {
              'User-Agent': chromeUa,
              'Referer': 'https://vidora.ac/',
            })
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) return;
        final list = jsonDecode(res.body);
        if (list is! List) return;
        final valid = list
            .whereType<Map>()
            .where((e) => (e['file'] ?? '').toString().startsWith('http') && e['label'] != null)
            .toList();
        for (final e in valid.where((e) => RegExp(r'indo|bahasa', caseSensitive: false).hasMatch(e['label'].toString())).take(5)) {
          addSub('Indonesia (${e['label'].toString().trim()})', e['file'].toString(), 'id');
        }
        final cleanEng = valid.where((e) => RegExp(r'^english(?:\s*\d+)?$', caseSensitive: false).hasMatch(e['label'].toString().trim()));
        final anyEng = valid.where((e) => RegExp(r'^english\b', caseSensitive: false).hasMatch(e['label'].toString().trim()));
        for (final e in (cleanEng.isNotEmpty ? cleanEng : anyEng).take(2)) {
          addSub('English (${e['label'].toString().trim()})', e['file'].toString(), 'en');
        }
      } catch (_) {}
    }

    Future<void> loadOpenSubtitles() async {
      try {
        final extData = await _tmdbGet('/${isSeries ? 'tv' : 'movie'}/$tmdbId/external_ids', {});
        final imdbId = (extData?['imdb_id'] ?? '').toString().trim();
        if (!RegExp(r'^tt\d+$', caseSensitive: false).hasMatch(imdbId)) return;
        final osUrl = isSeries
            ? 'https://opensubtitles-v3.strem.io/subtitles/series/$imdbId:$season:$episode.json'
            : 'https://opensubtitles-v3.strem.io/subtitles/movie/$imdbId.json';
        final res = await http
            .get(Uri.parse(osUrl), headers: const {'User-Agent': chromeUa})
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) return;
        final data = jsonDecode(res.body);
        final raw = (data is Map ? data['subtitles'] : null) as List?;
        if (raw == null) return;

        int scoreEntry(Map e) {
          final meta = '${e['subtitleFileName'] ?? ''} ${e['movieReleaseName'] ?? ''} ${e['releaseFormat'] ?? ''}';
          if (RegExp(r'\b(trailer|teaser|promo|sample)\b', caseSensitive: false).hasMatch(meta)) return -9999;
          var sc = 0;
          if (RegExp(r'\b(bluray|blu-ray|bdrip|web-dl|webdl|webrip|nf|netflix|dsnp|atvp)\b', caseSensitive: false).hasMatch(meta)) sc += 75;
          if (RegExp(r'\b(nf|netflix|amzn|dsnp|atvp|hmax)\b', caseSensitive: false).hasMatch(meta)) sc += 60;
          if (RegExp(r'\bhdtv\b', caseSensitive: false).hasMatch(meta)) sc -= 60;
          if (RegExp(r'\b(cam|hdcam|ts|hdts|telesync|screener)\b', caseSensitive: false).hasMatch(meta)) sc -= 220;
          return sc;
        }

        final indo = <({int score, String url})>[];
        final eng = <({int score, String url})>[];
        for (final item in raw.whereType<Map>()) {
          final url = (item['url'] ?? '').toString().trim();
          final lang = (item['lang'] ?? '').toString().trim();
          if (!url.startsWith('http')) continue;
          final sc = scoreEntry(item);
          if (sc < -100) continue;
          if (RegExp(r'^(ind|id|in)$', caseSensitive: false).hasMatch(lang)) {
            indo.add((score: sc, url: url));
          } else if (RegExp(r'^eng?$', caseSensitive: false).hasMatch(lang)) {
            eng.add((score: sc, url: url));
          }
        }
        indo.sort((a, b) => b.score.compareTo(a.score));
        eng.sort((a, b) => b.score.compareTo(a.score));
        for (final e in indo.take(3)) {
          addSub(e.score >= 70 ? 'Indonesia (BluRay/WEB-DL)' : 'Indonesia (OpenSubtitles)', e.url, 'id');
        }
        for (final e in eng.take(1)) {
          addSub('English (Reference)', e.url, 'en');
        }
      } catch (_) {}
    }

    await Future.wait([loadGranite(), loadOpenSubtitles()]);

    // If no native Indonesian subtitle exists (or as reliable ISP-safe backup for English-only K-Dramas),
    // synthesize a synced Indonesian track via on-device Google Translate from the best English reference track.
    final hasIndo = out.any((s) => s.lang == 'id');
    final engTracks = out.where((s) => s.lang == 'en').toList();
    if (engTracks.isNotEmpty) {
      final bestEng = engTracks.first;
      addSub(
        hasIndo ? 'Indonesia (Auto-Terjemah Cadangan)' : 'Indonesia (Auto-Terjemah)',
        'translate://id/${bestEng.url}',
        'id',
      );
    }

    out.sort((a, b) {
      int rank(SubtitleItem s) {
        if (s.lang == 'id' && !s.url.startsWith('translate://')) return 0;
        if (s.lang == 'id') return 1;
        if (s.lang == 'en') return 2;
        return 3;
      }
      return rank(a).compareTo(rank(b));
    });
    return out;
  }

  static Future<List<({String label, int height, int bandwidth, String url, bool useMasterFilter})>>
      fetchHlsQualityVariants(
    String masterUrl, {
    Map<String, String>? headers,
  }) async {
    try {
      final res = await http
          .get(Uri.parse(masterUrl), headers: headers ?? AppConstants.apiHeaders)
          .timeout(const Duration(seconds: 8));
      if (res.statusCode != 200) return [];
      final text = res.body;
      if (!text.trimLeft().startsWith('#EXTM3U') ||
          !text.contains('#EXT-X-STREAM-INF')) {
        return [];
      }
      // Keep separate audio-track playlists (e.g. VixSrc) selectable by filtering master in LocalHlsProxy
      final hasSeparateAudio = text.contains('TYPE=AUDIO');

      final baseUri = res.request?.url ?? Uri.parse(masterUrl);
      final lines = text.split(RegExp(r'\r?\n'));
      final variants =
          <({String label, int height, int bandwidth, String url, bool useMasterFilter})>[];
      final seenLabels = <String>{};

      for (int i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (!line.startsWith('#EXT-X-STREAM-INF:')) continue;
        String? nextUrl;
        for (int j = i + 1; j < lines.length; j++) {
          final cand = lines[j].trim();
          if (cand.isEmpty) continue;
          if (!cand.startsWith('#')) {
            nextUrl = cand;
          }
          break;
        }
        if (nextUrl == null) continue;

        final resMatch =
            RegExp(r'RESOLUTION=(\d+)x(\d+)', caseSensitive: false)
                .firstMatch(line);
        final bwMatch =
            RegExp(r'BANDWIDTH=(\d+)', caseSensitive: false).firstMatch(line);
        final w = resMatch != null ? int.tryParse(resMatch.group(1)!) ?? 0 : 0;
        final h = resMatch != null ? int.tryParse(resMatch.group(2)!) ?? 0 : 0;
        final effH = effectiveResolutionHeight(w, h);
        final bw = bwMatch != null ? int.tryParse(bwMatch.group(1)!) ?? 0 : 0;
        final label = effH >= 2000
            ? '4K'
            : effH > 0
                ? '${effH}p'
                : bw > 0
                    ? '${(bw / 1000).round()} kbps'
                    : 'HD';
        if (seenLabels.contains(label)) continue;
        seenLabels.add(label);

        final resolvedUrl =
            hasSeparateAudio ? masterUrl : baseUri.resolve(nextUrl).toString();
        variants.add((
          label: label,
          height: effH,
          bandwidth: bw,
          url: resolvedUrl,
          useMasterFilter: hasSeparateAudio,
        ));
      }

      variants.sort((a, b) {
        final cmpH = b.height.compareTo(a.height);
        return cmpH != 0 ? cmpH : b.bandwidth.compareTo(a.bandwidth);
      });
      return variants;
    } catch (_) {
      return [];
    }
  }

  static Future<String?> fetchVttText(String url) async {
    try {
      if (url.startsWith('translate://id/')) {
        final srcUrl = url.substring('translate://id/'.length);
        final engVtt = await fetchVttText(srcUrl);
        if (engVtt == null || engVtt.trim().isEmpty) return null;
        return await _translateVttToIndonesian(engVtt);
      }

      final headers = <String, String>{
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36',
      };
      if (url.contains('vdrk.site')) {
        headers['Referer'] = 'https://vidora.ac/';
      } else if (url.contains('vixsrc.to') || url.contains('vix-content.net')) {
        headers['Referer'] = 'https://vixsrc.to/';
      } else if (url.startsWith(AppConstants.baseApiUrl)) {
        headers.addAll(AppConstants.apiHeaders);
      }
      final res = await http
          .get(Uri.parse(Uri.encodeFull(url)), headers: headers)
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200 && res.body.trim().isNotEmpty) {
        final body = res.body;
        if (body.trimLeft().startsWith('#EXTM3U')) {
          final baseUri = res.request?.url ?? Uri.parse(url);
          final vttUrls = body
              .split(RegExp(r'\r?\n'))
              .map((l) => l.trim())
              .where((l) => l.isNotEmpty && !l.startsWith('#'))
              .map((l) => baseUri.resolve(l).toString())
              .toList();
          if (vttUrls.isEmpty) return null;
          final chunks = await Future.wait(
            vttUrls.take(12).map((u) async {
              try {
                final r = await http.get(Uri.parse(u), headers: headers).timeout(const Duration(seconds: 8));
                return r.statusCode == 200 ? r.body : '';
              } catch (_) {
                return '';
              }
            }),
          );
          final merged = chunks.where((c) => c.trim().isNotEmpty).join('\n\n');
          return merged.trim().isNotEmpty ? _normalizeSubtitleToVtt(merged) : null;
        }
        return _normalizeSubtitleToVtt(body);
      }
    } catch (_) {}
    return null;
  }

  static Future<String> _translateVttToIndonesian(String vtt) async {
    final blocks = vtt.split(RegExp(r'\n{2,}'));
    final cueIndices = <int>[];
    final cueHeaders = <int, String>{};
    final cueTexts = <int, String>{};

    for (int i = 0; i < blocks.length; i++) {
      final lines = blocks[i].split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();
      final tsIdx = lines.indexWhere((l) => l.contains('-->'));
      if (tsIdx == -1 || tsIdx + 1 >= lines.length) continue;
      final text = lines.sublist(tsIdx + 1).join(' ').replaceAll(RegExp(r'<[^>]+>'), '').trim();
      if (text.isEmpty) continue;
      cueIndices.add(i);
      cueHeaders[i] = lines[tsIdx];
      cueTexts[i] = text;
    }

    if (cueIndices.isEmpty) return vtt;

    final translatedMap = <int, String>{};
    const batchSize = 25;
    final batches = <List<int>>[];
    for (int i = 0; i < cueIndices.length; i += batchSize) {
      final end = (i + batchSize < cueIndices.length) ? i + batchSize : cueIndices.length;
      batches.add(cueIndices.sublist(i, end));
    }

    Future<void> translateBatch(List<int> batch) async {
      final joined = List.generate(
        batch.length,
        (k) => '[#$k] ${cueTexts[batch[k]]!.replaceAll('\n', ' ').trim()}',
      ).join('\n');
      try {
        final uri = Uri.https('translate.googleapis.com', '/translate_a/single', {
          'client': 'gtx',
          'sl': 'auto',
          'tl': 'id',
          'dt': 't',
          'q': joined,
        });
        final res = await http
            .get(uri, headers: const {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 10));
        if (res.statusCode != 200) return;
        final parsed = jsonDecode(res.body);
        if (parsed is! List || parsed.isEmpty || parsed[0] is! List) return;
        final sb = StringBuffer();
        for (final seg in parsed[0] as List) {
          if (seg is List && seg.isNotEmpty && seg[0] is String) {
            sb.write(seg[0] as String);
          }
        }
        final indexed = <int, String>{};
        for (final line in sb.toString().split('\n')) {
          final m = RegExp(r'^\[\s*#?\s*(\d+)\s*\]\s*(.+)$').firstMatch(line.trim());
          if (m != null) {
            final idx = int.tryParse(m.group(1)!);
            final txt = m.group(2)!.replaceAll('\u00A0', ' ').trim();
            if (idx != null && idx >= 0 && idx < batch.length && txt.isNotEmpty) {
              indexed[idx] = _naturalizeIndoSubtitle(txt);
            }
          }
        }
        for (int k = 0; k < batch.length; k++) {
          translatedMap[batch[k]] = indexed[k] ?? cueTexts[batch[k]]!;
        }
      } catch (_) {}
    }

    // Run 4 batches concurrently for fast full-episode translation (~2-3s)
    for (int i = 0; i < batches.length; i += 4) {
      final end = (i + 4 < batches.length) ? i + 4 : batches.length;
      await Future.wait(batches.sublist(i, end).map(translateBatch));
    }

    final out = StringBuffer('WEBVTT\n\n');
    for (final idx in cueIndices) {
      out.writeln(cueHeaders[idx]);
      out.writeln(translatedMap[idx] ?? cueTexts[idx]);
      out.writeln();
    }
    return out.toString();
  }

  static String _naturalizeIndoSubtitle(String text) {
    var out = text.replaceAll('\u00A0', ' ');
    out = out
        .replaceAll(RegExp(r'\bAnda sekalian\b', caseSensitive: false), 'kalian')
        .replaceAll(RegExp(r'\bAnda semua\b', caseSensitive: false), 'kalian semua')
        .replaceAll(RegExp(r'\bmilik Anda\b', caseSensitive: false), 'milikmu')
        .replaceAll(RegExp(r'\bkepada Anda\b', caseSensitive: false), 'padamu')
        .replaceAll(RegExp(r'\bpada Anda\b', caseSensitive: false), 'padamu')
        .replaceAll(RegExp(r'\buntuk Anda\b', caseSensitive: false), 'untukmu')
        .replaceAll(RegExp(r'\bdengan Anda\b', caseSensitive: false), 'denganmu')
        .replaceAll(RegExp(r'\btentang Anda\b', caseSensitive: false), 'tentangmu')
        .replaceAll(RegExp(r'\bdari Anda\b', caseSensitive: false), 'darimu')
        .replaceAll(RegExp(r'\boleh Anda\b', caseSensitive: false), 'olehmu')
        .replaceAll(RegExp(r'\bmenurut Anda\b', caseSensitive: false), 'menurutmu')
        .replaceAll(RegExp(r'\bApakah Anda\b'), 'Apa kamu')
        .replaceAll(RegExp(r'\bapakah Anda\b', caseSensitive: false), 'apa kamu');
    out = out.replaceAllMapped(RegExp(r'(^|[.!?]\s+|-\s+|<i>)\bAnda\b'), (m) => '${m[1]}Kamu');
    out = out.replaceAll(RegExp(r'\bAnda\b', caseSensitive: false), 'kamu');
    out = out.replaceAllMapped(RegExp(r'(^|[.!?]\s+|-\s+|<i>)\bsaya\b', caseSensitive: false), (m) => '${m[1]}Aku');
    out = out.replaceAll(RegExp(r'\bsaya\b', caseSensitive: false), 'aku');
    return out;
  }

  static String _normalizeSubtitleToVtt(String raw) {
    var text = raw.replaceAll('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    // Convert SRT timestamps (00:01:23,456 --> 00:01:25,789) to VTT dots
    text = text.replaceAllMapped(
      RegExp(r'(\d{1,2}:\d{2}:\d{2}),(\d{3})'),
      (m) => '${m[1]}.${m[2]}',
    );
    // Strip ASS brace tags like {\an8} and spam lines
    text = text.replaceAll(RegExp(r'\{\\[^}]+\}'), '');
    final spamRegex = RegExp(
      r'(subscene|opensubtitles\.org|klikxxi\.club|t\.me/|subtitles\s+by\s+|synced\s+by\s+)',
      caseSensitive: false,
    );
    final lines = text.split('\n').where((l) => !spamRegex.hasMatch(l)).join('\n');
    if (!lines.trimLeft().startsWith('WEBVTT')) {
      return 'WEBVTT\n\n$lines';
    }
    return lines;
  }

  static Future<IntroWindow?> getIntroWindow(
    String? tmdbId, {
    bool isSeries = false,
    int season = 1,
    int episode = 1,
  }) async {
    if (tmdbId == null || !RegExp(r'^\d+$').hasMatch(tmdbId)) return null;
    try {
      final qp = <String, String>{
        'tmdbId': tmdbId,
        'type': isSeries ? 'tv' : 'movie',
        if (isSeries) ...{'season': '$season', 'episode': '$episode'},
      };
      final uri = Uri.parse('${AppConstants.baseApiUrl}/api/intro').replace(queryParameters: qp);
      final res = await http.get(uri, headers: AppConstants.apiHeaders).timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final data = jsonDecode(res.body) as Map<String, dynamic>;
      final start = (data['start_sec'] as num?)?.toInt();
      final end = (data['end_sec'] as num?)?.toInt();
      if (start != null && end != null && end > start) {
        return IntroWindow(startSec: start, endSec: end);
      }
    } catch (_) {}
    return null;
  }
}

class _H264BitReader {
  final List<int> _data;
  int _pos = 0;

  _H264BitReader(this._data);

  int readBit() {
    final byteIdx = _pos >> 3;
    if (byteIdx >= _data.length) {
      throw RangeError('H.264 SPS truncated');
    }
    final bit = (_data[byteIdx] >> (7 - (_pos & 7))) & 1;
    _pos++;
    return bit;
  }

  int readBits(int n) {
    var v = 0;
    for (int i = 0; i < n; i++) {
      v = (v << 1) | readBit();
    }
    return v;
  }

  int readUe() {
    var zeros = 0;
    while (readBit() == 0) {
      zeros++;
      if (zeros > 31) {
        throw RangeError('Invalid Exp-Golomb code');
      }
    }
    return (1 << zeros) - 1 + readBits(zeros);
  }

  int readSe() {
    final v = readUe();
    return (v & 1) == 1 ? (v + 1) >> 1 : -(v >> 1);
  }
}

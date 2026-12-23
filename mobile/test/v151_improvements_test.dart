import 'package:flutter_test/flutter_test.dart';
import 'package:mcmovies/core/services/api_service.dart';
import 'package:mcmovies/models/media_item.dart';

void main() {
  group('MediaItem HD TMDB URLs', () {
    test('upgrades poster and backdrop sizes to original', () {
      const item = MediaItem(
        id: '969681',
        title: 'Spider-Man: Brand New Day',
        posterUrl: 'https://image.tmdb.org/t/p/w342/abc123.jpg',
        backdropUrl: 'https://image.tmdb.org/t/p/w780/def456.jpg',
      );
      expect(item.hdPosterUrl, 'https://image.tmdb.org/t/p/original/abc123.jpg');
      expect(item.hdBackdropUrl, 'https://image.tmdb.org/t/p/original/def456.jpg');
    });

    test('falls back cleanly when backdrop is empty and leaves non-TMDB URLs untouched', () {
      const item = MediaItem(
        id: '1',
        title: 'Custom',
        posterUrl: 'https://example.com/w500/poster.jpg',
        backdropUrl: '',
      );
      expect(item.hdPosterUrl, 'https://example.com/w500/poster.jpg');
      expect(item.hdBackdropUrl, 'https://example.com/w500/poster.jpg');
    });
  });

  group('ApiService.normalizeCloudXEmbedUrl', () {
    test('rewrites hgcloud, hglink, streamwish, playerwish, dhcplay, short.icu to imaxstreams.net', () {
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://hgcloud.to/e/xs6ednt0xkfw'),
        'https://imaxstreams.net/e/xs6ednt0xkfw',
      );
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://hglink.to/d/abc123'),
        'https://imaxstreams.net/e/abc123',
      );
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://streamwish.to/file/xyz999'),
        'https://imaxstreams.net/e/xyz999',
      );
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://playerwish.com/embed/qwe123'),
        'https://imaxstreams.net/e/qwe123',
      );
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://dhcplay.com/v/vid001'),
        'https://imaxstreams.net/e/vid001',
      );
      expect(
        ApiService.normalizeCloudXEmbedUrl('//short.icu/shortid'),
        'https://imaxstreams.net/shortid',
      );
    });

    test('preserves unrelated hosts like voe.sx and rejects non-http URLs', () {
      expect(
        ApiService.normalizeCloudXEmbedUrl('https://voe.sx/e/chv2l4lnfcar'),
        'https://voe.sx/e/chv2l4lnfcar',
      );
      expect(ApiService.normalizeCloudXEmbedUrl('javascript:alert(1)'), isNull);
    });
  });

  group('ApiService.unpackPacker', () {
    test('unpacks Dean Edwards P.A.C.K.E.R payload without eval', () {
      const packed =
          "eval(function(p,a,c,k,e,d){while(c--)if(k[c])p=p.replace(new RegExp('\\\\b'+c.toString(a)+'\\\\b','g'),k[c]);return p}('0 1=\"2://3.4/5/6.7\";',8,8,'var|file|https|premilkyway|com|hls2|master|m3u8'.split('|'),0,{}))";
      final unpacked = ApiService.unpackPacker(packed);
      expect(unpacked, contains('https://premilkyway.com/hls2/master.m3u8'));
    });

    test('returns empty string when input has no packer block', () {
      expect(ApiService.unpackPacker('<html><body>plain</body></html>'), isEmpty);
    });
  });

  group('ApiService.isRecentReleaseDate', () {
    test('accepts dates within range and rejects old, future, or invalid dates', () {
      expect(ApiService.isRecentReleaseDate('2026-12-15', '2025-12-23', '2026-12-23'), isTrue);
      expect(ApiService.isRecentReleaseDate('2025-12-23', '2025-12-23', '2026-12-23'), isTrue);
      expect(ApiService.isRecentReleaseDate('1989-12-17', '2025-12-23', '2026-12-23'), isFalse);
      expect(ApiService.isRecentReleaseDate('2010-07-11', '2025-12-23', '2026-12-23'), isFalse);
      expect(ApiService.isRecentReleaseDate('2024-02-28', '2025-12-23', '2026-12-23'), isFalse);
      expect(ApiService.isRecentReleaseDate('2027-01-01', '2025-12-23', '2026-12-23'), isFalse);
      expect(ApiService.isRecentReleaseDate('', '2025-12-23', '2026-12-23'), isFalse);
      expect(ApiService.isRecentReleaseDate('2026-12', '2025-12-23', '2026-12-23'), isFalse);
    });
  });

  group('ApiService.interleaveMediaLists', () {
    test('alternates items 1:1, deduplicates by mediaType+id, and respects limit', () {
      final movies = [
        const MediaItem(id: '1', title: 'Movie 1', mediaType: 'movie'),
        const MediaItem(id: '2', title: 'Movie 2', mediaType: 'movie'),
        const MediaItem(id: '1', title: 'Movie 1 Dup', mediaType: 'movie'),
        const MediaItem(id: '3', title: 'Movie 3', mediaType: 'movie'),
      ];
      final series = [
        const MediaItem(id: '1', title: 'Series 1', mediaType: 'tv'),
        const MediaItem(id: '10', title: 'Series 10', mediaType: 'tv'),
        const MediaItem(id: '11', title: 'Series 11', mediaType: 'tv'),
      ];

      final mixed = ApiService.interleaveMediaLists(movies, series, limit: 5);
      expect(mixed.map((e) => '${e.mediaType}_${e.id}').toList(), [
        'movie_1',
        'tv_1',
        'movie_2',
        'tv_10',
        'tv_11',
      ]);
    });
  });
}

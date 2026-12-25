import 'dart:typed_data';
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

  group('ApiService TS/H.264 resolution probe', () {
    test('maps CinemaScope and standard dimensions accurately', () {
      expect(ApiService.qualityLabelFromDimensions(1920, 800), '1080p');
      expect(ApiService.qualityLabelFromDimensions(1920, 1080), '1080p');
      expect(ApiService.qualityLabelFromDimensions(3840, 1600), '4K');
      expect(ApiService.qualityLabelFromDimensions(1356, 720), '720p');
      expect(ApiService.qualityLabelFromDimensions(1152, 480), '480p');
      expect(ApiService.qualityLabelFromDimensions(640, 360), '360p');
    });

    test('validates MPEG-TS sync bytes and rejects 72-byte WebP decoy', () {
      final webpDecoy = Uint8List.fromList([
        0x52, 0x49, 0x46, 0x46, 0x40, 0x00, 0x00, 0x00,
        0x57, 0x45, 0x42, 0x50,
        ...List.filled(60, 0),
      ]);
      expect(ApiService.hasValidMpegTsSync(webpDecoy), isFalse);

      final ts = Uint8List(64 + 188 * 3);
      ts[64] = 0x47;
      ts[64 + 188] = 0x47;
      ts[64 + 376] = 0x47;
      expect(ApiService.hasValidMpegTsSync(ts), isTrue);

      final tsZero = Uint8List(188 * 3);
      tsZero[0] = 0x47;
      tsZero[188] = 0x47;
      tsZero[376] = 0x47;
      expect(ApiService.hasValidMpegTsSync(tsZero), isTrue);
    });

    test('decodes synthetic H.264 Baseline SPS inside MPEG-TS to 1920x800', () {
      // Build RBSP bits for H.264 Baseline (profile_idc=66, level=40) 1920x800:
      // pic_width_in_mbs_minus1 = 119 (120 * 16 = 1920)
      // pic_height_in_map_units_minus1 = 49 (50 * 16 = 800)
      final bits = <int>[];
      void writeBits(int val, int n) {
        for (int i = n - 1; i >= 0; i--) {
          bits.add((val >> i) & 1);
        }
      }
      void writeUe(int val) {
        final codeNum = val + 1;
        final len = codeNum.bitLength;
        for (int i = 0; i < len - 1; i++) {
          bits.add(0);
        }
        writeBits(codeNum, len);
      }

      writeBits(66, 8); // profile_idc = Baseline
      writeBits(0, 8); // constraints
      writeBits(40, 8); // level_idc = 4.0
      writeUe(0); // seq_parameter_set_id
      writeUe(0); // log2_max_frame_num_minus4
      writeUe(0); // pic_order_cnt_type
      writeUe(0); // log2_max_pic_order_cnt_lsb_minus4
      writeUe(4); // max_num_ref_frames
      writeBits(0, 1); // gaps_in_frame_num_value_allowed_flag
      writeUe(119); // pic_width_in_mbs_minus1 -> 1920
      writeUe(49); // pic_height_in_map_units_minus1 -> 800
      writeBits(1, 1); // frame_mbs_only_flag
      writeBits(1, 1); // direct_8x8_inference_flag
      writeBits(0, 1); // frame_cropping_flag
      writeBits(0, 1); // vui_parameters_present_flag
      writeBits(1, 1); // rbsp_stop_one_bit
      while (bits.length % 8 != 0) {
        bits.add(0);
      }

      final spsRbsp = <int>[];
      for (int i = 0; i < bits.length; i += 8) {
        int b = 0;
        for (int j = 0; j < 8; j++) {
          b = (b << 1) | bits[i + j];
        }
        spsRbsp.add(b);
      }

      // Wrap Annex-B SPS inside 3 MPEG-TS packets on video PID 0x100
      final ts = Uint8List(188 * 3);
      for (int pkt = 0; pkt < 3; pkt++) {
        final base = pkt * 188;
        ts[base] = 0x47;
        ts[base + 1] = 0x01; // PID 0x0100
        ts[base + 2] = 0x00;
        ts[base + 3] = 0x10 | pkt; // payload only
      }
      final annexB = [0x00, 0x00, 0x01, 0x67, ...spsRbsp];
      ts.setRange(4, 4 + annexB.length, annexB);

      final res = ApiService.detectH264ResolutionFromTs(ts);
      expect(res, isNotNull);
      expect(res!.width, 1920);
      expect(res.height, 800);
      expect(ApiService.qualityLabelFromDimensions(res.width, res.height), '1080p');

      final webpDecoy = Uint8List(72);
      expect(ApiService.detectH264ResolutionFromTs(webpDecoy), isNull);
    });
  });
}

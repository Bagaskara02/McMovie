import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mcmovies/core/services/api_service.dart';
import 'package:mcmovies/models/media_item.dart';

void main() {
  test('Signal (2016) S1E1 & S1E2 rank NF.WEB-DL Indonesian subtitle #1', () async {
    final s1e1 = await ApiService.fetchFallbackSubtitles('64840', isSeries: true, season: 1, episode: 1);
    final idSubs1 = s1e1.where((s) => s.lang == 'id').toList();
    expect(idSubs1, isNotEmpty);
    final body1 = (await http.get(Uri.parse(idSubs1.first.url))).body;
    final cueCount1 = RegExp(r'-->').allMatches(body1).length;
    expect(cueCount1, greaterThanOrEqualTo(950)); // E01.Signal.2016.NF.WEB-DL.srt has 972 cues (vs 903 for drifted cuts)

    final s1e2 = await ApiService.fetchFallbackSubtitles('64840', isSeries: true, season: 1, episode: 2);
    final idSubs2 = s1e2.where((s) => s.lang == 'id').toList();
    expect(idSubs2, isNotEmpty);
    final body2 = (await http.get(Uri.parse(idSubs2.first.url))).body;
    final cueCount2 = RegExp(r'-->').allMatches(body2).length;
    expect(cueCount2, greaterThan(700)); // E02.Signal.2016.NF.WEB-DL.srt (782 cues)
  });

  test('Signal (2016) S1E3 provides clean English reference for auto-translate fallback', () async {
    final s1e3 = await ApiService.fetchFallbackSubtitles('64840', isSeries: true, season: 1, episode: 3);
    final enSubs3 = s1e3.where((s) => s.lang == 'en').toList();
    expect(enSubs3, isNotEmpty);
  });

  test('Signal (2016) S1E1 prioritizes Korean Ori stream matching NF.WEB-DL timing over drifted vixsrc', () async {
    const item = MediaItem(
      id: '64840',
      tmdbId: '64840',
      title: 'Signal',
      mediaType: 'tv',
      originalLanguage: 'ko',
    );
    final res = await ApiService.extractStreams(item, season: 1, episode: 1);
    expect(res.streams, isNotEmpty);
    expect(res.streams.first.label, contains('Ori'));
  });

  test('Signal (2016) S1E7 Auto-Terjemah produces shift-proof clean Indonesian cues', () async {
    final vtt = await ApiService.fetchVttText(
      'translate://id/https://subs5.strem.io/en/download/subencoding-stremio-utf8/src-api/file/1961163926',
    );
    expect(vtt, isNotNull);
    expect(vtt!, startsWith('WEBVTT'));
    expect(vtt, isNot(contains('[#0]')));
    expect(vtt, isNot(contains('\u00A0')));
    expect(RegExp(r'\bAnda\b', caseSensitive: false).hasMatch(vtt), isFalse);
  });
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';
import '../core/constants/app_constants.dart';
import '../core/services/api_service.dart';
import '../core/services/device_control_service.dart';
import '../core/services/local_hls_proxy.dart';
import '../core/services/storage_service.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';

enum VideoFitMode {
  fit('Pas Layar', BoxFit.contain),
  cover('Penuh', BoxFit.cover),
  fill('Regang', BoxFit.fill);

  final String label;
  final BoxFit boxFit;
  const VideoFitMode(this.label, this.boxFit);
}

class _SubtitleCue {
  final int startMs;
  final int endMs;
  final String text;

  const _SubtitleCue({
    required this.startMs,
    required this.endMs,
    required this.text,
  });
}

int? _parseSubTimestampMs(String raw) {
  final clean = raw.trim().replaceAll(',', '.');
  final m = RegExp(r'^(?:(\d+):)?(\d{1,2}):(\d{2})(?:\.(\d{1,3}))?$').firstMatch(clean);
  if (m == null) return null;
  final h = m.group(1) != null ? int.tryParse(m.group(1)!) ?? 0 : 0;
  final min = int.tryParse(m.group(2)!) ?? 0;
  final sec = int.tryParse(m.group(3)!) ?? 0;
  final msRaw = (m.group(4) ?? '0').padRight(3, '0');
  final ms = int.tryParse(msRaw.substring(0, 3)) ?? 0;
  return ((h * 3600 + min * 60 + sec) * 1000) + ms;
}

String _cleanCueText(String raw) {
  return raw
      .replaceAll(RegExp(r'\{\\[^}]*\}'), '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&amp;', '&')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .trim();
}

final RegExp _watermarkCueRegex = RegExp(
  r'\b(indoxxi|idlix|idfl|subscene\.com|opensubtitles\.org|yifysubtitles|lebah\s*ganteng|pein\s*akatsuki|kresna|sleepy_?boy|drafeir|mie\s*(?:goreng\s*)?cakalang|galank87|battosai212|dennyhajime|fuj69film|nonton\s*film\s*&?\s*serial\s*subtitle\s*indonesia|diterjemahkan\s*oleh|terjemahan\s*subtitel|subtitles?\s*(?:by|presented\s*by|oleh)|subbed\s*by|resync\s*by|sync\s*(?:and|&)\s*corrected\s*by|iklan(?:kan)?\s*produk|dukung\s*kami|support\s*dengan\s*like|anggota\s*vip|follow\s*(?:ig|instagram|twitter|tiktok))\b',
  caseSensitive: false,
);

bool _isWatermarkCue(String text) {
  if (text.isEmpty) return true;
  return _watermarkCueRegex.hasMatch(text);
}

({double bestShiftSec, double bestIoU, double zeroIoU, double driftSec}) _computeSpeechAlignment(
  List<_SubtitleCue> idCues,
  List<_SubtitleCue> enCues,
) {
  if (idCues.length < 45 || enCues.length < 45) {
    return (bestShiftSec: 0.0, bestIoU: 0.0, zeroIoU: 0.0, driftSec: 0.0);
  }
  final maxMs = idCues.last.endMs > enCues.last.endMs ? idCues.last.endMs : enCues.last.endMs;
  final bins = ((maxMs / 500).ceil() + 120).clamp(200, 44000);
  final idArr = Uint8List(bins);
  final enArr = Uint8List(bins);

  for (final c in idCues) {
    if (c.startMs < 40000 || (c.endMs - c.startMs) > 18000) continue;
    final s = (c.startMs ~/ 500).clamp(0, bins - 1);
    final e = ((c.endMs + 499) ~/ 500).clamp(0, bins - 1);
    for (int i = s; i <= e; i++) {
      idArr[i] = 1;
    }
  }
  for (final c in enCues) {
    if (c.startMs < 40000 || (c.endMs - c.startMs) > 18000) continue;
    final s = (c.startMs ~/ 500).clamp(0, bins - 1);
    final e = ((c.endMs + 499) ~/ 500).clamp(0, bins - 1);
    for (int i = s; i <= e; i++) {
      enArr[i] = 1;
    }
  }

  double evalRange(int sb, int step, int rangeStart, int rangeEnd) {
    int inter = 0, uni = 0;
    final start = rangeStart > -sb ? rangeStart : -sb;
    final end = rangeEnd < (bins - sb) ? rangeEnd : (bins - sb);
    for (int i = start; i < end; i += step) {
      final a = idArr[i];
      final b = enArr[i + sb];
      if ((a | b) != 0) {
        uni++;
        if ((a & b) != 0) inter++;
      }
    }
    return uni > 0 ? inter / uni : 0.0;
  }

  double evalShift(int sb, int step) => evalRange(sb, step, 80, bins - 80);

  int bestSb = 0;
  double bestIoU = evalShift(0, 2);
  for (int sb = -60; sb <= 60; sb++) {
    final sc = evalShift(sb, 3);
    if (sc > bestIoU) {
      bestIoU = sc;
      bestSb = sb;
    }
  }

  int refinedSb = bestSb;
  double refinedIoU = evalShift(bestSb, 1);
  final exactZero = evalShift(0, 1);
  final lo = (bestSb - 3) < -60 ? -60 : (bestSb - 3);
  final hi = (bestSb + 3) > 60 ? 60 : (bestSb + 3);
  for (int sb = lo; sb <= hi; sb++) {
    final sc = evalShift(sb, 1);
    if (sc > refinedIoU) {
      refinedIoU = sc;
      refinedSb = sb;
    }
  }

  // Split-half drift check: catches FPS / different-cut drift (+35s in 2nd half)
  double driftSec = 0.0;
  if (bins > 1200) {
    final mid = bins ~/ 2;
    int sb1 = 0, sb2 = 0;
    double b1 = -1.0, b2 = -1.0;
    for (int sb = -60; sb <= 60; sb += 2) {
      final s1 = evalRange(sb, 3, 80, mid);
      if (s1 > b1) {
        b1 = s1;
        sb1 = sb;
      }
      final s2 = evalRange(sb, 3, mid, bins - 80);
      if (s2 > b2) {
        b2 = s2;
        sb2 = sb;
      }
    }
    driftSec = ((sb1 - sb2).abs()) / 2.0;
  }

  return (
    bestShiftSec: refinedSb / 2.0,
    bestIoU: refinedIoU,
    zeroIoU: exactZero,
    driftSec: driftSec,
  );
}

List<_SubtitleCue> _parseSubtitleCues(String rawText) {
  final clean = rawText
      .replaceFirst('\uFEFF', '')
      .replaceAll('\r\n', '\n')
      .replaceAll(RegExp(r'(\d{2}:\d{2}:\d{2}),(\d{3})'), r'$1.$2');
  final lines = clean.split('\n');
  final cues = <_SubtitleCue>[];
  int i = 0;

  while (i < lines.length) {
    final line = lines[i].trim();
    if (line.contains('-->')) {
      final arrowIdx = line.indexOf('-->');
      final startMs = _parseSubTimestampMs(line.substring(0, arrowIdx));
      final endToken = line
          .substring(arrowIdx + 3)
          .trim()
          .split(RegExp(r'\s+'))
          .first;
      final endMs = _parseSubTimestampMs(endToken);
      i++;
      final buf = <String>[];
      while (i < lines.length && lines[i].trim().isNotEmpty) {
        buf.add(lines[i]);
        i++;
      }
      if (startMs != null && endMs != null && endMs > startMs) {
        final cleaned = _cleanCueText(buf.join('\n'));
        if (cleaned.isNotEmpty && !_isWatermarkCue(cleaned)) {
          cues.add(_SubtitleCue(startMs: startMs, endMs: endMs, text: cleaned));
        }
      }
    } else {
      i++;
    }
  }
  return cues;
}

class PlayerScreen extends StatefulWidget {
  final MediaItem item;
  final int season;
  final int episode;
  final List<EpisodeItem> episodes;
  final int? startPositionSeconds;

  const PlayerScreen({
    super.key,
    required this.item,
    this.season = 1,
    this.episode = 1,
    this.episodes = const [],
    this.startPositionSeconds,
  });

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  VideoPlayerController? _controller;
  List<StreamSource> _sources = [];
  List<SubtitleItem> _subtitles = [];
  int _activeSubtitleIndex = -1;
  int _activeSourceIndex = 0;
  List<({String label, int height, int bandwidth, String url, bool useMasterFilter})>
      _qualityVariants = [];
  int _activeQualityIndex = -1; // -1 = Auto
  bool _switchingQuality = false;
  SubtitlePrefs _subPrefs = const SubtitlePrefs();
  double _autoSubOffsetSec = 0.0;
  double _streamBaseOffsetSec = 0.0;
  final Set<int> _triedSyncSourceIndices = <int>{};
  bool _userPickedSubtitle = false;
  final Map<String, List<_SubtitleCue>> _parsedSubCache = {};
  List<_SubtitleCue> _cues = [];
  final ValueNotifier<String> _activeCueNotifier = ValueNotifier<String>('');
  bool _draggingSub = false;

  late int _season;
  late int _episode;
  late List<EpisodeItem> _episodes;
  int _numberOfSeasons = 1;
  bool _loadingSeasonEps = false;

  bool _loadingSources = true;
  bool _playerReady = false;
  bool _playerError = false;
  String _errorMessage = '';

  bool _showControls = true;
  bool _isLocked = false;
  Timer? _hideTimer;
  Timer? _progressTimer;
  bool _hasSeekedInitial = false;

  VideoFitMode _fitMode = VideoFitMode.fit;
  double _playbackSpeed = 1.0;

  IntroWindow? _introWindow;
  bool _introDismissed = false;

  double _brightness = 0.5;
  double _volume = 0.5;
  bool _showBrightnessHud = false;
  bool _showVolumeHud = false;
  Timer? _hudTimer;

  bool _verticalDraggingLeft = false;
  bool _verticalDraggingRight = false;

  bool _horizontalDragging = false;
  Duration _seekPreviewPos = Duration.zero;
  int _seekDeltaSeconds = 0;

  int _doubleTapDelta = 0;
  bool _showDoubleTapHud = false;
  Timer? _doubleTapTimer;

  @override
  void initState() {
    super.initState();
    _season = widget.season;
    _episode = widget.episode;
    _episodes = List<EpisodeItem>.from(widget.episodes);
    _numberOfSeasons = widget.item.numberOfSeasons > 0 ? widget.item.numberOfSeasons : 1;
    _enterFullscreen();
    _initDeviceControls();
    _loadSubtitlePrefs();
    _ensureSeriesEpisodes();
    _loadAndPlay();
  }

  Future<void> _loadSubtitlePrefs() async {
    final loaded = await StorageService.getSubtitlePrefs();
    if (!mounted) return;
    // Never carry over a manual offset from a different movie/episode session
    setState(() {
      _subPrefs = loaded.copyWith(offsetSec: 0.0);
    });
    _activeCueNotifier.value = _lookupCueText(_controller?.value.position ?? Duration.zero);
  }

  void _updateSubPrefs(SubtitlePrefs next) {
    setState(() {
      _subPrefs = next;
    });
    _activeCueNotifier.value = _lookupCueText(_controller?.value.position ?? Duration.zero);
    // Persist visual styling only (offsetSec is per-session)
    StorageService.saveSubtitlePrefs(next.copyWith(offsetSec: 0.0));
  }

  double get _effectiveOffsetSec =>
      ((_streamBaseOffsetSec + _autoSubOffsetSec + _subPrefs.offsetSec) * 10).roundToDouble() / 10.0;

  String _lookupCueText(Duration position) {
    if (_activeSubtitleIndex < 0 || _cues.isEmpty) return '';
    final shiftedMs =
        position.inMilliseconds - (_effectiveOffsetSec * 1000).round();
    final hits = <String>[];
    for (final c in _cues) {
      if (shiftedMs >= c.startMs && shiftedMs <= c.endMs) {
        hits.add(c.text);
      } else if (c.startMs > shiftedMs && hits.isNotEmpty) {
        break;
      }
    }
    return hits.join('\n');
  }

  TextStyle _resolvedSubTextStyle({bool strokePass = false}) {
    final base = TextStyle(
      fontSize: _subPrefs.fontSize,
      fontWeight: FontWeight.w600,
      color: strokePass ? null : Color(_subPrefs.colorValue),
      foreground: strokePass
          ? (Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.2
            ..strokeJoin = StrokeJoin.round
            ..color = Colors.black)
          : null,
      height: 1.3,
      shadows: strokePass
          ? null
          : const [
              Shadow(color: Colors.black, blurRadius: 6, offset: Offset(0, 1)),
            ],
    );
    switch (_subPrefs.fontId) {
      case 'sans':
        return base.copyWith(fontFamily: 'sans-serif');
      case 'serif':
        return base.copyWith(fontFamily: 'serif');
      case 'mono':
        return base.copyWith(fontFamily: 'monospace');
      case 'poppins':
      default:
        return GoogleFonts.poppins(textStyle: base);
    }
  }

  Widget _buildStyledSubtitleText(String text) {
    if (!_subPrefs.hasStroke) {
      return Text(
        text,
        textAlign: TextAlign.center,
        style: _resolvedSubTextStyle(),
      );
    }
    return Stack(
      alignment: Alignment.center,
      children: [
        Text(
          text,
          textAlign: TextAlign.center,
          style: _resolvedSubTextStyle(strokePass: true),
        ),
        Text(
          text,
          textAlign: TextAlign.center,
          style: _resolvedSubTextStyle(),
        ),
      ],
    );
  }

  Future<void> _ensureSeriesEpisodes() async {
    if (!widget.item.isSeries) return;
    if (widget.item.isDubIndo) {
      if (_episodes.isEmpty && widget.item.dubEpisodes.isNotEmpty) {
        setState(() => _episodes = List<EpisodeItem>.from(widget.item.dubEpisodes));
      }
      return;
    }
    if (_episodes.isNotEmpty || widget.item.tmdbId == null) return;
    setState(() => _loadingSeasonEps = true);
    try {
      final results = await Future.wait([
        ApiService.getDetails(widget.item.tmdbId!, 'tv'),
        ApiService.getSeasonEpisodes(widget.item.tmdbId!, _season),
      ]);
      if (!mounted) return;
      final detail = results[0] as MediaItem?;
      final eps = results[1] as List<EpisodeItem>;
      setState(() {
        if (detail != null && detail.numberOfSeasons > 0) {
          _numberOfSeasons = detail.numberOfSeasons;
        }
        _episodes = eps;
        _loadingSeasonEps = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingSeasonEps = false);
    }
  }

  Future<void> _enterFullscreen() async {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    await DeviceControlService.setKeepScreenOn(true);
  }

  Future<void> _exitFullscreen() async {
    await DeviceControlService.setKeepScreenOn(false);
    await DeviceControlService.resetBrightness();
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    final view = WidgetsBinding.instance.platformDispatcher.views.first;
    final shortestSide = view.physicalSize.shortestSide / view.devicePixelRatio;
    if (shortestSide >= 600) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
    }
  }

  Future<void> _initDeviceControls() async {
    final b = await DeviceControlService.getBrightness();
    final v = await DeviceControlService.getVolume();
    if (mounted) {
      setState(() {
        _brightness = b;
        _volume = v;
      });
    }
  }

  Future<void> _loadAndPlay() async {
    _triedSyncSourceIndices.clear();
    setState(() {
      _loadingSources = true;
      _playerError = false;
      _playerReady = false;
      _errorMessage = '';
      _introDismissed = false;
    });

    EpisodeItem? matchedEp;
    for (final ep in _episodes) {
      if (ep.episodeNumber == _episode) {
        matchedEp = ep;
        break;
      }
    }

    final results = await Future.wait([
      ApiService.extractStreams(
        widget.item,
        season: _season,
        episode: _episode,
        episodeStreamUrl: matchedEp?.streamUrl,
      ),
      ApiService.getIntroWindow(
        widget.item.tmdbId,
        isSeries: widget.item.isSeries,
        season: _season,
        episode: _episode,
      ),
    ]);

    if (!mounted) return;
    final extracted = results[0] as ({
      List<StreamSource> streams,
      List<SubtitleItem> subtitles,
    });
    final intro = results[1] as IntroWindow?;

    final defaultSubIdx = extracted.subtitles.indexWhere((s) => s.lang == 'id');

    setState(() {
      _sources = extracted.streams;
      _subtitles = extracted.subtitles;
      _activeSubtitleIndex = defaultSubIdx;
      _introWindow = intro;
      _loadingSources = false;
    });

    if (_sources.isEmpty) {
      setState(() {
        _playerError = true;
        _errorMessage = 'Stream belum tersedia untuk judul ini.';
      });
      return;
    }

    await _initControllerAt(0);
  }

  Future<void> _initControllerAt(int index, {Duration? resumeAt}) async {
    if (index < 0 || index >= _sources.length) {
      if (mounted) {
        setState(() {
          _playerError = true;
          _errorMessage = 'Semua server gagal memutar video. Coba ganti server atau judul lain.';
        });
      }
      return;
    }

    await _disposeController();
    _activeSourceIndex = index;
    _qualityVariants = [];
    _activeQualityIndex = -1;
    final source = _sources[index];

    if (mounted) {
      setState(() {
        _playerReady = false;
        _playerError = false;
      });
    }

    try {
      var loadedVariants = <({String label, int height, int bandwidth, String url, bool useMasterFilter})>[];
      var lockedQualityIdx = -1;

      // Pre-load HLS variants and lock to HD/1080p by default so ExoPlayer ABR never drops to 360p
      if (source.type == 'hls') {
        loadedVariants = await ApiService.fetchHlsQualityVariants(
          source.url,
          headers: source.headers ?? AppConstants.apiHeaders,
        );
        if (loadedVariants.isNotEmpty) {
          final idx1080 = loadedVariants.indexWhere((v) => v.height >= 1000 && v.height <= 1200);
          final idx720 = loadedVariants.indexWhere((v) => v.height >= 700 && v.height < 1000);
          final idx4k = loadedVariants.indexWhere((v) => v.height >= 2000);
          final idx480 = loadedVariants.indexWhere((v) => v.height >= 480);
          if (idx1080 >= 0) {
            lockedQualityIdx = idx1080;
          } else if (idx720 >= 0) {
            lockedQualityIdx = idx720;
          } else if (idx4k >= 0) {
            lockedQualityIdx = idx4k;
          } else if (idx480 >= 0) {
            lockedQualityIdx = idx480;
          }
        }
      }

      final prefAudio = widget.item.originalLanguage.isNotEmpty
          ? widget.item.originalLanguage
          : (widget.item.badge.toLowerCase().contains('drakor') ||
                  widget.item.badge.toLowerCase().contains('k-drama')
              ? 'ko'
              : '');

      // Try primary variant, plus 1 fallback HD variant on the same server if initialization fails
      final candidateQualityIdxs = <int>[lockedQualityIdx];
      if (lockedQualityIdx >= 0) {
        final fallback720 = loadedVariants.indexWhere(
          (v) => v.height >= 700 && loadedVariants.indexOf(v) != lockedQualityIdx,
        );
        final fallbackAny = fallback720 >= 0
            ? fallback720
            : loadedVariants.indexWhere(
                (v) => v.height >= 480 && loadedVariants.indexOf(v) != lockedQualityIdx,
              );
        if (fallbackAny >= 0) {
          candidateQualityIdxs.add(fallbackAny);
        }
      }

      VideoPlayerController? readyCtrl;
      var activeQualityIdx = lockedQualityIdx;
      Object? lastErr;

      for (final qIdx in candidateQualityIdxs) {
        final chosenVariant = (qIdx >= 0 && qIdx < loadedVariants.length)
            ? loadedVariants[qIdx]
            : null;
        final useMasterFilter = chosenVariant?.useMasterFilter == true;
        final chosenUrl =
            (chosenVariant != null && !useMasterFilter) ? chosenVariant.url : source.url;
        final useProxy =
            useMasterFilter || LocalHlsProxy.needsLocalProxy(chosenUrl, source.type);
        final playUrl = useProxy
            ? await LocalHlsProxy.instance.buildProxyUrl(
                chosenUrl,
                headers: source.headers ?? AppConstants.apiHeaders,
                preferredAudioLang: prefAudio,
                lockedHeight: useMasterFilter ? chosenVariant?.height : null,
                minAutoHeight: 720,
              )
            : chosenUrl;
        final ctrl = VideoPlayerController.networkUrl(
          Uri.parse(playUrl),
          formatHint: source.type == 'hls' ? VideoFormat.hls : VideoFormat.other,
          httpHeaders: useProxy ? const {} : (source.headers ?? AppConstants.apiHeaders),
        );
        try {
          await ctrl.initialize().timeout(const Duration(seconds: 20));
          readyCtrl = ctrl;
          activeQualityIdx = qIdx;
          break;
        } catch (err) {
          lastErr = err;
          await ctrl.dispose();
        }
      }

      if (readyCtrl == null) {
        throw lastErr ?? Exception('Gagal inisialisasi video');
      }
      final ctrl = readyCtrl;
      _controller = ctrl;
      if (!mounted) {
        await ctrl.dispose();
        return;
      }

      if (resumeAt != null &&
          resumeAt.inSeconds > 2 &&
          ctrl.value.duration > resumeAt + const Duration(seconds: 3)) {
        await ctrl.seekTo(resumeAt);
      } else if (!_hasSeekedInitial &&
          widget.startPositionSeconds != null &&
          widget.startPositionSeconds! > 5 &&
          ctrl.value.duration.inSeconds > widget.startPositionSeconds! + 10) {
        await ctrl.seekTo(Duration(seconds: widget.startPositionSeconds!));
        _hasSeekedInitial = true;
      }

      await ctrl.setPlaybackSpeed(_playbackSpeed);
      await _applySubtitleToController(ctrl, _activeSubtitleIndex);
      unawaited(_autoVerifyAndAlignSubtitles(ctrl.value.duration.inSeconds));
      await ctrl.play();

      ctrl.addListener(_onPlayerTick);
      _startProgressSaver();
      _resetHideTimer();

      setState(() {
        _qualityVariants = loadedVariants;
        _activeQualityIndex = activeQualityIdx;
        _playerReady = true;
        _playerError = false;
      });
    } catch (e) {
      debugPrint('Source ${source.label} failed: $e');
      if (mounted && index + 1 < _sources.length) {
        await _initControllerAt(index + 1);
      } else if (mounted) {
        setState(() {
          _playerError = true;
          _errorMessage = 'Gagal memuat stream (${source.label}).';
        });
      }
    }
  }

  void _onPlayerTick() {
    if (!mounted || _controller == null) return;
    if (_controller!.value.hasError && !_playerError) {
      final resumePos = _controller!.value.position;
      if (_activeSourceIndex + 1 < _sources.length) {
        _initControllerAt(_activeSourceIndex + 1, resumeAt: resumePos);
      } else {
        setState(() {
          _playerError = true;
          _errorMessage = _controller!.value.errorDescription ?? 'Pemutaran terhenti.';
        });
      }
      return;
    }
    if (!_horizontalDragging) {
      final cueTxt = _lookupCueText(_controller!.value.position);
      if (cueTxt != _activeCueNotifier.value) {
        _activeCueNotifier.value = cueTxt;
      }
    }
  }

  void _startProgressSaver() {
    _progressTimer?.cancel();
    _progressTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
  }

  Future<void> _saveProgress() async {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final pos = ctrl.value.position.inSeconds;
    final dur = ctrl.value.duration.inSeconds;
    if (pos < 3) return;
    await StorageService.saveWatchProgress(
      WatchHistoryEntry(
        item: widget.item,
        positionSeconds: pos,
        durationSeconds: dur,
        season: _season,
        episode: _episode,
        episodeTitle: widget.item.isSeries ? 'S$_season E$_episode' : '',
        updatedAtMs: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  Future<void> _disposeController() async {
    _progressTimer?.cancel();
    final ctrl = _controller;
    _controller = null;
    if (ctrl != null) {
      ctrl.removeListener(_onPlayerTick);
      await ctrl.dispose();
    }
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _hudTimer?.cancel();
    _doubleTapTimer?.cancel();
    _activeCueNotifier.dispose();
    _saveProgress();
    _disposeController();
    _exitFullscreen();
    super.dispose();
  }

  void _resetHideTimer() {
    _hideTimer?.cancel();
    if (_controller?.value.isPlaying == true) {
      _hideTimer = Timer(const Duration(seconds: 4), () {
        if (mounted && _showControls) {
          setState(() => _showControls = false);
        }
      });
    }
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) _resetHideTimer();
  }

  void _togglePlayPause() {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    if (ctrl.value.isPlaying) {
      ctrl.pause();
      _hideTimer?.cancel();
    } else {
      ctrl.play();
      _resetHideTimer();
    }
    setState(() {});
  }

  void _seekRelative(int seconds) {
    final ctrl = _controller;
    if (ctrl == null || !ctrl.value.isInitialized) return;
    final dur = ctrl.value.duration;
    final target = ctrl.value.position + Duration(seconds: seconds);
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > dur ? dur : target);
    ctrl.seekTo(clamped);
    _doubleTapTimer?.cancel();
    setState(() {
      _doubleTapDelta = seconds;
      _showDoubleTapHud = true;
    });
    _doubleTapTimer = Timer(const Duration(milliseconds: 700), () {
      if (mounted) setState(() => _showDoubleTapHud = false);
    });
    _resetHideTimer();
  }

  void _onVerticalDragStart(DragStartDetails details, double width) {
    if (_isLocked) return;
    final x = details.localPosition.dx;
    if (x < width * 0.42) {
      _verticalDraggingLeft = true;
      _verticalDraggingRight = false;
    } else if (x > width * 0.58) {
      _verticalDraggingRight = true;
      _verticalDraggingLeft = false;
    }
  }

  void _onVerticalDragUpdate(DragUpdateDetails details, double height) {
    if (_isLocked) return;
    final delta = -details.delta.dy / (height * 0.65);
    if (_verticalDraggingLeft) {
      _brightness = (_brightness + delta).clamp(0.01, 1.0);
      DeviceControlService.setBrightness(_brightness);
      _hudTimer?.cancel();
      setState(() {
        _showBrightnessHud = true;
        _showVolumeHud = false;
      });
    } else if (_verticalDraggingRight) {
      _volume = (_volume + delta).clamp(0.0, 1.0);
      DeviceControlService.setVolume(_volume);
      _hudTimer?.cancel();
      setState(() {
        _showVolumeHud = true;
        _showBrightnessHud = false;
      });
    }
  }

  void _onVerticalDragEnd(DragEndDetails details) {
    _verticalDraggingLeft = false;
    _verticalDraggingRight = false;
    _hudTimer?.cancel();
    _hudTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) {
        setState(() {
          _showBrightnessHud = false;
          _showVolumeHud = false;
        });
      }
    });
  }

  void _onHorizontalDragStart(DragStartDetails details) {
    if (_isLocked || _controller == null || !_controller!.value.isInitialized) return;
    setState(() {
      _horizontalDragging = true;
      _seekPreviewPos = _controller!.value.position;
      _seekDeltaSeconds = 0;
    });
  }

  void _onHorizontalDragUpdate(DragUpdateDetails details, double width) {
    if (!_horizontalDragging || _controller == null || !_controller!.value.isInitialized) return;
    final dur = _controller!.value.duration;
    const secPerScreen = 120.0;
    final step = details.delta.dx / width * secPerScreen;
    final nextSec = (_seekPreviewPos.inMilliseconds / 1000.0 + step)
        .clamp(0.0, dur.inSeconds.toDouble());
    final nextPos = Duration(milliseconds: (nextSec * 1000).round());
    setState(() {
      _seekPreviewPos = nextPos;
      _seekDeltaSeconds = (nextPos - _controller!.value.position).inSeconds;
    });
  }

  void _onHorizontalDragEnd(DragEndDetails details) {
    if (!_horizontalDragging || _controller == null) return;
    _controller!.seekTo(_seekPreviewPos);
    setState(() {
      _horizontalDragging = false;
    });
    _resetHideTimer();
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  bool get _shouldShowSkipIntro {
    if (_introDismissed || _introWindow == null || _controller == null || !_controller!.value.isInitialized) {
      return false;
    }
    final sec = _controller!.value.position.inSeconds;
    return sec >= _introWindow!.startSec && sec < _introWindow!.endSec;
  }

  bool get _hasNextEpisode =>
      widget.item.isSeries && _episodes.any((e) => e.episodeNumber == _episode + 1);

  void _switchToEpisode(int epNumber) {
    setState(() {
      _episode = epNumber;
      _autoSubOffsetSec = 0.0;
      _streamBaseOffsetSec = 0.0;
      _userPickedSubtitle = false;
      _parsedSubCache.clear();
      _subPrefs = _subPrefs.copyWith(offsetSec: 0.0);
    });
    _hasSeekedInitial = true;
    _loadAndPlay();
  }

  Future<List<_SubtitleCue>> _fetchCuesCached(String url) async {
    final cached = _parsedSubCache[url];
    if (cached != null) return cached;
    final txt = await ApiService.fetchVttText(url);
    final parsed = txt != null && txt.isNotEmpty ? _parseSubtitleCues(txt) : <_SubtitleCue>[];
    _parsedSubCache[url] = parsed;
    return parsed;
  }

  Future<void> _autoVerifyAndAlignSubtitles(int durationSec) async {
    if (_userPickedSubtitle || _subtitles.isEmpty || _activeSubtitleIndex < 0) return;
    final indoIndices = <int>[];
    final engUrls = <String>[];
    int? translateIdx;
    for (int i = 0; i < _subtitles.length; i++) {
      final s = _subtitles[i];
      if (s.url.startsWith('translate://')) {
        translateIdx ??= i;
      } else if ((s.lang == 'id' || s.label.toLowerCase().contains('indo')) &&
          indoIndices.length < 6) {
        indoIndices.add(i);
      } else if (s.lang == 'en' && engUrls.length < 3) {
        engUrls.add(s.url);
      }
    }
    if (indoIndices.isEmpty && engUrls.isEmpty) return;

    try {
      final indoFutures = indoIndices.map((idx) => _fetchCuesCached(_subtitles[idx].url));
      final engFutures = engUrls.map((u) => _fetchCuesCached(u));
      final results = await Future.wait([Future.wait(indoFutures), Future.wait(engFutures)]);
      if (!mounted || _userPickedSubtitle) return;

      final indoCueLists = results[0];
      final engCueLists = results[1];

      // Check raw English reference duration first to detect wrong-season/wrong-episode streams (e.g. vidrock serving S1 instead of S2)
      double rawEnRefLastSec = 0.0;
      for (final rawEn in engCueLists) {
        if (rawEn.length >= 50) {
          rawEnRefLastSec = rawEn.last.endMs / 1000.0;
          break;
        }
      }
      if (durationSec >= 900 &&
          rawEnRefLastSec >= 600 &&
          (durationSec - rawEnRefLastSec).abs() > 40.0 &&
          _sources.length > 1) {
        _triedSyncSourceIndices.add(_activeSourceIndex);
        int altIdx = _sources.indexWhere(
          (s) => s.provider == 'indomax' && !_triedSyncSourceIndices.contains(_sources.indexOf(s)),
        );
        if (altIdx < 0) {
          for (int i = 0; i < _sources.length; i++) {
            if (!_triedSyncSourceIndices.contains(i)) {
              altIdx = i;
              break;
            }
          }
        }
        if (altIdx >= 0 && altIdx != _activeSourceIndex) {
          _triedSyncSourceIndices.add(altIdx);
          unawaited(_initControllerAt(altIdx));
          return;
        }
      }

      if (indoIndices.isEmpty) return;

      // Pick the cleanest English reference whose duration matches the actual video
      List<_SubtitleCue> enCues = const [];
      for (final rawEn in engCueLists) {
        final enLastSec = rawEn.isNotEmpty ? rawEn.last.endMs / 1000.0 : 0.0;
        final enValid = rawEn.length >= 50 &&
            (durationSec < 900 || (enLastSec >= durationSec * 0.58 && enLastSec <= durationSec + 35));
        if (enValid) {
          enCues = rawEn;
          break;
        }
      }

      int bestIdx = indoIndices.first;
      double bestScore = -9999.0;
      double bestAutoShift = 0.0;
      double bestAlignIoU = 0.0;
      double bestDriftSec = 0.0;
      double bestTrackLastSec = 0.0;

      for (int k = 0; k < indoIndices.length; k++) {
        final trackIdx = indoIndices[k];
        final cues = indoCueLists[k];
        if (cues.isEmpty) continue;
        final lastEndSec = cues.last.endMs / 1000.0;
        double score = -k * 0.02;
        double shift = 0.0;
        double trackIoU = 0.0;
        double trackDrift = 0.0;

        if (durationSec >= 900) {
          if (cues.length < 45 || lastEndSec < durationSec * 0.58) {
            score -= 500.0;
          } else if (lastEndSec > durationSec + 35) {
            score -= 300.0;
          } else {
            final cov = (lastEndSec / (durationSec * 0.94)).clamp(0.0, 1.0);
            score += cov * 0.35;
          }
        } else if (cues.length < 35) {
          score -= 400.0;
        }

        if (enCues.length >= 50 && cues.length >= 45) {
          final align = _computeSpeechAlignment(cues, enCues);
          trackIoU = align.bestIoU;
          trackDrift = align.driftSec;
          score += align.bestIoU * 2.0 - align.bestShiftSec.abs() * 0.002;
          if (align.driftSec >= 4.0) {
            score -= 1.5;
          }
          if (align.bestShiftSec.abs() >= 0.4 &&
              align.bestIoU >= 0.62 &&
              (align.bestIoU - align.zeroIoU) >= 0.04) {
            shift = align.bestShiftSec;
          }
        }

        if (score > bestScore) {
          bestScore = score;
          bestIdx = trackIdx;
          bestAutoShift = shift;
          bestAlignIoU = trackIoU;
          bestDriftSec = trackDrift;
          bestTrackLastSec = lastEndSec;
        }
      }

      if (!mounted || _userPickedSubtitle) return;

      // Detect vixsrc Asian-series intro bumper (~7.5s delay + ~16s silent outro => 18-40s longer than NF/EN sub)
      double detectedStreamOffset = 0.0;
      final activeSrc = (_activeSourceIndex >= 0 && _activeSourceIndex < _sources.length)
          ? _sources[_activeSourceIndex]
          : null;
      final refLastSec = enCues.isNotEmpty ? enCues.last.endMs / 1000.0 : bestTrackLastSec;
      if (activeSrc != null &&
          activeSrc.provider == 'vixsrc' &&
          durationSec >= 900 &&
          refLastSec >= durationSec * 0.58 &&
          (durationSec - refLastSec) >= 18.0 &&
          (durationSec - refLastSec) <= 40.0) {
        detectedStreamOffset = 7.5;
      }
      _streamBaseOffsetSec = detectedStreamOffset;

      // If ALL existing Indonesian tracks are out-of-sync (IoU < 0.65 or progressive drift >= 4s)
      // or invalid length, automatically synthesize & switch to synced Auto-Terjemah!
      if ((bestScore <= -200.0 ||
              (enCues.length >= 50 && (bestAlignIoU < 0.65 || bestDriftSec >= 4.0))) &&
          translateIdx != null) {
        final transCues = await _fetchCuesCached(_subtitles[translateIdx].url);
        if (!mounted || _userPickedSubtitle) return;
        if (transCues.length >= 45) {
          setState(() {
            _activeSubtitleIndex = translateIdx!;
            _autoSubOffsetSec = 0.0;
            _cues = transCues;
          });
          _activeCueNotifier.value = _lookupCueText(_controller?.value.position ?? Duration.zero);
          return;
        }
      }

      if (bestScore <= -200.0) return;
      final selectedCues = _parsedSubCache[_subtitles[bestIdx].url] ?? _cues;
      setState(() {
        _activeSubtitleIndex = bestIdx;
        _autoSubOffsetSec = (bestAutoShift * 10).roundToDouble() / 10.0;
        if (selectedCues.isNotEmpty) {
          _cues = selectedCues;
        }
      });
      _activeCueNotifier.value = _lookupCueText(_controller?.value.position ?? Duration.zero);
    } catch (_) {
      // Ignore background alignment failure
    }
  }

  Future<void> _applySubtitleToController(VideoPlayerController? ctrl, int subIdx) async {
    if (ctrl != null) {
      await ctrl.setClosedCaptionFile(null);
    }
    if (subIdx < 0 || subIdx >= _subtitles.length) {
      if (mounted) {
        setState(() {
          _cues = [];
        });
        _activeCueNotifier.value = '';
      }
      return;
    }
    var chosenIdx = subIdx;
    var sub = _subtitles[chosenIdx];
    var parsed = await _fetchCuesCached(sub.url);
    if (parsed.isEmpty && sub.lang == 'id') {
      for (int i = 0; i < _subtitles.length; i++) {
        if (i == chosenIdx || _subtitles[i].lang != 'id') continue;
        final fallbackParsed = await _fetchCuesCached(_subtitles[i].url);
        if (fallbackParsed.isNotEmpty) {
          chosenIdx = i;
          sub = _subtitles[i];
          parsed = fallbackParsed;
          break;
        }
      }
    }
    if (!mounted || subIdx != _activeSubtitleIndex) return;
    setState(() {
      _activeSubtitleIndex = chosenIdx;
      _autoSubOffsetSec = sub.autoOffsetSec;
      _cues = parsed;
    });
    _activeCueNotifier.value = _lookupCueText(ctrl?.value.position ?? Duration.zero);
  }

  void _showSubtitlesSheet() {
    const colorOptions = [0xFFFFFFFF, 0xFFFACC15, 0xFF4ADE80, 0xFF38BDF8];
    const fontOptions = [
      ('poppins', 'Poppins'),
      ('sans', 'Klasik'),
      ('serif', 'Serif'),
      ('mono', 'Mono'),
    ];
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void applyPrefs(SubtitlePrefs next) {
            _updateSubPrefs(next);
            setSheetState(() {});
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.85,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Subtitle & Tampilan',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    // Live Preview
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF07080C),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppTheme.borderHairline),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: _subPrefs.hasBackground
                              ? Colors.black.withValues(alpha: 0.72)
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: _buildStyledSubtitleText('Contoh tampilan subtitle.'),
                      ),
                    ),
                    const SizedBox(height: 12),
                    // Language tracks
                    ListTile(
                      dense: true,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: _activeSubtitleIndex == -1
                              ? Colors.white
                              : AppTheme.borderHairline,
                        ),
                      ),
                      tileColor: _activeSubtitleIndex == -1
                          ? Colors.white.withValues(alpha: 0.1)
                          : AppTheme.bgObsidian,
                      leading: Icon(
                        _activeSubtitleIndex == -1
                            ? Icons.check_circle_rounded
                            : Icons.subtitles_off_rounded,
                        color: _activeSubtitleIndex == -1
                            ? AppTheme.accentEmerald
                            : Colors.white70,
                      ),
                      title: const Text(
                        'Matikan Subtitle',
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                      onTap: () {
                        setState(() {
                          _userPickedSubtitle = true;
                          _autoSubOffsetSec = 0.0;
                          _activeSubtitleIndex = -1;
                        });
                        setSheetState(() {});
                        _applySubtitleToController(_controller, -1);
                      },
                    ),
                    if (_subtitles.isEmpty) ...[
                      const SizedBox(height: 8),
                      ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: const BorderSide(color: AppTheme.borderHairline),
                        ),
                        tileColor: AppTheme.bgObsidian,
                        leading: const Icon(Icons.refresh_rounded, color: AppTheme.accentEmerald),
                        title: const Text(
                          'Cari / Muat Ulang Subtitle Indonesia',
                          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text(
                          'Ketuk untuk mengambil subtitle dari server global',
                          style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                        ),
                        onTap: () async {
                          final fetched = await ApiService.fetchFallbackSubtitles(
                            widget.item.tmdbId ?? widget.item.id,
                            isSeries: widget.item.isSeries,
                            season: _season,
                            episode: _episode,
                          );
                          if (!mounted) return;
                          if (fetched.isNotEmpty) {
                            final idIdx = fetched.indexWhere((s) => s.lang == 'id');
                            final pick = idIdx >= 0 ? idIdx : 0;
                            setState(() {
                              _subtitles = fetched;
                              _activeSubtitleIndex = pick;
                              _userPickedSubtitle = false;
                            });
                            setSheetState(() {});
                            await _applySubtitleToController(_controller, pick);
                          }
                        },
                      ),
                    ],
                    if (_subtitles.isNotEmpty) const SizedBox(height: 8),
                    for (int idx = 0; idx < _subtitles.length; idx++) ...[
                      Builder(
                        builder: (_) {
                          final sub = _subtitles[idx];
                          final active = idx == _activeSubtitleIndex;
                          return ListTile(
                            dense: true,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                color: active ? Colors.white : AppTheme.borderHairline,
                              ),
                            ),
                            tileColor: active
                                ? Colors.white.withValues(alpha: 0.1)
                                : AppTheme.bgObsidian,
                            leading: Icon(
                              active
                                  ? Icons.check_circle_rounded
                                  : Icons.closed_caption_rounded,
                              color: active ? AppTheme.accentEmerald : Colors.white70,
                            ),
                            title: Text(
                              sub.label,
                              style: const TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            onTap: () {
                              setState(() {
                                _userPickedSubtitle = true;
                                _autoSubOffsetSec = 0.0;
                                _subPrefs = _subPrefs.copyWith(offsetSec: 0.0);
                                _activeSubtitleIndex = idx;
                              });
                              setSheetState(() {});
                              _applySubtitleToController(_controller, idx);
                            },
                          );
                        },
                      ),
                      const SizedBox(height: 6),
                    ],
                    const SizedBox(height: 10),
                    // Font Family Picker
                    const Text(
                      'Jenis Font',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: fontOptions.map((opt) {
                        final selected = _subPrefs.fontId == opt.$1;
                        return Expanded(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 3),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(10),
                              onTap: () => applyPrefs(_subPrefs.copyWith(fontId: opt.$1)),
                              child: Container(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                decoration: BoxDecoration(
                                  color: selected ? Colors.white : AppTheme.bgObsidian,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(
                                    color: selected
                                        ? Colors.white
                                        : AppTheme.borderHairline,
                                  ),
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  opt.$2,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: selected ? Colors.black : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 12),
                    // Font Size, Colors & Background Toggle
                    Row(
                      children: [
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => applyPrefs(
                            _subPrefs.copyWith(
                              fontSize: (_subPrefs.fontSize - 1.5).clamp(11.0, 26.0),
                            ),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppTheme.bgObsidian,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.borderHairline),
                            ),
                            child: const Text('A-', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            '${_subPrefs.fontSize.round()}pt',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => applyPrefs(
                            _subPrefs.copyWith(
                              fontSize: (_subPrefs.fontSize + 1.5).clamp(11.0, 26.0),
                            ),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: AppTheme.bgObsidian,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.borderHairline),
                            ),
                            child: const Text('A+', style: TextStyle(fontWeight: FontWeight.w700)),
                          ),
                        ),
                        const Spacer(),
                        for (final col in colorOptions)
                          GestureDetector(
                            onTap: () => applyPrefs(_subPrefs.copyWith(colorValue: col)),
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 4),
                              width: 22,
                              height: 22,
                              decoration: BoxDecoration(
                                color: Color(col),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: _subPrefs.colorValue == col
                                      ? Colors.white
                                      : Colors.white24,
                                  width: _subPrefs.colorValue == col ? 2.5 : 1,
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => applyPrefs(
                            _subPrefs.copyWith(hasBackground: !_subPrefs.hasBackground),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _subPrefs.hasBackground ? Colors.white : AppTheme.bgObsidian,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.borderHairline),
                            ),
                            child: Text(
                              'Latar',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _subPrefs.hasBackground ? Colors.black : Colors.white,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => applyPrefs(
                            _subPrefs.copyWith(hasStroke: !_subPrefs.hasStroke),
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                            decoration: BoxDecoration(
                              color: _subPrefs.hasStroke ? Colors.white : AppTheme.bgObsidian,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: AppTheme.borderHairline),
                            ),
                            child: Text(
                              'Stroke',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: _subPrefs.hasStroke ? Colors.black : Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Timing Sync ("Pas-kan ke Adegan")
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          _autoSubOffsetSec != 0.0
                              ? 'Sinkronisasi Waktu (Auto)'
                              : 'Sinkronisasi Waktu',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        Text(
                          _effectiveOffsetSec > 0
                              ? '+${_effectiveOffsetSec.toStringAsFixed(1)}s'
                              : '${_effectiveOffsetSec.toStringAsFixed(1)}s',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final item in [
                          ('-2s', -2.0, false),
                          ('-0.5s', -0.5, false),
                          ('Reset', 0.0, true),
                          ('+0.5s', 0.5, false),
                          ('+2s', 2.0, false),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2.5),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () {
                                  if (item.$3) {
                                    _autoSubOffsetSec = 0.0;
                                    applyPrefs(_subPrefs.copyWith(offsetSec: 0.0));
                                  } else {
                                    final rawNext = _subPrefs.offsetSec + item.$2;
                                    final clamped =
                                        ((rawNext.clamp(-60.0, 60.0)) * 10).roundToDouble() / 10.0;
                                    applyPrefs(_subPrefs.copyWith(offsetSec: clamped));
                                  }
                                },
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.bgObsidian,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppTheme.borderHairline),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    item.$1,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    // Position Presets + Direct Drag hint
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Posisi Subtitle',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                        const Text(
                          'Atau seret teks langsung di layar',
                          style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final pos in [
                          ('Atas', 0.5, 0.16),
                          ('Tengah', 0.5, 0.50),
                          ('Bawah', 0.5, 0.84),
                          ('Reset', 0.5, 0.84),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2.5),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(8),
                                onTap: () => applyPrefs(
                                  _subPrefs.copyWith(posX: pos.$2, posY: pos.$3),
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.bgObsidian,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(color: AppTheme.borderHairline),
                                  ),
                                  alignment: Alignment.center,
                                  child: Text(
                                    pos.$1,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _showServerSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pilih Server Streaming',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _sources.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final s = _sources[idx];
                    final active = idx == _activeSourceIndex;
                    final qLabel = (s.quality ?? '').trim();
                    final isLowRes = qLabel.contains('360') || qLabel.contains('480');
                    return ListTile(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: active ? AppTheme.accentNetflix : AppTheme.borderHairline,
                        ),
                      ),
                      tileColor: active
                          ? AppTheme.accentNetflix.withValues(alpha: 0.14)
                          : AppTheme.bgObsidian,
                      leading: Icon(
                        active ? Icons.check_circle_rounded : Icons.play_circle_outline_rounded,
                        color: active ? AppTheme.accentNetflixBright : Colors.white70,
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                            ),
                          ),
                          if (qLabel.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                              decoration: BoxDecoration(
                                color: active
                                    ? AppTheme.accentNetflix
                                    : (isLowRes
                                        ? Colors.white.withValues(alpha: 0.08)
                                        : Colors.white.withValues(alpha: 0.14)),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Text(
                                qLabel.toUpperCase(),
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w800,
                                  color: active
                                      ? Colors.white
                                      : (isLowRes ? Colors.white60 : Colors.white),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      subtitle: Text(
                        '${s.type.toUpperCase()}${s.provider.isNotEmpty ? ' • ${s.provider.toUpperCase()}' : ''}',
                        style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                      ),
                      onTap: () {
                        Navigator.pop(context);
                        _initControllerAt(idx);
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _switchQuality(int qIdx) async {
    if (_switchingQuality || _activeSourceIndex >= _sources.length) return;
    final source = _sources[_activeSourceIndex];
    final selectedVariant = (qIdx >= 0 && qIdx < _qualityVariants.length)
        ? _qualityVariants[qIdx]
        : null;
    final useMasterFilter = selectedVariant?.useMasterFilter == true;
    final targetUrl = (selectedVariant != null && !useMasterFilter)
        ? selectedVariant.url
        : source.url;
    final currentPos = _controller?.value.position ?? Duration.zero;

    setState(() {
      _switchingQuality = true;
      _activeQualityIndex = qIdx;
    });

    await _disposeController();
    try {
      final prefAudio = widget.item.originalLanguage.isNotEmpty
          ? widget.item.originalLanguage
          : (widget.item.badge.toLowerCase().contains('drakor') ||
                  widget.item.badge.toLowerCase().contains('k-drama')
              ? 'ko'
              : '');
      final useProxy =
          useMasterFilter || LocalHlsProxy.needsLocalProxy(targetUrl, source.type);
      final playUrl = useProxy
          ? await LocalHlsProxy.instance.buildProxyUrl(
              targetUrl,
              headers: source.headers ?? AppConstants.apiHeaders,
              preferredAudioLang: prefAudio,
              lockedHeight: useMasterFilter ? selectedVariant?.height : null,
              minAutoHeight: qIdx == -1 ? 720 : 0,
            )
          : targetUrl;
      final ctrl = VideoPlayerController.networkUrl(
        Uri.parse(playUrl),
        formatHint: source.type == 'hls' ? VideoFormat.hls : VideoFormat.other,
        httpHeaders: useProxy ? const {} : (source.headers ?? AppConstants.apiHeaders),
      );
      _controller = ctrl;
      await ctrl.initialize().timeout(const Duration(seconds: 18));
      if (!mounted) {
        await ctrl.dispose();
        return;
      }
      if (currentPos.inSeconds > 1 &&
          ctrl.value.duration > currentPos + const Duration(seconds: 2)) {
        await ctrl.seekTo(currentPos);
      }
      await ctrl.setPlaybackSpeed(_playbackSpeed);
      await ctrl.play();
      ctrl.addListener(_onPlayerTick);
      _resetHideTimer();
      setState(() {
        _playerReady = true;
        _switchingQuality = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() => _switchingQuality = false);
        await _initControllerAt(_activeSourceIndex);
      }
    }
  }

  String get _activeResolutionLabel {
    if (_activeQualityIndex >= 0 && _activeQualityIndex < _qualityVariants.length) {
      return _qualityVariants[_activeQualityIndex].label;
    }
    final w = _controller?.value.size.width.round() ?? 0;
    final h = _controller?.value.size.height.round() ?? 0;
    if (w >= 3400 || h >= 2000) return '4K';
    if (w >= 1800 || h >= 1000) return '1080p';
    if (w >= 1200 || h >= 700) return '720p';
    if (w >= 800 || h >= 460) return '480p';
    if (w >= 500 || h >= 340) return '360p';
    if (_activeSourceIndex < _sources.length) {
      final q = (_sources[_activeSourceIndex].quality ?? '').trim();
      if (q.isNotEmpty && q.toLowerCase() != 'auto') return q;
    }
    return 'Kualitas';
  }

  String _formatSourceQualityTitle(StreamSource s) {
    final q = (s.quality ?? '').toLowerCase();
    if (q.contains('4k') || q.contains('2160')) return '4K Ultra HD';
    if (q.contains('1080')) return '1080p Full HD';
    if (q.contains('720')) return '720p HD';
    if (q.contains('480')) return '480p SD';
    if (q.contains('360')) return '360p';
    return 'HD (Adaptif / 1080p)';
  }

  void _showQualitySheet() {
    final liveRes = _activeResolutionLabel;
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.72,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Kualitas & Resolusi${liveRes != 'Kualitas' ? ' ($liveRes)' : ''}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 12),
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: _activeQualityIndex == -1
                          ? Colors.white
                          : AppTheme.borderHairline,
                    ),
                  ),
                  tileColor: _activeQualityIndex == -1
                      ? Colors.white.withValues(alpha: 0.1)
                      : AppTheme.bgObsidian,
                  leading: Icon(
                    _activeQualityIndex == -1
                        ? Icons.check_circle_rounded
                        : Icons.auto_awesome_rounded,
                    color: _activeQualityIndex == -1
                        ? AppTheme.accentEmerald
                        : Colors.white70,
                  ),
                  title: Text(
                    'Auto (Terbaik${liveRes != 'Kualitas' ? ' • $liveRes' : ''})',
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    _qualityVariants.isEmpty
                        ? 'Resolusi aktif saat ini: $liveRes'
                        : 'Menyesuaikan kecepatan internet otomatis',
                    style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                  ),
                  onTap: () {
                    Navigator.pop(sheetCtx);
                    if (_activeQualityIndex != -1) {
                      _switchQuality(-1);
                    }
                  },
                ),
                for (int idx = 0; idx < _qualityVariants.length; idx++) ...[
                  const SizedBox(height: 8),
                  Builder(
                    builder: (_) {
                      final q = _qualityVariants[idx];
                      final active = idx == _activeQualityIndex;
                      return ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(
                            color: active ? Colors.white : AppTheme.borderHairline,
                          ),
                        ),
                        tileColor: active
                            ? Colors.white.withValues(alpha: 0.1)
                            : AppTheme.bgObsidian,
                        leading: Icon(
                          active
                              ? Icons.check_circle_rounded
                              : Icons.high_quality_rounded,
                          color: active ? AppTheme.accentEmerald : Colors.white70,
                        ),
                        title: Text(
                          q.label,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: q.bandwidth > 0
                            ? Text(
                                '${(q.bandwidth / 1000).round()} kbps',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: AppTheme.textSecondary,
                                ),
                              )
                            : null,
                        onTap: () {
                          Navigator.pop(sheetCtx);
                          if (_activeQualityIndex != idx) {
                            _switchQuality(idx);
                          }
                        },
                      );
                    },
                  ),
                ],
                if (_qualityVariants.isEmpty && _sources.length > 1) ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Pilihan Resolusi Server Lainnya',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (int sIdx = 0; sIdx < _sources.length; sIdx++) ...[
                    Builder(
                      builder: (_) {
                        final src = _sources[sIdx];
                        final active = sIdx == _activeSourceIndex;
                        return ListTile(
                          dense: true,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                            side: BorderSide(
                              color: active ? Colors.white : AppTheme.borderHairline,
                            ),
                          ),
                          tileColor: active
                              ? Colors.white.withValues(alpha: 0.1)
                              : AppTheme.bgObsidian,
                          leading: Icon(
                            active
                                ? Icons.check_circle_rounded
                                : Icons.high_quality_rounded,
                            color: active ? AppTheme.accentEmerald : Colors.white70,
                          ),
                          title: Text(
                            _formatSourceQualityTitle(src),
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          subtitle: Text(
                            src.label,
                            style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            if (sIdx != _activeSourceIndex) {
                              _initControllerAt(sIdx);
                            }
                          },
                        );
                      },
                    ),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showSpeedSheet() {
    const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 2.0];
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceCard,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            children: speeds.map((sp) {
              final active = (_playbackSpeed - sp).abs() < 0.01;
              return ChoiceChip(
                label: Text('${sp}x'),
                selected: active,
                selectedColor: Colors.white,
                labelStyle: TextStyle(
                  color: active ? Colors.black : Colors.white,
                  fontWeight: FontWeight.w700,
                ),
                onSelected: (_) {
                  setState(() => _playbackSpeed = sp);
                  _controller?.setPlaybackSpeed(sp);
                  Navigator.pop(context);
                },
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  void _showEpisodesSheet() {
    int sheetSeason = _season;
    List<EpisodeItem> sheetEpisodes = List<EpisodeItem>.from(_episodes);
    bool sheetLoading = _loadingSeasonEps;

    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.surfaceCard,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          Future<void> changeSeason(int newSeason) async {
            if (widget.item.tmdbId == null) return;
            setSheetState(() {
              sheetSeason = newSeason;
              sheetLoading = true;
            });
            final eps = await ApiService.getSeasonEpisodes(widget.item.tmdbId!, newSeason);
            if (mounted) {
              setState(() {
                _season = newSeason;
                _episodes = eps;
              });
            }
            if (ctx.mounted) {
              setSheetState(() {
                sheetEpisodes = eps;
                sheetLoading = false;
              });
            }
          }

          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.78,
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          widget.item.isDubIndo
                              ? 'Daftar Episode'
                              : 'Daftar Episode (Season $sheetSeason)',
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                        ),
                        if (_numberOfSeasons > 1 && !widget.item.isDubIndo)
                          DropdownButton<int>(
                            value: sheetSeason,
                            dropdownColor: AppTheme.surfaceElevated,
                            underline: const SizedBox.shrink(),
                            items: List.generate(_numberOfSeasons, (i) => i + 1)
                                .map((s) => DropdownMenuItem(
                                      value: s,
                                      child: Text('Season $s', style: const TextStyle(fontSize: 13)),
                                    ))
                                .toList(),
                            onChanged: (val) {
                              if (val != null && val != sheetSeason) {
                                changeSeason(val);
                              }
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (sheetLoading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 28),
                        child: Center(child: CircularProgressIndicator(color: Colors.white)),
                      )
                    else if (sheetEpisodes.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: Center(
                          child: Text(
                            'Daftar episode belum tersedia.',
                            style: TextStyle(fontSize: 13, color: AppTheme.textSecondary),
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: sheetEpisodes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (_, idx) {
                            final ep = sheetEpisodes[idx];
                            final active =
                                sheetSeason == _season && ep.episodeNumber == _episode;
                            return ListTile(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                                side: BorderSide(
                                  color: active ? Colors.white : AppTheme.borderHairline,
                                ),
                              ),
                              tileColor: active
                                  ? Colors.white.withValues(alpha: 0.1)
                                  : AppTheme.bgObsidian,
                              title: Text(
                                'Episode ${ep.episodeNumber} - ${ep.name}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                              ),
                              trailing: active
                                  ? const Icon(Icons.equalizer_rounded, color: AppTheme.accentEmerald)
                                  : const Icon(Icons.play_arrow_rounded, color: Colors.white70),
                              onTap: () {
                                Navigator.pop(sheetCtx);
                                if (!active) {
                                  setState(() {
                                    _season = sheetSeason;
                                    _episodes = sheetEpisodes;
                                  });
                                  _switchToEpisode(ep.episodeNumber);
                                }
                              },
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final ctrl = _controller;
    final pos = _horizontalDragging
        ? _seekPreviewPos
        : (ctrl?.value.position ?? Duration.zero);
    final dur = ctrl?.value.duration ?? Duration.zero;
    final activeSource = _sources.isNotEmpty && _activeSourceIndex < _sources.length
        ? _sources[_activeSourceIndex]
        : null;
    final showCenterAndSeek = _playerReady && !_playerError;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // 1. Native Video Surface (0 WebViews)
          if (_playerReady && ctrl != null && ctrl.value.isInitialized)
            Center(
              child: SizedBox.expand(
                child: FittedBox(
                  fit: _fitMode.boxFit,
                  child: SizedBox(
                    width: ctrl.value.size.width > 0 ? ctrl.value.size.width : 1280,
                    height: ctrl.value.size.height > 0 ? ctrl.value.size.height : 720,
                    child: VideoPlayer(ctrl),
                  ),
                ),
              ),
            ),

          // 2. Full-screen Mobile Gesture Layer (Tap empty area, Double-tap, Brightness Left, Volume Right, Horizontal Seek)
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleControls,
              onDoubleTapDown: (details) {
                if (_isLocked || !showCenterAndSeek) return;
                if (details.localPosition.dx < size.width * 0.45) {
                  _seekRelative(-10);
                } else if (details.localPosition.dx > size.width * 0.55) {
                  _seekRelative(10);
                } else {
                  _togglePlayPause();
                }
              },
              onVerticalDragStart: (d) => _onVerticalDragStart(d, size.width),
              onVerticalDragUpdate: (d) => _onVerticalDragUpdate(d, size.height),
              onVerticalDragEnd: _onVerticalDragEnd,
              onHorizontalDragStart: _onHorizontalDragStart,
              onHorizontalDragUpdate: (d) => _onHorizontalDragUpdate(d, size.width),
              onHorizontalDragEnd: _onHorizontalDragEnd,
              child: const SizedBox.expand(),
            ),
          ),

          // 3. Brightness / Volume / Horizontal Seek / Double-Tap Floating HUD Pills
          if (_showBrightnessHud)
            IgnorePointer(
              child: Center(
                child: _GestureHudPill(
                  icon: Icons.brightness_6_rounded,
                  label: '${(_brightness * 100).round()}%',
                  progress: _brightness,
                ),
              ),
            ),

          if (_showVolumeHud)
            IgnorePointer(
              child: Center(
                child: _GestureHudPill(
                  icon: _volume <= 0.01 ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                  label: '${(_volume * 100).round()}%',
                  progress: _volume,
                ),
              ),
            ),

          if (_horizontalDragging)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.8),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${_seekDeltaSeconds >= 0 ? '+' : ''}$_seekDeltaSeconds dtk',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${_fmt(_seekPreviewPos)} / ${_fmt(dur)}',
                        style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (_showDoubleTapHud)
            IgnorePointer(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.78),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    '${_doubleTapDelta > 0 ? '+' : ''}$_doubleTapDelta detik',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),

          // 4. Custom Syncable, Draggable & Styled Subtitles (diisolasi dengan ValueListenableBuilder + RepaintBoundary agar tidak rebuild full tree tiap tick)
          if (_playerReady && ctrl != null && _activeSubtitleIndex >= 0)
            ValueListenableBuilder<String>(
              valueListenable: _activeCueNotifier,
              builder: (context, cueText, _) {
                if (cueText.isEmpty) return const SizedBox.shrink();
                final effectiveY = !_draggingSub && _showControls && _subPrefs.posY > 0.72
                    ? 0.72
                    : _subPrefs.posY;
                final cx = (_subPrefs.posX * size.width).clamp(64.0, size.width - 64.0);
                final cy = (effectiveY * size.height).clamp(32.0, size.height - 32.0);
                return Positioned(
                  left: cx,
                  top: cy,
                  child: RepaintBoundary(
                    child: FractionalTranslation(
                      translation: const Offset(-0.5, -0.5),
                      child: GestureDetector(
                        onPanStart: _isLocked
                            ? null
                            : (_) => setState(() => _draggingSub = true),
                        onPanUpdate: _isLocked
                            ? null
                            : (details) {
                                final nextX =
                                    (_subPrefs.posX + details.delta.dx / size.width).clamp(0.15, 0.85);
                                final nextY =
                                    (_subPrefs.posY + details.delta.dy / size.height).clamp(0.10, 0.90);
                                setState(() {
                                  _subPrefs = _subPrefs.copyWith(posX: nextX, posY: nextY);
                                });
                              },
                        onPanEnd: _isLocked
                            ? null
                            : (_) {
                                setState(() => _draggingSub = false);
                                StorageService.saveSubtitlePrefs(_subPrefs);
                              },
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: size.width * 0.84),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: _subPrefs.hasBackground
                                  ? Colors.black.withValues(alpha: 0.72)
                                  : Colors.transparent,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: _buildStyledSubtitleText(cueText),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),

          // 5. Lewati Intro Floating Pill
          if (_shouldShowSkipIntro && !_isLocked)
            Positioned(
              right: 22,
              bottom: _showControls ? 114 : 24,
              child: ElevatedButton.icon(
                onPressed: () {
                  if (_introWindow != null) {
                    _controller?.seekTo(Duration(seconds: _introWindow!.endSec));
                    setState(() => _introDismissed = true);
                  }
                },
                icon: const Icon(Icons.fast_forward_rounded, color: Colors.black, size: 18),
                label: const Text(
                  'Lewati Intro',
                  style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700, fontSize: 12.5),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                ),
              ),
            ),

          // 6. Gradient Scrim + Interactive Player Controls
          if (_showControls)
            IgnorePointer(
              child: Container(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Colors.black.withValues(alpha: 0.75),
                      Colors.transparent,
                      Colors.transparent,
                      Colors.black.withValues(alpha: 0.85),
                    ],
                    stops: const [0.0, 0.28, 0.7, 1.0],
                  ),
                ),
              ),
            ),

          if (_showControls)
            SafeArea(
              child: _isLocked
                  ? Align(
                      alignment: Alignment.centerLeft,
                      child: Padding(
                        padding: const EdgeInsets.only(left: 16),
                        child: IconButton(
                          onPressed: () => setState(() => _isLocked = false),
                          icon: const Icon(Icons.lock_rounded, color: Colors.white),
                          style: IconButton.styleFrom(
                            backgroundColor: Colors.black.withValues(alpha: 0.7),
                          ),
                        ),
                      ),
                    )
                  : Column(
                      children: [
                        // Clean Top Bar (Back + Title + Active Server only, zero crowding)
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                          child: Row(
                            children: [
                              IconButton(
                                onPressed: () => Navigator.pop(context),
                                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                              ),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    const Text(
                                      "YOU'RE WATCHING",
                                      style: TextStyle(
                                        fontSize: 9.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.5,
                                        color: AppTheme.accentEmerald,
                                      ),
                                    ),
                                    Text(
                                      widget.item.isSeries
                                          ? '${widget.item.title} • S$_season E$_episode'
                                          : widget.item.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (activeSource != null)
                                TextButton.icon(
                                  onPressed: _showServerSheet,
                                  icon: const Icon(Icons.dns_rounded, size: 15, color: Colors.white),
                                  label: Text(
                                    activeSource.provider.toUpperCase(),
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                  style: TextButton.styleFrom(
                                    backgroundColor: Colors.white.withValues(alpha: 0.12),
                                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  ),
                                ),
                            ],
                          ),
                        ),

                        const Spacer(),

                        // Center Transport Controls (Only when player is ready and no error/loading)
                        if (showCenterAndSeek)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                onPressed: () => _seekRelative(-10),
                                iconSize: 34,
                                icon: const Icon(Icons.replay_10_rounded, color: Colors.white),
                              ),
                              const SizedBox(width: 28),
                              GestureDetector(
                                onTap: _togglePlayPause,
                                child: Container(
                                  width: 58,
                                  height: 58,
                                  decoration: const BoxDecoration(
                                    color: Colors.white,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    ctrl?.value.isPlaying == true
                                        ? Icons.pause_rounded
                                        : Icons.play_arrow_rounded,
                                    color: Colors.black,
                                    size: 34,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 28),
                              IconButton(
                                onPressed: () => _seekRelative(10),
                                iconSize: 34,
                                icon: const Icon(Icons.forward_10_rounded, color: Colors.white),
                              ),
                            ],
                          ),

                        const Spacer(),

                        // Bottom Bar: Row 1 Seekbar + Row 2 Horizontally Scrollable Controls
                        if (showCenterAndSeek)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      _fmt(pos),
                                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                    ),
                                    Expanded(
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 3,
                                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 12),
                                        ),
                                        child: Slider(
                                          value: dur.inMilliseconds > 0
                                              ? pos.inMilliseconds.clamp(0, dur.inMilliseconds).toDouble()
                                              : 0,
                                          max: dur.inMilliseconds > 0 ? dur.inMilliseconds.toDouble() : 1,
                                          activeColor: Colors.white,
                                          inactiveColor: Colors.white.withValues(alpha: 0.25),
                                          onChanged: (v) {
                                            ctrl?.seekTo(Duration(milliseconds: v.round()));
                                            _resetHideTimer();
                                          },
                                        ),
                                      ),
                                    ),
                                    Text(
                                      _fmt(dur),
                                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  child: Row(
                                    children: [
                                      _PlayerActionPill(
                                        icon: Icons.lock_open_rounded,
                                        label: 'Kunci',
                                        onTap: () => setState(() => _isLocked = true),
                                      ),
                                      const SizedBox(width: 8),
                                      _PlayerActionPill(
                                        icon: Icons.speed_rounded,
                                        label: '${_playbackSpeed}x',
                                        onTap: _showSpeedSheet,
                                      ),
                                      const SizedBox(width: 8),
                                      _PlayerActionPill(
                                        icon: Icons.high_quality_rounded,
                                        label: _activeResolutionLabel,
                                        active: _activeQualityIndex >= 0 ||
                                            _activeResolutionLabel != 'Kualitas',
                                        onTap: _showQualitySheet,
                                      ),
                                      const SizedBox(width: 8),
                                      _PlayerActionPill(
                                        icon: Icons.aspect_ratio_rounded,
                                        label: _fitMode.label,
                                        onTap: () {
                                          final nextIdx = (_fitMode.index + 1) % VideoFitMode.values.length;
                                          setState(() => _fitMode = VideoFitMode.values[nextIdx]);
                                        },
                                      ),
                                      const SizedBox(width: 8),
                                      _PlayerActionPill(
                                        icon: Icons.closed_caption_rounded,
                                        label: 'Subtitle',
                                        active: _activeSubtitleIndex >= 0,
                                        onTap: _showSubtitlesSheet,
                                      ),
                                      if (widget.item.isSeries) ...[
                                        const SizedBox(width: 8),
                                        _PlayerActionPill(
                                          icon: Icons.video_library_rounded,
                                          label: 'Episode (S$_season E$_episode)',
                                          onTap: _showEpisodesSheet,
                                        ),
                                      ],
                                      if (_hasNextEpisode) ...[
                                        const SizedBox(width: 8),
                                        _PlayerActionPill(
                                          icon: Icons.skip_next_rounded,
                                          label: 'Berikutnya',
                                          highlighted: true,
                                          onTap: () => _switchToEpisode(_episode + 1),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),

          // 7. Loading & Error Cards ABOVE SafeArea Controls (never overlapped or blocked)
          if ((_loadingSources || !_playerReady) && !_playerError)
            Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.82),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.borderHairline),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    ),
                    SizedBox(width: 12),
                    Text(
                      'Memuat stream video...',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),

          if (_playerError)
            Center(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 32),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: AppTheme.surfaceCard,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.borderHairline),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.error_outline_rounded, color: AppTheme.accentRed, size: 36),
                    const SizedBox(height: 10),
                    Text(
                      _errorMessage,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 13.5, color: Colors.white),
                    ),
                    const SizedBox(height: 14),
                    Wrap(
                      alignment: WrapAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        ElevatedButton(
                          onPressed: _loadAndPlay,
                          style: ElevatedButton.styleFrom(backgroundColor: Colors.white),
                          child: const Text(
                            'Coba Lagi',
                            style: TextStyle(color: Colors.black, fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (_sources.length > 1)
                          OutlinedButton(
                            onPressed: _showServerSheet,
                            child: const Text('Ganti Server'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlayerActionPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final bool highlighted;

  const _PlayerActionPill({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.highlighted = false,
  });

  @override
  Widget build(BuildContext context) {
    final bg = highlighted
        ? Colors.white
        : (active ? AppTheme.accentEmerald.withValues(alpha: 0.2) : Colors.white.withValues(alpha: 0.12));
    final fg = highlighted ? Colors.black : (active ? AppTheme.accentEmerald : Colors.white);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: highlighted
                ? Colors.white
                : (active ? AppTheme.accentEmerald.withValues(alpha: 0.5) : Colors.white.withValues(alpha: 0.14)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 5),
            Text(
              label,
              style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: fg),
            ),
          ],
        ),
      ),
    );
  }
}

class _GestureHudPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final double progress;

  const _GestureHudPill({
    required this.icon,
    required this.label,
    required this.progress,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 156,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: Colors.white, size: 18),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: progress.clamp(0.0, 1.0),
              minHeight: 4,
              backgroundColor: Colors.white.withValues(alpha: 0.2),
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services/api_service.dart';
import '../core/services/storage_service.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import '../widgets/content_rail.dart';
import 'player_screen.dart';

class DetailScreen extends StatefulWidget {
  final MediaItem item;

  const DetailScreen({super.key, required this.item});

  @override
  State<DetailScreen> createState() => _DetailScreenState();
}

class _DetailScreenState extends State<DetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final ValueNotifier<double> _topBarOpacity = ValueNotifier<double>(0.0);

  late MediaItem _item;
  bool _isWatchlisted = false;
  bool _descExpanded = false;
  int _selectedSeason = 1;
  List<EpisodeItem> _episodes = [];
  List<MediaItem> _similar = [];
  bool _loadingEpisodes = false;

  @override
  void initState() {
    super.initState();
    _item = widget.item;
    _scrollController.addListener(_onScroll);
    _loadWatchlistState();
    _loadFullDetails();
  }

  void _onScroll() {
    final next = (_scrollController.offset / 260).clamp(0.0, 1.0);
    if ((next - _topBarOpacity.value).abs() > 0.02) {
      _topBarOpacity.value = next;
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _topBarOpacity.dispose();
    super.dispose();
  }

  Future<void> _loadWatchlistState() async {
    final saved = await StorageService.isWatchlisted(_item.id);
    if (mounted) setState(() => _isWatchlisted = saved);
  }

  Future<void> _loadFullDetails() async {
    if (_item.isDubIndo && _item.dubEpisodes.isNotEmpty) {
      setState(() => _episodes = _item.dubEpisodes);
      return;
    }
    if (_item.tmdbId != null && RegExp(r'^\d+$').hasMatch(_item.tmdbId!)) {
      final results = await Future.wait([
        ApiService.getDetails(_item.tmdbId!, _item.mediaType),
        ApiService.getSimilarMedia(_item.tmdbId!, _item.mediaType),
      ]);
      final detailed = results[0] as MediaItem?;
      final sim = results[1] as List<MediaItem>;
      if (mounted) {
        setState(() {
          if (detailed != null) {
            _item = MediaItem(
              id: _item.id,
              tmdbId: _item.tmdbId,
              title: detailed.title.isNotEmpty ? detailed.title : _item.title,
              originalTitle: detailed.originalTitle.isNotEmpty
                  ? detailed.originalTitle
                  : _item.originalTitle,
              originalLanguage: detailed.originalLanguage.isNotEmpty
                  ? detailed.originalLanguage
                  : _item.originalLanguage,
              mediaType: _item.mediaType,
              overview: detailed.overview.isNotEmpty ? detailed.overview : _item.overview,
              posterUrl: detailed.posterUrl.isNotEmpty ? detailed.posterUrl : _item.posterUrl,
              backdropUrl: detailed.backdropUrl.isNotEmpty ? detailed.backdropUrl : _item.backdropUrl,
              releaseDate: detailed.releaseDate.isNotEmpty ? detailed.releaseDate : _item.releaseDate,
              rating: detailed.rating > 0 ? detailed.rating : _item.rating,
              badge: _item.badge,
              provider: _item.provider,
              isDubIndo: _item.isDubIndo,
              streamUrl: _item.streamUrl,
              directWasabiUrl: _item.directWasabiUrl,
              streamBackupUrl: _item.streamBackupUrl,
              genres: detailed.genres,
              runtimeMinutes: detailed.runtimeMinutes,
              numberOfSeasons: detailed.numberOfSeasons,
            );
          }
          _similar = sim;
        });
      }
      if (_item.isSeries) {
        await _loadSeason(1);
      }
    }
  }

  Future<void> _loadSeason(int season) async {
    if (_item.tmdbId == null) return;
    setState(() {
      _selectedSeason = season;
      _loadingEpisodes = true;
    });
    final eps = await ApiService.getSeasonEpisodes(_item.tmdbId!, season);
    if (mounted) {
      setState(() {
        _episodes = eps;
        _loadingEpisodes = false;
      });
    }
  }

  void _openPlayer({int episode = 1}) {
    HapticFeedback.lightImpact();
    Navigator.push(
      context,
      buildSmoothRoute(
        PlayerScreen(
          item: _item,
          season: _selectedSeason,
          episode: episode,
          episodes: _episodes,
        ),
      ),
    );
  }

  Future<void> _toggleWatchlist() async {
    HapticFeedback.selectionClick();
    await StorageService.toggleWatchlist(_item);
    if (!mounted) return;
    setState(() => _isWatchlisted = !_isWatchlisted);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            _isWatchlisted ? 'Tersimpan di Daftar Saya' : 'Dihapus dari Daftar Saya',
          ),
          duration: const Duration(milliseconds: 1400),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final isWide = mq.size.width >= 680;
    final heroHeight = isWide
        ? (mq.size.height * 0.54).clamp(380.0, 460.0)
        : (mq.size.height * 0.58).clamp(420.0, 540.0);
    final heroImg = isWide
        ? _item.hdBackdropUrl
        : (_item.hdPosterUrl.isNotEmpty ? _item.hdPosterUrl : _item.hdBackdropUrl);
    final heroMemWidth = isWide
        ? 1280
        : (mq.size.width * mq.devicePixelRatio).round().clamp(720, 1080);
    final seasonsCount = _item.numberOfSeasons > 0 ? _item.numberOfSeasons : 1;

    final metaParts = <String>[
      _item.isDubIndo
          ? 'Dubbing Indo'
          : (_item.isSeries ? 'TV Series' : 'Film'),
      if (_item.year.isNotEmpty) _item.year,
      if (_item.runtimeMinutes > 0) '${_item.runtimeMinutes} mnt',
      if (_item.isSeries) '$seasonsCount Season',
    ];

    return Scaffold(
      backgroundColor: AppTheme.bgObsidian,
      body: Stack(
        children: [
          CustomScrollView(
            controller: _scrollController,
            physics: const ClampingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            cacheExtent: 600,
            slivers: [
              // Full-bleed Ultra-HD Hero seragam 1:1 dengan slider Home
              SliverToBoxAdapter(
                child: RepaintBoundary(
                  child: SizedBox(
                    height: heroHeight,
                    width: double.infinity,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (heroImg.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: heroImg,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                            memCacheWidth: heroMemWidth,
                            fadeInDuration: const Duration(milliseconds: 120),
                            fadeOutDuration: Duration.zero,
                            placeholder: (_, _) => const ColoredBox(color: AppTheme.surfaceCard),
                            errorWidget: (_, _, _) => const ColoredBox(color: AppTheme.surfaceCard),
                          )
                        else
                          const ColoredBox(color: AppTheme.surfaceCard),
                        if (isWide)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.centerLeft,
                                end: Alignment.centerRight,
                                colors: [
                                  AppTheme.bgObsidian.withValues(alpha: 0.94),
                                  AppTheme.bgObsidian.withValues(alpha: 0.62),
                                  Colors.transparent,
                                ],
                                stops: const [0.0, 0.46, 0.88],
                              ),
                            ),
                          ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              stops: const [0.0, 0.22, 0.56, 0.86, 1.0],
                              colors: [
                                Colors.black.withValues(alpha: isWide ? 0.24 : 0.65),
                                Colors.transparent,
                                AppTheme.bgObsidian.withValues(alpha: 0.42),
                                AppTheme.bgObsidian.withValues(alpha: 0.92),
                                AppTheme.bgObsidian,
                              ],
                            ),
                          ),
                        ),
                        // Judul, Badge, Metadata & Tombol Aksi menyatu di dalam Hero seperti Home
                        Positioned(
                          left: isWide ? 34 : 18,
                          right: isWide ? 34 : 18,
                          bottom: 18,
                          child: Align(
                            alignment: isWide ? Alignment.bottomLeft : Alignment.bottomCenter,
                            child: ConstrainedBox(
                              constraints: BoxConstraints(maxWidth: isWide ? 560 : double.infinity),
                              child: Column(
                                crossAxisAlignment:
                                    isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Wrap(
                                    alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 4,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _item.isDubIndo
                                              ? AppTheme.accentEmerald
                                              : AppTheme.accentNetflix.withValues(alpha: 0.94),
                                          borderRadius: BorderRadius.circular(99),
                                        ),
                                        child: Text(
                                          _item.isDubIndo
                                              ? 'DUBBING INDONESIA'
                                              : (_item.isSeries ? 'TV SERIES' : 'MOVIE'),
                                          style: TextStyle(
                                            fontSize: 9.5,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: 0.8,
                                            color: _item.isDubIndo ? Colors.black : Colors.white,
                                          ),
                                        ),
                                      ),
                                      if (_item.rating > 0)
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 3.5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0xB8181822),
                                            borderRadius: BorderRadius.circular(99),
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.16),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(
                                                Icons.star_rounded,
                                                size: 13,
                                                color: AppTheme.accentAmber,
                                              ),
                                              const SizedBox(width: 3),
                                              Text(
                                                _item.rating.toStringAsFixed(1),
                                                style: const TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w800,
                                                  color: AppTheme.accentAmber,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  Text(
                                    _item.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: isWide ? TextAlign.left : TextAlign.center,
                                    style: TextStyle(
                                      fontSize: isWide ? 34 : 26,
                                      fontWeight: FontWeight.w900,
                                      height: 1.08,
                                      letterSpacing: -0.6,
                                      color: Colors.white,
                                      shadows: const [
                                        Shadow(
                                          color: Colors.black54,
                                          blurRadius: 4,
                                          offset: Offset(0, 2),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
                                    crossAxisAlignment: WrapCrossAlignment.center,
                                    spacing: 8,
                                    children: [
                                      for (int i = 0; i < metaParts.length; i++) ...[
                                        Text(
                                          metaParts[i],
                                          style: const TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600,
                                            color: Colors.white70,
                                          ),
                                        ),
                                        if (i < metaParts.length - 1)
                                          const Text(
                                            '•',
                                            style: TextStyle(color: AppTheme.accentNetflix),
                                          ),
                                      ],
                                    ],
                                  ),
                                  if (_item.genres.isNotEmpty) ...[
                                    const SizedBox(height: 9),
                                    Wrap(
                                      alignment: isWide ? WrapAlignment.start : WrapAlignment.center,
                                      spacing: 6,
                                      runSpacing: 6,
                                      children: _item.genres.take(4).map((g) {
                                        return Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 9,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: const Color(0x99181822),
                                            borderRadius: BorderRadius.circular(99),
                                            border: Border.all(
                                              color: Colors.white.withValues(alpha: 0.14),
                                            ),
                                          ),
                                          child: Text(
                                            g,
                                            style: const TextStyle(
                                              fontSize: 10.5,
                                              color: Colors.white70,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  Row(
                                    mainAxisAlignment:
                                        isWide ? MainAxisAlignment.start : MainAxisAlignment.center,
                                    children: [
                                      Expanded(
                                        flex: isWide ? 0 : 1,
                                        child: SizedBox(
                                          height: 45,
                                          child: ElevatedButton.icon(
                                            onPressed: () => _openPlayer(episode: 1),
                                            icon: const Icon(
                                              Icons.play_arrow_rounded,
                                              color: Colors.black,
                                              size: 25,
                                            ),
                                            label: Text(
                                              _item.isSeries ? 'Putar Ep 1' : 'Putar Sekarang',
                                              style: const TextStyle(
                                                color: Colors.black,
                                                fontWeight: FontWeight.w800,
                                                fontSize: 14,
                                              ),
                                            ),
                                            style: ElevatedButton.styleFrom(
                                              backgroundColor: Colors.white,
                                              elevation: 0,
                                              padding: EdgeInsets.symmetric(
                                                horizontal: isWide ? 24 : 14,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(10),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        flex: isWide ? 0 : 1,
                                        child: SizedBox(
                                          height: 45,
                                          child: OutlinedButton.icon(
                                            onPressed: _toggleWatchlist,
                                            icon: Icon(
                                              _isWatchlisted
                                                  ? Icons.check_rounded
                                                  : Icons.add_rounded,
                                              color: _isWatchlisted
                                                  ? AppTheme.accentNetflixBright
                                                  : Colors.white,
                                              size: 20,
                                            ),
                                            label: Text(
                                              _isWatchlisted ? 'Tersimpan' : 'Daftar Saya',
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 13.5,
                                              ),
                                            ),
                                            style: OutlinedButton.styleFrom(
                                              backgroundColor: const Color(0xB8181822),
                                              side: BorderSide(
                                                color: _isWatchlisted
                                                    ? AppTheme.accentNetflix
                                                    : Colors.white.withValues(alpha: 0.22),
                                              ),
                                              padding: EdgeInsets.symmetric(
                                                horizontal: isWide ? 20 : 12,
                                              ),
                                              shape: RoundedRectangleBorder(
                                                borderRadius: BorderRadius.circular(10),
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
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 1080),
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isWide ? 34 : 18,
                        10,
                        isWide ? 34 : 18,
                        _item.isSeries ? 12 : 18,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_item.overview.isNotEmpty) ...[
                            Row(
                              children: [
                                Container(
                                  width: 3,
                                  height: 12,
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentNetflix,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const Text(
                                  'Sinopsis',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            GestureDetector(
                              onTap: () => setState(() => _descExpanded = !_descExpanded),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    _item.overview,
                                    maxLines: _descExpanded ? null : 3,
                                    overflow: _descExpanded
                                        ? TextOverflow.visible
                                        : TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 13.5,
                                      color: AppTheme.textSecondary,
                                      height: 1.52,
                                    ),
                                  ),
                                  if (_item.overview.length > 140) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      _descExpanded ? 'Sembunyikan' : 'Baca selengkapnya',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: AppTheme.accentNetflixBright,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                          if (_item.isSeries) ...[
                            const SizedBox(height: 22),
                            Row(
                              children: [
                                Container(
                                  width: 3,
                                  height: 12,
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    color: AppTheme.accentNetflix,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                                const Expanded(
                                  child: Text(
                                    'Daftar Episode',
                                    style: TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                if (_episodes.isNotEmpty)
                                  Text(
                                    '${_episodes.length} Eps',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      color: AppTheme.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                              ],
                            ),
                            if (seasonsCount > 1 && !_item.isDubIndo) ...[
                              const SizedBox(height: 12),
                              SizedBox(
                                height: 34,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  physics: const ClampingScrollPhysics(),
                                  itemCount: seasonsCount,
                                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                                  itemBuilder: (_, idx) {
                                    final s = idx + 1;
                                    final active = s == _selectedSeason;
                                    return GestureDetector(
                                      onTap: () {
                                        if (!active) {
                                          HapticFeedback.selectionClick();
                                          _loadSeason(s);
                                        }
                                      },
                                      child: AnimatedContainer(
                                        duration: const Duration(milliseconds: 160),
                                        padding: const EdgeInsets.symmetric(horizontal: 14),
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: active
                                              ? AppTheme.accentNetflix
                                              : AppTheme.surfaceElevated,
                                          borderRadius: BorderRadius.circular(99),
                                          border: Border.all(
                                            color: active
                                                ? AppTheme.accentNetflixBright
                                                : Colors.white.withValues(alpha: 0.1),
                                          ),
                                        ),
                                        child: Text(
                                          'Season $s',
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight:
                                                active ? FontWeight.w700 : FontWeight.w500,
                                            color: active ? Colors.white : Colors.white70,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ],
                            if (_loadingEpisodes) ...[
                              const SizedBox(height: 12),
                              const Padding(
                                padding: EdgeInsets.symmetric(vertical: 28),
                                child: Center(
                                  child: CircularProgressIndicator(
                                    color: AppTheme.accentNetflixBright,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (_item.isSeries && !_loadingEpisodes && _episodes.isNotEmpty)
                SliverList(
                  delegate: SliverChildBuilderDelegate(
                    (_, idx) {
                      final ep = _episodes[idx];
                      return Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 1080),
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              isWide ? 34 : 18,
                              0,
                              isWide ? 34 : 18,
                              idx < _episodes.length - 1 ? 10 : 18,
                            ),
                            child: InkWell(
                              onTap: () => _openPlayer(episode: ep.episodeNumber),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: AppTheme.surfaceCard,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: Colors.white.withValues(alpha: 0.06),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      clipBehavior: Clip.hardEdge,
                                      child: ep.stillUrl.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: ep.stillUrl,
                                              width: 112,
                                              height: 64,
                                              fit: BoxFit.cover,
                                              filterQuality: FilterQuality.low,
                                              memCacheWidth: 320,
                                              fadeInDuration: Duration.zero,
                                              fadeOutDuration: Duration.zero,
                                              placeholder: (_, _) => const ColoredBox(
                                                color: AppTheme.surfaceElevated,
                                              ),
                                              errorWidget: (_, _, _) => const ColoredBox(
                                                color: AppTheme.surfaceElevated,
                                                child: Icon(
                                                  Icons.play_arrow_rounded,
                                                  color: Colors.white54,
                                                ),
                                              ),
                                            )
                                          : Container(
                                              width: 112,
                                              height: 64,
                                              color: AppTheme.surfaceElevated,
                                              child: const Icon(
                                                Icons.play_arrow_rounded,
                                                color: Colors.white54,
                                              ),
                                            ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Episode ${ep.episodeNumber} • ${ep.name}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          if (ep.overview.isNotEmpty) ...[
                                            const SizedBox(height: 3),
                                            Text(
                                              ep.overview,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontSize: 11.5,
                                                color: AppTheme.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    const Icon(
                                      Icons.play_circle_fill_rounded,
                                      color: Colors.white,
                                      size: 28,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                    childCount: _episodes.length,
                    addAutomaticKeepAlives: false,
                    addSemanticIndexes: false,
                  ),
                ),
              if (_similar.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12, bottom: 28),
                    child: ContentRail(
                      eyebrow: 'REKOMENDASI',
                      title: 'Serupa dengan Ini',
                      items: _similar,
                      onItemTap: (m) {
                        Navigator.pushReplacement(
                          context,
                          buildSmoothRoute(DetailScreen(item: m)),
                        );
                      },
                    ),
                  ),
                )
              else
                const SliverToBoxAdapter(child: SizedBox(height: 28)),
            ],
          ),
          // Floating Top Bar tanpa BackdropFilter, Opacity saveLayer, atau setState saat scroll
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: ValueListenableBuilder<double>(
              valueListenable: _topBarOpacity,
              builder: (context, opacity, _) {
                return Container(
                  padding: EdgeInsets.only(
                    top: mq.padding.top + 6,
                    bottom: 8,
                    left: 10,
                    right: 16,
                  ),
                  decoration: BoxDecoration(
                    color: Color.lerp(Colors.transparent, const Color(0xF209090D), opacity),
                    border: Border(
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: opacity * 0.08),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: Color.lerp(
                              const Color(0x99000000),
                              Colors.transparent,
                              opacity,
                            ),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.arrow_back_rounded, color: Colors.white, size: 22),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _item.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w800,
                            color: Colors.white.withValues(alpha: opacity),
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

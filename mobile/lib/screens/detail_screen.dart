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
    _loadWatchlistState();
    _loadFullDetails();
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

  @override
  Widget build(BuildContext context) {
    final bg = _item.backdropUrl.isNotEmpty ? _item.backdropUrl : _item.posterUrl;
    final seasonsCount = _item.numberOfSeasons > 0 ? _item.numberOfSeasons : 1;
    final isWide = MediaQuery.sizeOf(context).width >= 680;

    return Scaffold(
      backgroundColor: AppTheme.bgObsidian,
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(),
        slivers: [
          SliverAppBar(
            expandedHeight: isWide ? 400 : 320,
            pinned: true,
            backgroundColor: AppTheme.bgBlack,
            surfaceTintColor: Colors.transparent,
            scrolledUnderElevation: 0,
            elevation: 0,
            leading: IconButton(
              icon: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.58),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              onPressed: () => Navigator.pop(context),
            ),
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  if (bg.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: bg,
                      fit: BoxFit.cover,
                      memCacheWidth: 1080,
                      placeholder: (_, _) => Container(color: AppTheme.surfaceCard),
                      errorWidget: (_, _, _) => Container(color: AppTheme.surfaceCard),
                    ),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        stops: const [0.0, 0.45, 0.85, 1.0],
                        colors: [
                          Colors.black.withValues(alpha: 0.42),
                          Colors.transparent,
                          AppTheme.bgObsidian.withValues(alpha: 0.85),
                          AppTheme.bgObsidian,
                        ],
                      ),
                    ),
                  ),
                  Center(
                    child: GestureDetector(
                      onTap: () => _openPlayer(episode: 1),
                      child: Container(
                        width: 66,
                        height: 66,
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white70, width: 2),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 40,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    isWide ? 32 : 16,
                    isWide ? 16 : 4,
                    isWide ? 32 : 16,
                    18,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (_item.posterUrl.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: CachedNetworkImage(
                                imageUrl: _item.posterUrl,
                                width: isWide ? 148 : 104,
                                height: isWide ? 220 : 154,
                                fit: BoxFit.cover,
                                memCacheWidth: isWide ? 420 : 280,
                              ),
                            ),
                          SizedBox(width: isWide ? 24 : 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 8, vertical: 3.5),
                                      decoration: BoxDecoration(
                                        color: _item.isDubIndo
                                            ? AppTheme.accentEmerald
                                            : AppTheme.accentNetflix,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        _item.isDubIndo
                                            ? 'DUBBING INDONESIA'
                                            : (_item.isSeries ? 'TV SERIES' : 'MOVIE'),
                                        style: TextStyle(
                                          fontSize: 9.5,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.4,
                                          color: _item.isDubIndo ? Colors.black : Colors.white,
                                        ),
                                      ),
                                    ),
                                    if (_item.rating > 0)
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceCard,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(color: AppTheme.borderHairline),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            const Icon(Icons.star_rounded,
                                                size: 13, color: AppTheme.accentAmber),
                                            const SizedBox(width: 3),
                                            Text(
                                              _item.rating.toStringAsFixed(1),
                                              style: const TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                                color: AppTheme.accentAmber,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  _item.title,
                                  style: const TextStyle(
                                    fontSize: 22,
                                    fontWeight: FontWeight.w900,
                                    height: 1.15,
                                    letterSpacing: -0.4,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  [
                                    if (_item.year.isNotEmpty) _item.year,
                                    if (_item.runtimeMinutes > 0) '${_item.runtimeMinutes} mnt',
                                    if (_item.isSeries) '$seasonsCount Season',
                                  ].join(' • '),
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppTheme.textSecondary,
                                  ),
                                ),
                                if (_item.genres.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: _item.genres.take(3).map((g) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 8, vertical: 3),
                                        decoration: BoxDecoration(
                                          color: AppTheme.surfaceCard,
                                          borderRadius: BorderRadius.circular(8),
                                          border: Border.all(color: AppTheme.borderHairline),
                                        ),
                                        child: Text(
                                          g,
                                          style: const TextStyle(
                                            fontSize: 10.5,
                                            color: AppTheme.textSecondary,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        height: 46,
                        child: ElevatedButton.icon(
                          onPressed: () => _openPlayer(episode: 1),
                          icon: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 26),
                          label: Text(
                            _item.isSeries ? 'Putar Episode 1' : 'Mulai Putar',
                            style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        height: 44,
                        child: OutlinedButton.icon(
                          onPressed: () async {
                            HapticFeedback.selectionClick();
                            await StorageService.toggleWatchlist(_item);
                            if (!mounted) return;
                            setState(() => _isWatchlisted = !_isWatchlisted);
                            if (!context.mounted) return;
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    _isWatchlisted
                                        ? 'Tersimpan di Daftar Saya'
                                        : 'Dihapus dari Daftar Saya',
                                  ),
                                  duration: const Duration(milliseconds: 1400),
                                ),
                              );
                          },
                          style: OutlinedButton.styleFrom(
                            backgroundColor: AppTheme.surfaceElevated,
                            foregroundColor: Colors.white,
                            side: BorderSide(
                              color: _isWatchlisted
                                  ? AppTheme.accentNetflix
                                  : Colors.white.withValues(alpha: 0.14),
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: Icon(
                            _isWatchlisted ? Icons.check_rounded : Icons.add_rounded,
                            color: _isWatchlisted ? AppTheme.accentNetflixBright : Colors.white,
                          ),
                          label: Text(
                            _isWatchlisted ? 'Tersimpan di Daftar Saya' : 'Tambah ke Daftar Saya',
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                          ),
                        ),
                      ),
                      if (_item.overview.isNotEmpty) ...[
                        const SizedBox(height: 18),
                        const Text(
                          'Sinopsis',
                          style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 6),
                        GestureDetector(
                          onTap: () => setState(() => _descExpanded = !_descExpanded),
                          child: Text(
                            _item.overview,
                            maxLines: _descExpanded ? null : 3,
                            overflow:
                                _descExpanded ? TextOverflow.visible : TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13.5,
                              color: AppTheme.textSecondary,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                      if (_item.isSeries) ...[
                        const SizedBox(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Daftar Episode',
                              style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                            ),
                            if (seasonsCount > 1 && !_item.isDubIndo)
                              DropdownButton<int>(
                                value: _selectedSeason,
                                dropdownColor: AppTheme.surfaceElevated,
                                underline: const SizedBox.shrink(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13,
                                ),
                                items: List.generate(seasonsCount, (i) => i + 1)
                                    .map((s) => DropdownMenuItem(
                                          value: s,
                                          child: Text('Season $s'),
                                        ))
                                    .toList(),
                                onChanged: (val) {
                                  if (val != null) _loadSeason(val);
                                },
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        if (_loadingEpisodes)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 24),
                            child: Center(
                              child: CircularProgressIndicator(
                                color: AppTheme.accentNetflixBright,
                              ),
                            ),
                          )
                        else
                          ListView.separated(
                            shrinkWrap: true,
                            physics: const NeverScrollableScrollPhysics(),
                            itemCount: _episodes.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (_, idx) {
                              final ep = _episodes[idx];
                              return InkWell(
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
                                        child: ep.stillUrl.isNotEmpty
                                            ? CachedNetworkImage(
                                                imageUrl: ep.stillUrl,
                                                width: 106,
                                                height: 62,
                                                fit: BoxFit.cover,
                                                memCacheWidth: 260,
                                              )
                                            : Container(
                                                width: 106,
                                                height: 62,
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
                              );
                            },
                          ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_similar.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 10, bottom: 26),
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
            ),
        ],
      ),
    );
  }
}

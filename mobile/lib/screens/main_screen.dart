import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../core/constants/app_constants.dart';
import '../core/services/api_service.dart';
import '../core/services/storage_service.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import '../widgets/content_rail.dart';
import '../widgets/hero_carousel.dart';
import '../widgets/media_card.dart';
import 'detail_screen.dart';
import 'library_screen.dart';
import 'player_screen.dart';
import 'search_screen.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final ScrollController _homeScrollController = ScrollController();
  double _headerOpacity = 0.0;
  int _navIndex = 0;

  // Home + Catalog Data (100% Dinamis)
  List<MediaItem> _trendingToday = [];
  List<MediaItem> _trending = [];
  List<MediaItem> _nowPlaying = [];
  List<MediaItem> _popularMovies = [];
  List<MediaItem> _topRatedMovies = [];
  List<MediaItem> _onTheAirTV = [];
  List<MediaItem> _netflixSeries = [];
  List<MediaItem> _popularTV = [];
  List<MediaItem> _topRatedTV = [];
  List<MediaItem> _indoNetflix = [];
  List<MediaItem> _indoBioskop = [];
  List<MediaItem> _indoSeries = [];
  List<MediaItem> _dubIndo = [];
  List<MediaItem> _animeSeries = [];
  List<MediaItem> _animeMovies = [];
  List<MediaItem> _kdrama = [];
  List<MediaItem> _latestKdrama = [];
  List<MediaItem> _recommendedKdrama = [];
  List<MediaItem> _koreanMovies = [];
  List<MediaItem> _cdrama = [];
  List<MediaItem> _mcu = [];
  List<MediaItem> _updates = [];
  List<WatchHistoryEntry> _history = [];

  bool _loadingPrimary = true;
  bool _loadingSecondary = true;
  bool _isRefreshing = false;

  // Sub-filters
  String _movieFilter = 'latest';
  int? _selectedGenreId;
  List<MediaItem> _genreMovies = [];
  String _seriesFilter = 'ontheair';
  String _indoFilter = 'netflix';
  String _asiaDubFilter = 'kdrama';

  @override
  void initState() {
    super.initState();
    _homeScrollController.addListener(_onHomeScroll);
    _bootstrap();
  }

  void _onHomeScroll() {
    final next = (_homeScrollController.offset / 180).clamp(0.0, 1.0);
    if ((next - _headerOpacity).abs() > 0.04) {
      setState(() => _headerOpacity = next);
    }
  }

  @override
  void dispose() {
    _homeScrollController.dispose();
    super.dispose();
  }

  /// Muat cache lokal terlebih dahulu (tampil instan <50ms), lalu refresh live di background.
  Future<void> _bootstrap() async {
    StorageService.getWatchlist(); // isi notifier watchlistIds
    final cached = await StorageService.loadHomeCache(allowStale: true);
    final hist = await StorageService.getHistory();

    if (cached != null && mounted) {
      setState(() {
        _trendingToday = cached['trendingToday'] ?? const [];
        _trending = cached['trending'] ?? const [];
        _nowPlaying = cached['nowPlaying'] ?? const [];
        _indoNetflix = cached['indoNetflix'] ?? const [];
        _popularMovies = cached['popularMovies'] ?? const [];
        _latestKdrama = cached['latestKdrama'] ?? const [];
        _kdrama = cached['kdrama'] ?? const [];
        _koreanMovies = cached['koreanMovies'] ?? const [];
        _onTheAirTV = cached['onTheAirTV'] ?? const [];
        _netflixSeries = cached['netflixSeries'] ?? const [];
        _history = hist;
        _loadingPrimary = false;
      });
    } else if (mounted) {
      setState(() => _history = hist);
    }

    await _loadAllData(silent: cached != null);
  }

  Future<void> _loadAllData({bool silent = false}) async {
    if (_isRefreshing) return;
    _isRefreshing = true;

    if (!silent && mounted) {
      setState(() {
        _loadingPrimary = true;
        _loadingSecondary = true;
      });
    } else if (mounted) {
      setState(() {});
    }

    try {
      // Wave 1: Tren hari ini, Bioskop terbaru, Drakor sedang tayang, Indo Netflix, Riwayat
      final wave1 = await Future.wait([
        ApiService.getTrendingToday(),
        ApiService.getTrending(timeWindow: 'week'),
        ApiService.getNowPlaying2026(),
        ApiService.getIndoNetflixLatest(),
        ApiService.getPopularMovies(),
        ApiService.getLatestKDrama(),
        StorageService.getHistory(),
      ]);

      if (!mounted) return;
      setState(() {
        _trendingToday = wave1[0] as List<MediaItem>;
        _trending = wave1[1] as List<MediaItem>;
        _nowPlaying = wave1[2] as List<MediaItem>;
        _indoNetflix = wave1[3] as List<MediaItem>;
        _popularMovies = wave1[4] as List<MediaItem>;
        _latestKdrama = wave1[5] as List<MediaItem>;
        _history = wave1[6] as List<WatchHistoryEntry>;
        _loadingPrimary = false;
      });

      // Wave 2a: Indonesia, Dub Indo, Series on-the-air, Drakor Viral & Updates
      final wave2a = await Future.wait([
        ApiService.getIndoBioskopLatest(),
        ApiService.getIndoSeriesLatest(),
        ApiService.getDubIndoList(),
        ApiService.getOnTheAirTV(),
        ApiService.getNetflixGlobalSeries(),
        ApiService.getPopularTV(),
        ApiService.getKDrama(),
        ApiService.getLatestUpdates(),
      ]);

      if (!mounted) return;
      setState(() {
        _indoBioskop = wave2a[0];
        _indoSeries = wave2a[1];
        _dubIndo = wave2a[2];
        _onTheAirTV = wave2a[3];
        _netflixSeries = wave2a[4];
        _popularTV = wave2a[5];
        _kdrama = wave2a[6];
        _updates = wave2a[7];
        _loadingSecondary = false;
      });

      // Simpan snapshot beranda ke cache lokal untuk startup instan berikutnya
      await StorageService.saveHomeCache({
        'trendingToday': _trendingToday,
        'trending': _trending,
        'nowPlaying': _nowPlaying,
        'indoNetflix': _indoNetflix,
        'popularMovies': _popularMovies,
        'latestKdrama': _latestKdrama,
        'kdrama': _kdrama,
        'onTheAirTV': _onTheAirTV,
        'netflixSeries': _netflixSeries,
        'koreanMovies': _koreanMovies,
      });

      // Wave 2b: Breather ringan sebelum memuat rail sekunder agar CPU HP tetap adem & 60fps
      await Future.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;

      final wave2b = await Future.wait([
        ApiService.getTopRatedMovies(),
        ApiService.getTopRatedTV(),
        ApiService.getAnimeSeries(),
        ApiService.getAnimeMovies(),
        ApiService.getRecommendedKDrama(),
        ApiService.getKoreanMoviesPopular(),
        ApiService.getCDrama(),
        ApiService.getMarvelCollection(),
      ]);

      if (!mounted) return;
      setState(() {
        _topRatedMovies = wave2b[0];
        _topRatedTV = wave2b[1];
        _animeSeries = wave2b[2];
        _animeMovies = wave2b[3];
        _recommendedKdrama = wave2b[4];
        _koreanMovies = wave2b[5];
        _cdrama = wave2b[6];
        _mcu = wave2b[7];
      });
    } finally {
      _isRefreshing = false;
      if (mounted) {
        setState(() {
          _loadingPrimary = false;
          _loadingSecondary = false;
        });
      }
    }
  }

  void _openDetail(MediaItem item) {
    Navigator.push(context, buildSmoothRoute(DetailScreen(item: item))).then((_) async {
      final hist = await StorageService.getHistory();
      if (mounted) setState(() => _history = hist);
    });
  }

  void _openPlayer(MediaItem item, {int? startPos, int season = 1, int episode = 1}) {
    Navigator.push(
      context,
      buildSmoothRoute(
        PlayerScreen(
          item: item,
          season: season,
          episode: episode,
          episodes: item.dubEpisodes,
          startPositionSeconds: startPos,
        ),
      ),
    ).then((_) async {
      final hist = await StorageService.getHistory();
      if (mounted) setState(() => _history = hist);
    });
  }

  void _openSearch() {
    Navigator.push(
      context,
      buildSmoothRoute(
        SearchScreen(
          initialPopular: _trendingToday.isNotEmpty ? _trendingToday : _trending,
        ),
      ),
    );
  }

  void _openLibrary() {
    Navigator.push(context, buildSmoothRoute(const LibraryScreen())).then((_) async {
      final hist = await StorageService.getHistory();
      if (mounted) setState(() => _history = hist);
    });
  }

  Future<void> _selectGenre(int? genreId) async {
    setState(() => _selectedGenreId = genreId);
    if (genreId != null) {
      final res = await ApiService.getMoviesByGenre(genreId);
      if (mounted) setState(() => _genreMovies = res);
    }
  }

  void _selectNav(int idx) {
    if (_navIndex == idx) return;
    HapticFeedback.selectionClick();
    setState(() => _navIndex = idx);
  }

  @override
  Widget build(BuildContext context) {
    final screenW = MediaQuery.sizeOf(context).width;
    final isWide = screenW >= 680;
    final isExtraWide = screenW >= 980;
    final pages = [
      _buildHomeTab(isWide: isWide),
      _buildMoviesTab(isWide: isWide),
      _buildSeriesTab(isWide: isWide),
      _buildIndonesiaTab(isWide: isWide),
      _buildDubAsiaTab(isWide: isWide),
    ];

    return Scaffold(
      extendBody: !isWide,
      backgroundColor: AppTheme.bgObsidian,
      appBar: isWide
          ? AppBar(
              backgroundColor: AppTheme.bgBlack,
              surfaceTintColor: Colors.transparent,
              scrolledUnderElevation: 0,
              elevation: 0,
              toolbarHeight: 64,
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(1),
                child: Divider(height: 1, thickness: 1, color: AppTheme.borderHairline),
              ),
              title: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    margin: const EdgeInsets.only(right: 10),
                    decoration: BoxDecoration(
                      color: AppTheme.accentNetflix,
                      borderRadius: BorderRadius.circular(7),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'M',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  const Text(
                    'McMovies.',
                    style: TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.5,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
              actions: [
                GestureDetector(
                  onTap: _openSearch,
                  child: Container(
                    width: isExtraWide ? 290 : 215,
                    height: 38,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: AppTheme.borderHairline),
                    ),
                    child: const Row(
                      children: [
                        Icon(Icons.search_rounded, size: 18, color: AppTheme.textSecondary),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Cari film, series, drakor...',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              color: AppTheme.textSecondary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                TextButton.icon(
                  onPressed: _openLibrary,
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: AppTheme.surfaceCard,
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: const BorderSide(color: AppTheme.borderHairline),
                    ),
                  ),
                  icon: const Icon(Icons.bookmark_rounded, size: 17, color: AppTheme.accentNetflixBright),
                  label: const Text(
                    'Koleksi',
                    style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 16),
              ],
            )
          : null,
      body: isWide
          ? Row(
              children: [
                Material(
                  color: AppTheme.bgBlack,
                  child: NavigationRail(
                    selectedIndex: _navIndex,
                    extended: isExtraWide,
                    minWidth: 80,
                    minExtendedWidth: 204,
                    onDestinationSelected: _selectNav,
                    backgroundColor: AppTheme.bgBlack,
                    useIndicator: true,
                    indicatorColor: AppTheme.accentNetflix.withValues(alpha: 0.22),
                    indicatorShape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    selectedIconTheme:
                        const IconThemeData(color: AppTheme.accentNetflixBright, size: 23),
                    unselectedIconTheme: const IconThemeData(color: AppTheme.textMuted, size: 22),
                    selectedLabelTextStyle: TextStyle(
                      color: Colors.white,
                      fontSize: isExtraWide ? 13.5 : 11,
                      fontWeight: FontWeight.w700,
                    ),
                    unselectedLabelTextStyle: TextStyle(
                      color: AppTheme.textMuted,
                      fontSize: isExtraWide ? 13 : 11,
                      fontWeight: FontWeight.w500,
                    ),
                    labelType: isExtraWide
                        ? NavigationRailLabelType.none
                        : NavigationRailLabelType.all,
                    destinations: const [
                      NavigationRailDestination(
                        icon: Icon(Icons.home_outlined),
                        selectedIcon: Icon(Icons.home_rounded),
                        label: Text('Beranda'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.movie_outlined),
                        selectedIcon: Icon(Icons.movie_rounded),
                        label: Text('Film'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.tv_outlined),
                        selectedIcon: Icon(Icons.tv_rounded),
                        label: Text('Series'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.local_fire_department_outlined),
                        selectedIcon: Icon(Icons.local_fire_department_rounded),
                        label: Text('Indonesia'),
                      ),
                      NavigationRailDestination(
                        icon: Icon(Icons.translate_rounded),
                        selectedIcon: Icon(Icons.translate_rounded),
                        label: Text('Dub & Asia'),
                      ),
                    ],
                  ),
                ),
                const VerticalDivider(width: 1, thickness: 1, color: AppTheme.borderHairline),
                Expanded(
                  child: ClipRect(
                    child: Container(
                      color: AppTheme.bgObsidian,
                      child: IndexedStack(index: _navIndex, children: pages),
                    ),
                  ),
                ),
              ],
            )
          : Stack(
              children: [
                IndexedStack(index: _navIndex, children: pages),
                // Floating frosted-glass top header untuk pengalaman Netflix edge-to-edge di HP
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ClipRect(
                    child: BackdropFilter(
                      filter: ImageFilter.blur(
                        sigmaX: _navIndex == 0 ? _headerOpacity * 16 : 16,
                        sigmaY: _navIndex == 0 ? _headerOpacity * 16 : 16,
                      ),
                      child: Container(
                        padding: EdgeInsets.only(
                          top: MediaQuery.paddingOf(context).top + 6,
                          bottom: 10,
                          left: 16,
                          right: 6,
                        ),
                        decoration: BoxDecoration(
                          color: AppTheme.bgObsidian.withValues(
                            alpha: _navIndex == 0 ? (_headerOpacity * 0.86) : 0.9,
                          ),
                          border: Border(
                            bottom: BorderSide(
                              color: Colors.white.withValues(
                                alpha: _navIndex == 0 ? (_headerOpacity * 0.08) : 0.08,
                              ),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 27,
                              height: 27,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: AppTheme.accentNetflix,
                                borderRadius: BorderRadius.circular(7),
                              ),
                              alignment: Alignment.center,
                              child: const Text(
                                'M',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w900,
                                  fontSize: 15.5,
                                ),
                              ),
                            ),
                            const Text(
                              'McMovies.',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                letterSpacing: -0.5,
                                color: Colors.white,
                              ),
                            ),
                            const Spacer(),
                            if (_isRefreshing)
                              const Padding(
                                padding: EdgeInsets.only(right: 6),
                                child: SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: AppTheme.accentNetflixBright,
                                  ),
                                ),
                              ),
                            IconButton(
                              onPressed: _openLibrary,
                              icon: const Icon(Icons.bookmark_outline_rounded, color: Colors.white),
                              tooltip: 'Koleksi Saya',
                            ),
                            IconButton(
                              onPressed: _openSearch,
                              icon: const Icon(Icons.search_rounded, color: Colors.white),
                              tooltip: 'Cari',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
      bottomNavigationBar: isWide
          ? null
          : ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
                child: Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0A0A10).withValues(alpha: 0.88),
                    border: Border(
                      top: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
                    ),
                  ),
                  child: BottomNavigationBar(
                    currentIndex: _navIndex,
                    onTap: _selectNav,
                    backgroundColor: Colors.transparent,
                    elevation: 0,
                    type: BottomNavigationBarType.fixed,
                    selectedItemColor: Colors.white,
                    unselectedItemColor: AppTheme.textMuted,
                    selectedFontSize: 11,
                    unselectedFontSize: 10.5,
                    selectedLabelStyle: const TextStyle(fontWeight: FontWeight.w700),
                    selectedIconTheme: const IconThemeData(color: AppTheme.accentNetflixBright),
                    items: const [
                      BottomNavigationBarItem(icon: Icon(Icons.home_rounded), label: 'Beranda'),
                      BottomNavigationBarItem(icon: Icon(Icons.movie_outlined), label: 'Film'),
                      BottomNavigationBarItem(icon: Icon(Icons.tv_rounded), label: 'Series'),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.local_fire_department_rounded),
                        label: 'Indonesia',
                      ),
                      BottomNavigationBarItem(
                        icon: Icon(Icons.translate_rounded),
                        label: 'Dub & Asia',
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildHomeTab({required bool isWide}) {
    final heroItems = _trendingToday.isNotEmpty
        ? _trendingToday
        : (_trending.isNotEmpty ? _trending : _nowPlaying);

    if (_loadingPrimary && heroItems.isEmpty) {
      return const HomeShimmerSkeleton();
    }

    return RefreshIndicator(
      color: AppTheme.accentNetflixBright,
      backgroundColor: AppTheme.surfaceElevated,
      edgeOffset: isWide ? 16 : MediaQuery.paddingOf(context).top + 56,
      onRefresh: () => _loadAllData(silent: true),
      child: CustomScrollView(
        controller: _homeScrollController,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        cacheExtent: 900,
        slivers: [
          SliverToBoxAdapter(
            child: HeroCarousel(
              items: heroItems,
              onPlay: (item) => _openPlayer(item),
              onDetail: _openDetail,
            ),
          ),
          // Quick navigation category pills
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(isWide ? 24 : 16, 12, isWide ? 24 : 16, 18),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                child: Row(
                  children: [
                    _QuickPill(
                      label: 'Film Bioskop',
                      icon: Icons.movie_rounded,
                      onTap: () => _selectNav(1),
                    ),
                    const SizedBox(width: 8),
                    _QuickPill(
                      label: 'Series',
                      icon: Icons.tv_rounded,
                      onTap: () => _selectNav(2),
                    ),
                    const SizedBox(width: 8),
                    _QuickPill(
                      label: 'Drakor Viral',
                      icon: Icons.favorite_rounded,
                      accent: true,
                      onTap: () {
                        setState(() => _asiaDubFilter = 'kdrama');
                        _selectNav(4);
                      },
                    ),
                    const SizedBox(width: 8),
                    _QuickPill(
                      label: 'Indonesia',
                      icon: Icons.local_fire_department_rounded,
                      onTap: () => _selectNav(3),
                    ),
                    const SizedBox(width: 8),
                    _QuickPill(
                      label: 'Dub Indo',
                      icon: Icons.translate_rounded,
                      onTap: () {
                        setState(() => _asiaDubFilter = 'dubindo');
                        _selectNav(4);
                      },
                    ),
                    const SizedBox(width: 8),
                    _QuickPill(
                      label: 'Anime',
                      icon: Icons.auto_awesome_rounded,
                      onTap: () {
                        setState(() => _asiaDubFilter = 'anime_tv');
                        _selectNav(4);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (_history.isNotEmpty)
            SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
                    child: const Text(
                      'Lanjutkan Menonton',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  const SizedBox(height: 11),
                  SizedBox(
                    height: 178,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
                      itemCount: _history.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 12),
                      itemBuilder: (_, idx) {
                        final entry = _history[idx];
                        return MediaCard(
                          item: entry.item,
                          landscape: true,
                          progress: entry.progress,
                          onTap: () => _openPlayer(
                            entry.item,
                            startPos: entry.positionSeconds,
                            season: entry.season,
                            episode: entry.episode,
                          ),
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
              ),
            ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'POPULER HARI INI',
              title: 'Top 10 Hari Ini',
              items: _trendingToday.isNotEmpty ? _trendingToday : _trending,
              isTop10: true,
              onItemTap: _openDetail,
              onExploreMore: () => _selectNav(1),
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'TRENDING MINGGU INI',
              title: 'Sedang Viral & Ramai Ditonton',
              items: _trending,
              onItemTap: _openDetail,
              onExploreMore: () => _selectNav(1),
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'DRAKOR DINAMIS',
              title: 'Drakor On-Going & Viral',
              items: _latestKdrama.isNotEmpty ? _latestKdrama : _kdrama,
              onItemTap: _openDetail,
              onExploreMore: () {
                setState(() => _asiaDubFilter = 'kdrama');
                _selectNav(4);
              },
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'BIOSKOP TERBARU',
              title: 'Film Bioskop Populer ${DateTime.now().year}',
              items: _nowPlaying,
              onItemTap: _openDetail,
              onExploreMore: () => _selectNav(1),
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'SERIES SEDANG HANGAT',
              title: 'Serial Global & Netflix Terbaru',
              items: _onTheAirTV.isNotEmpty
                  ? _onTheAirTV
                  : (_netflixSeries.isNotEmpty ? _netflixSeries : _popularTV),
              onItemTap: _openDetail,
              onExploreMore: () => _selectNav(2),
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'NETFLIX INDONESIA',
              title: 'Film & Series Indonesia Terbaru',
              landscape: true,
              items: _indoNetflix.isNotEmpty ? _indoNetflix : _indoBioskop,
              onItemTap: _openDetail,
              onExploreMore: () => _selectNav(3),
            ),
          ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'REKOMENDASI DRAKOR',
              title: 'Drakor Populer & Rating Tinggi',
              items: [
                ..._kdrama.take(10),
                ..._recommendedKdrama
                    .where((r) => !_kdrama.take(10).any((k) => k.id == r.id))
                    .take(10),
              ],
              onItemTap: _openDetail,
              onExploreMore: () {
                setState(() => _asiaDubFilter = 'kdrama');
                _selectNav(4);
              },
            ),
          ),
          if (_koreanMovies.isNotEmpty)
            SliverToBoxAdapter(
              child: ContentRail(
                eyebrow: 'SINEMA KOREA',
                title: 'Film Korea Populer Terbaru',
                items: _koreanMovies,
                onItemTap: _openDetail,
              ),
            ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'DUBBING INDONESIA',
              title: 'Audio Bahasa Indonesia',
              items: _dubIndo,
              onItemTap: _openDetail,
              onExploreMore: () {
                setState(() => _asiaDubFilter = 'dubindo');
                _selectNav(4);
              },
            ),
          ),
          if (_mcu.isNotEmpty)
            SliverToBoxAdapter(
              child: ContentRail(
                eyebrow: 'MARVEL STUDIOS',
                title: 'Marvel Cinematic Universe',
                items: _mcu,
                onItemTap: _openDetail,
              ),
            ),
          SliverToBoxAdapter(
            child: ContentRail(
              eyebrow: 'ANIME & C-DRAMA',
              title: 'Pilihan Asia Terbaik',
              items: [..._animeSeries.take(10), ..._cdrama.take(10)],
              onItemTap: _openDetail,
              onExploreMore: () {
                setState(() => _asiaDubFilter = 'anime_tv');
                _selectNav(4);
              },
            ),
          ),
          if (_updates.isNotEmpty)
            SliverToBoxAdapter(
              child: ContentRail(
                eyebrow: 'UPDATE TERBARU',
                title: 'Baru Diunggah',
                items: _updates,
                onItemTap: _openDetail,
              ),
            ),
          SliverToBoxAdapter(
            child: SizedBox(height: isWide ? 36 : 96),
          ),
        ],
      ),
    );
  }

  Widget _buildMoviesTab({required bool isWide}) {
    final list = _selectedGenreId != null
        ? _genreMovies
        : (_movieFilter == 'latest'
            ? _nowPlaying
            : (_movieFilter == 'popular' ? _popularMovies : _topRatedMovies));

    return _GridPageScaffold(
      isWide: isWide,
      title: 'Koleksi Film Bioskop',
      subtitle: 'Rilisan ${DateTime.now().year} terbaru, box office populer, dan rating tertinggi.',
      count: list.length,
      filterChips: [
        _FilterChipData('latest', 'Terbaru ${DateTime.now().year}'),
        const _FilterChipData('popular', 'Paling Populer'),
        const _FilterChipData('toprated', 'Rating Tertinggi'),
      ],
      activeFilter: _selectedGenreId == null ? _movieFilter : '',
      onFilterSelected: (id) {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedGenreId = null;
          _movieFilter = id;
        });
      },
      extraRow: SizedBox(
        height: 36,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 16),
          itemCount: AppConstants.genres.length + 1,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (_, idx) {
            if (idx == 0) {
              final active = _selectedGenreId == null;
              return ChoiceChip(
                label: const Text('Semua Genre'),
                selected: active,
                selectedColor: Colors.white,
                backgroundColor: AppTheme.surfaceCard,
                labelStyle: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: active ? Colors.black : Colors.white70,
                ),
                onSelected: (_) => _selectGenre(null),
              );
            }
            final g = AppConstants.genres[idx - 1];
            final gId = g['id'] as int;
            final active = _selectedGenreId == gId;
            return ChoiceChip(
              label: Text(g['name'] as String),
              selected: active,
              selectedColor: Colors.white,
              backgroundColor: AppTheme.surfaceCard,
              labelStyle: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? Colors.black : Colors.white70,
              ),
              onSelected: (_) => _selectGenre(gId),
            );
          },
        ),
      ),
      items: list,
      isLoading: _loadingPrimary,
      onRetry: _loadAllData,
      onItemTap: _openDetail,
    );
  }

  Widget _buildSeriesTab({required bool isWide}) {
    final list = _seriesFilter == 'ontheair'
        ? (_onTheAirTV.isNotEmpty ? _onTheAirTV : _netflixSeries)
        : (_seriesFilter == 'netflix'
            ? _netflixSeries
            : (_seriesFilter == 'popular' ? _popularTV : _topRatedTV));

    return _GridPageScaffold(
      isWide: isWide,
      title: 'Serial TV & Streaming',
      subtitle: 'Serial on-going, Netflix, HBO, Apple TV+, dan drama pilihan.',
      count: list.length,
      filterChips: const [
        _FilterChipData('ontheair', 'Sedang Tayang'),
        _FilterChipData('netflix', 'Netflix Global'),
        _FilterChipData('popular', 'Paling Populer'),
        _FilterChipData('toprated', 'Rating Tertinggi'),
      ],
      activeFilter: _seriesFilter,
      onFilterSelected: (id) {
        HapticFeedback.selectionClick();
        setState(() => _seriesFilter = id);
      },
      items: list,
      isLoading: _loadingSecondary,
      onRetry: _loadAllData,
      onItemTap: _openDetail,
    );
  }

  Widget _buildIndonesiaTab({required bool isWide}) {
    final list = _indoFilter == 'netflix'
        ? _indoNetflix
        : (_indoFilter == 'bioskop' ? _indoBioskop : _indoSeries);
    final monthLabel = DateFormat('MMMM yyyy').format(DateTime.now());

    return _GridPageScaffold(
      isWide: isWide,
      eyebrow: 'Update Dinamis • $monthLabel',
      title: 'Film & Series Indonesia Terbaru',
      subtitle: 'Otomatis diperbarui mengikuti rilisan Indonesia populer di Netflix & bioskop.',
      count: list.length,
      filterChips: [
        _FilterChipData('netflix', 'Netflix ID ${DateTime.now().year}'),
        const _FilterChipData('bioskop', 'Bioskop Indonesia'),
        const _FilterChipData('series', 'Series Indonesia'),
      ],
      activeFilter: _indoFilter,
      onFilterSelected: (id) {
        HapticFeedback.selectionClick();
        setState(() => _indoFilter = id);
      },
      items: list,
      isLoading: _indoFilter == 'netflix' ? _loadingPrimary : _loadingSecondary,
      onRetry: _loadAllData,
      onItemTap: _openDetail,
    );
  }

  Widget _buildDubAsiaTab({required bool isWide}) {
    final list = switch (_asiaDubFilter) {
      'dubindo' => _dubIndo,
      'anime_tv' => _animeSeries,
      'anime_movie' => _animeMovies,
      'kdrama' => _latestKdrama.isNotEmpty ? [..._latestKdrama, ..._kdrama.where((k) => !_latestKdrama.any((l) => l.id == k.id))] : _kdrama,
      'kr_movie' => _koreanMovies,
      'cdrama' => _cdrama,
      _ => _kdrama,
    };

    return _GridPageScaffold(
      isWide: isWide,
      title: 'Drakor, Dub Indo & Asia',
      subtitle: 'Drakor viral terbaru, film Korea, audio Bahasa Indonesia, anime, dan C-Drama.',
      count: list.length,
      filterChips: const [
        _FilterChipData('kdrama', 'Drakor Populer'),
        _FilterChipData('kr_movie', 'Film Korea'),
        _FilterChipData('dubindo', 'Dub Indo'),
        _FilterChipData('anime_tv', 'Anime Series'),
        _FilterChipData('anime_movie', 'Anime Movie'),
        _FilterChipData('cdrama', 'C-Drama'),
      ],
      activeFilter: _asiaDubFilter,
      onFilterSelected: (id) {
        HapticFeedback.selectionClick();
        setState(() => _asiaDubFilter = id);
      },
      items: list,
      isLoading: _loadingSecondary,
      onRetry: _loadAllData,
      onItemTap: _openDetail,
    );
  }
}

class _QuickPill extends StatelessWidget {
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final bool accent;

  const _QuickPill({
    required this.label,
    required this.icon,
    required this.onTap,
    this.accent = false,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: accent
              ? AppTheme.accentNetflix.withValues(alpha: 0.18)
              : AppTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(99),
          border: Border.all(
            color: accent
                ? AppTheme.accentNetflix.withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: accent ? AppTheme.accentNetflixBright : Colors.white70,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: accent ? Colors.white : Colors.white70,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FilterChipData {
  final String id;
  final String label;
  const _FilterChipData(this.id, this.label);
}

class _GridPageScaffold extends StatelessWidget {
  final bool isWide;
  final String? eyebrow;
  final String title;
  final String subtitle;
  final int count;
  final List<_FilterChipData> filterChips;
  final String activeFilter;
  final void Function(String id) onFilterSelected;
  final Widget? extraRow;
  final List<MediaItem> items;
  final bool isLoading;
  final Future<void> Function()? onRetry;
  final void Function(MediaItem item) onItemTap;

  const _GridPageScaffold({
    required this.isWide,
    this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.filterChips,
    required this.activeFilter,
    required this.onFilterSelected,
    this.extraRow,
    required this.items,
    this.isLoading = false,
    this.onRetry,
    required this.onItemTap,
  });

  @override
  Widget build(BuildContext context) {
    final hPad = isWide ? 24.0 : 16.0;
    final topInset = isWide ? 20.0 : MediaQuery.paddingOf(context).top + 66;

    return RefreshIndicator(
      color: AppTheme.accentNetflixBright,
      backgroundColor: AppTheme.surfaceElevated,
      edgeOffset: topInset,
      onRefresh: onRetry ?? () async {},
      child: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        cacheExtent: 800,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, topInset, hPad, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (eyebrow != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
                      decoration: BoxDecoration(
                        color: AppTheme.accentNetflix.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: AppTheme.accentNetflix.withValues(alpha: 0.4),
                        ),
                      ),
                      child: Text(
                        eyebrow!,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFFFF8A90),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.4,
                          ),
                        ),
                      ),
                      if (count > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceCard,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.borderHairline),
                          ),
                          child: Text(
                            '$count Judul',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: AppTheme.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: SizedBox(
              height: 40,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const BouncingScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: hPad),
                itemCount: filterChips.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (_, idx) {
                  final chip = filterChips[idx];
                  final active = activeFilter == chip.id;
                  return GestureDetector(
                    onTap: () => onFilterSelected(chip.id),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: Curves.easeOutCubic,
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? AppTheme.accentNetflix : AppTheme.surfaceElevated,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(
                          color: active
                              ? AppTheme.accentNetflixBright
                              : Colors.white.withValues(alpha: 0.08),
                        ),
                      ),
                      child: Text(
                        chip.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: active ? Colors.white : Colors.white70,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          if (extraRow != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.only(top: 10),
                child: extraRow!,
              ),
            ),
          if (items.isEmpty && isLoading)
            const SliverFillRemaining(
              child: Center(
                child: CircularProgressIndicator(color: AppTheme.accentNetflixBright),
              ),
            )
          else if (items.isEmpty)
            SliverFillRemaining(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Belum ada data untuk kategori ini.',
                        style: TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
                      ),
                      if (onRetry != null) ...[
                        const SizedBox(height: 12),
                        ElevatedButton(
                          onPressed: () => onRetry!(),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.accentNetflix,
                            foregroundColor: Colors.white,
                          ),
                          child: const Text(
                            'Muat Ulang',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 16, hPad, isWide ? 36 : 104),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: isWide ? 185 : 150,
                  childAspectRatio: isWide ? 0.56 : 0.54,
                  crossAxisSpacing: isWide ? 16 : 11,
                  mainAxisSpacing: isWide ? 20 : 14,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, idx) {
                    final item = items[idx];
                    return MediaCard(
                      item: item,
                      onTap: () => onItemTap(item),
                    );
                  },
                  childCount: items.length,
                  addAutomaticKeepAlives: false,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

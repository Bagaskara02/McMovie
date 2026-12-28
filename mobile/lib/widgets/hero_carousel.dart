import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/services/storage_service.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';

class HeroCarousel extends StatefulWidget {
  final List<MediaItem> items;
  final void Function(MediaItem item) onPlay;
  final void Function(MediaItem item) onDetail;
  final bool autoPlay;
  final ScrollController? verticalScrollController;

  const HeroCarousel({
    super.key,
    required this.items,
    required this.onPlay,
    required this.onDetail,
    this.autoPlay = true,
    this.verticalScrollController,
  });

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<HeroCarousel> with WidgetsBindingObserver {
  late final PageController _pageController;
  final ValueNotifier<int> _activeIndex = ValueNotifier<int>(0);
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pageController = PageController();
    _startAutoSlide();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _autoTimer?.cancel();
    } else if (state == AppLifecycleState.resumed) {
      _startAutoSlide();
    }
  }

  void _startAutoSlide() {
    _autoTimer?.cancel();
    if (!widget.autoPlay || widget.items.length <= 1) return;
    _autoTimer = Timer.periodic(const Duration(milliseconds: 6500), (_) {
      if (!mounted || !_pageController.hasClients || !widget.autoPlay) return;
      final vc = widget.verticalScrollController;
      if (vc != null && vc.hasClients && vc.offset > 120) return;
      final count = widget.items.length > 8 ? 8 : widget.items.length;
      final next = (_activeIndex.value + 1) % count;
      _pageController.animateToPage(
        next,
        duration: const Duration(milliseconds: 620),
        curve: Curves.easeInOutCubic,
      );
    });
  }

  @override
  void didUpdateWidget(covariant HeroCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length ||
        oldWidget.autoPlay != widget.autoPlay) {
      _startAutoSlide();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoTimer?.cancel();
    _pageController.dispose();
    _activeIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slides = widget.items.take(8).toList();
    if (slides.isEmpty) return const SizedBox.shrink();

    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 680;
    final heroHeight = isWide
        ? (size.height * 0.56).clamp(380.0, 480.0)
        : (size.height * 0.62).clamp(430.0, 560.0);

    final carousel = SizedBox(
      height: heroHeight,
      width: double.infinity,
      child: Stack(
        children: [
          NotificationListener<ScrollNotification>(
            onNotification: (n) {
              if (n is ScrollStartNotification && n.dragDetails != null) {
                _autoTimer?.cancel();
              } else if (n is ScrollEndNotification) {
                _startAutoSlide();
              }
              return false;
            },
            child: PageView.builder(
              controller: _pageController,
              physics: const ClampingScrollPhysics(),
              itemCount: slides.length,
              onPageChanged: (idx) => _activeIndex.value = idx,
              itemBuilder: (context, index) {
                final item = slides[index];
                return _HeroSlide(
                  item: item,
                  rank: index + 1,
                  isWide: isWide,
                  onPlay: () => widget.onPlay(item),
                  onDetail: () => widget.onDetail(item),
                );
              },
            ),
          ),
          // Indikator pill Netflix (diisolasi agar slide tidak rebuild Hero)
          Positioned(
            bottom: isWide ? 18 : 10,
            left: isWide ? null : 0,
            right: isWide ? 28 : 0,
            child: ValueListenableBuilder<int>(
              valueListenable: _activeIndex,
              builder: (context, activeIndex, _) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(slides.length, (i) {
                    final active = i == activeIndex;
                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      width: active ? 22 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: active
                            ? AppTheme.accentNetflix
                            : Colors.white.withValues(alpha: 0.34),
                        borderRadius: BorderRadius.circular(99),
                      ),
                    );
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );

    if (!isWide) return RepaintBoundary(child: ClipRect(child: carousel));
    return RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: AppTheme.borderHairline),
          ),
          clipBehavior: Clip.antiAlias,
          child: carousel,
        ),
      ),
    );
  }
}

class _HeroSlide extends StatelessWidget {
  final MediaItem item;
  final int rank;
  final bool isWide;
  final VoidCallback onPlay;
  final VoidCallback onDetail;

  const _HeroSlide({
    required this.item,
    required this.rank,
    required this.isWide,
    required this.onPlay,
    required this.onDetail,
  });

  @override
  Widget build(BuildContext context) {
    final bgUrl = isWide
        ? item.hdBackdropUrl
        : (item.hdPosterUrl.isNotEmpty ? item.hdPosterUrl : item.hdBackdropUrl);
    final mq = MediaQuery.of(context);
    final targetMemWidth = isWide
        ? 960
        : (mq.size.width * mq.devicePixelRatio).round().clamp(540, 800);

    return RepaintBoundary(
      child: GestureDetector(
        onTap: onDetail,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (bgUrl.isNotEmpty)
              CachedNetworkImage(
                imageUrl: bgUrl,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
                memCacheWidth: targetMemWidth,
                fadeInDuration: const Duration(milliseconds: 120),
                fadeOutDuration: Duration.zero,
                placeholder: (_, _) => Container(color: AppTheme.surfaceCard),
                errorWidget: (_, _, _) => Container(color: AppTheme.surfaceCard),
              )
            else
              Container(color: AppTheme.surfaceCard),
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
            // Gradient atas & bawah sinema OLED
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: isWide ? 0.22 : 0.72),
                    Colors.transparent,
                    AppTheme.bgObsidian.withValues(alpha: 0.42),
                    AppTheme.bgObsidian.withValues(alpha: 0.92),
                    AppTheme.bgObsidian,
                  ],
                  stops: const [0.0, 0.22, 0.56, 0.85, 1.0],
                ),
              ),
            ),
            // Konten Hero
            Positioned(
              left: isWide ? 34 : 18,
              right: isWide ? 34 : 18,
              bottom: isWide ? 36 : 30,
              child: Align(
                alignment: isWide ? Alignment.bottomLeft : Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: isWide ? 540 : double.infinity),
                  child: Column(
                    crossAxisAlignment:
                        isWide ? CrossAxisAlignment.start : CrossAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Badge #1 Trending Hari Ini
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: AppTheme.accentNetflix.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(
                          '#$rank TRENDING HARI INI',
                          style: const TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: Colors.white,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        item.title,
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
                        Text(
                          item.isSeries ? 'Series' : 'Film',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.white70,
                          ),
                        ),
                        if (item.year.isNotEmpty) ...[
                          const Text('•', style: TextStyle(color: AppTheme.accentNetflix)),
                          Text(
                            item.year,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white70,
                            ),
                          ),
                        ],
                        if (item.rating > 0) ...[
                          const Text('•', style: TextStyle(color: AppTheme.accentNetflix)),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.star_rounded,
                                  size: 14, color: AppTheme.accentAmber),
                              const SizedBox(width: 2.5),
                              Text(
                                item.rating.toStringAsFixed(1),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.accentAmber,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                    if (item.overview.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        item.overview,
                        maxLines: isWide ? 3 : 2,
                        overflow: TextOverflow.ellipsis,
                        textAlign: isWide ? TextAlign.left : TextAlign.center,
                        style: TextStyle(
                          fontSize: isWide ? 13 : 12,
                          color: AppTheme.textSecondary,
                          height: 1.38,
                        ),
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
                            height: 44,
                            child: ElevatedButton.icon(
                              onPressed: () {
                                HapticFeedback.lightImpact();
                                onPlay();
                              },
                              icon: const Icon(Icons.play_arrow_rounded,
                                  color: Colors.black, size: 24),
                              label: const Text(
                                'Putar',
                                style: TextStyle(
                                  color: Colors.black,
                                  fontWeight: FontWeight.w800,
                                  fontSize: 14,
                                ),
                              ),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.white,
                                elevation: 0,
                                padding: EdgeInsets.symmetric(horizontal: isWide ? 24 : 14),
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
                          child: ValueListenableBuilder<Set<String>>(
                            valueListenable: StorageService.watchlistIds,
                            builder: (context, ids, _) {
                              final saved = ids.contains(item.id);
                              return SizedBox(
                                height: 44,
                                child: OutlinedButton.icon(
                                  onPressed: () async {
                                    HapticFeedback.selectionClick();
                                    final updated =
                                        await StorageService.toggleWatchlist(item);
                                    final nowSaved = updated.any((e) => e.id == item.id);
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context)
                                      ..hideCurrentSnackBar()
                                      ..showSnackBar(
                                        SnackBar(
                                          content: Text(
                                            nowSaved
                                                ? 'Ditambahkan ke Daftar Saya'
                                                : 'Dihapus dari Daftar Saya',
                                          ),
                                          duration: const Duration(milliseconds: 1400),
                                        ),
                                      );
                                  },
                                  icon: Icon(
                                    saved ? Icons.check_rounded : Icons.add_rounded,
                                    color: saved ? AppTheme.accentNetflixBright : Colors.white,
                                    size: 20,
                                  ),
                                  label: Text(
                                    saved ? 'Tersimpan' : 'Daftar Saya',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  style: OutlinedButton.styleFrom(
                                    backgroundColor: const Color(0xB8181822),
                                    side: BorderSide(
                                      color: saved
                                          ? AppTheme.accentNetflix
                                          : Colors.white.withValues(alpha: 0.22),
                                    ),
                                    padding:
                                        EdgeInsets.symmetric(horizontal: isWide ? 20 : 12),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        SizedBox(
                          width: 44,
                          height: 44,
                          child: IconButton(
                            onPressed: onDetail,
                            tooltip: 'Detail',
                            style: IconButton.styleFrom(
                              backgroundColor: const Color(0xB8181822),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10),
                                side: BorderSide(
                                  color: Colors.white.withValues(alpha: 0.22),
                                ),
                              ),
                            ),
                            icon: const Icon(
                              Icons.info_outline_rounded,
                              color: Colors.white,
                              size: 21,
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
    );
  }
}

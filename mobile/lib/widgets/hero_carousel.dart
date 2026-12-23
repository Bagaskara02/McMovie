import 'dart:async';
import 'dart:ui';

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

  const HeroCarousel({
    super.key,
    required this.items,
    required this.onPlay,
    required this.onDetail,
  });

  @override
  State<HeroCarousel> createState() => _HeroCarouselState();
}

class _HeroCarouselState extends State<HeroCarousel> {
  late final PageController _pageController;
  Timer? _autoTimer;
  int _activeIndex = 0;

  @override
  void initState() {
    super.initState();
    _pageController = PageController();
    _startAutoSlide();
  }

  void _startAutoSlide() {
    _autoTimer?.cancel();
    if (widget.items.length <= 1) return;
    _autoTimer = Timer.periodic(const Duration(milliseconds: 6500), (_) {
      if (!mounted || !_pageController.hasClients) return;
      final count = widget.items.length > 8 ? 8 : widget.items.length;
      final next = (_activeIndex + 1) % count;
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
    if (oldWidget.items.length != widget.items.length) {
      _startAutoSlide();
    }
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    _pageController.dispose();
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
              itemCount: slides.length,
              onPageChanged: (idx) => setState(() => _activeIndex = idx),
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
          // Indikator pill Netflix
          Positioned(
            bottom: isWide ? 18 : 10,
            left: isWide ? null : 0,
            right: isWide ? 28 : 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(slides.length, (i) {
                final active = i == _activeIndex;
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
            ),
          ),
        ],
      ),
    );

    if (!isWide) return ClipRect(child: carousel);
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 4),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.borderHairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: carousel,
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
        ? (item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl)
        : (item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl);

    return GestureDetector(
      onTap: onDetail,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (bgUrl.isNotEmpty)
            CachedNetworkImage(
              imageUrl: bgUrl,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              memCacheWidth: isWide ? 1400 : 880,
              fadeInDuration: const Duration(milliseconds: 220),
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
                            blurRadius: 16,
                            offset: Offset(0, 4),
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
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: BackdropFilter(
                                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                                  child: SizedBox(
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
                                        backgroundColor: Colors.white.withValues(alpha: 0.14),
                                        side: BorderSide(
                                          color: saved
                                              ? AppTheme.accentNetflix
                                              : Colors.white.withValues(alpha: 0.24),
                                        ),
                                        padding:
                                            EdgeInsets.symmetric(horizontal: isWide ? 20 : 12),
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(10),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: IconButton(
                                onPressed: onDetail,
                                tooltip: 'Detail',
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.white.withValues(alpha: 0.12),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    side: BorderSide(
                                      color: Colors.white.withValues(alpha: 0.2),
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
    );
  }
}

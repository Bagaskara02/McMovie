import 'package:cached_network_image/cached_network_image.dart';
import 'package:carousel_slider/carousel_slider.dart';
import 'package:flutter/material.dart';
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
  int _activeIndex = 0;

  @override
  Widget build(BuildContext context) {
    final slides = widget.items.take(6).toList();
    final size = MediaQuery.sizeOf(context);
    final isWide = size.width >= 680;
    final heroHeight = isWide
        ? (size.height * 0.54).clamp(380.0, 500.0)
        : (size.height * 0.52).clamp(360.0, 520.0);
    if (slides.isEmpty) {
      return Container(
        height: heroHeight,
        margin: isWide ? const EdgeInsets.fromLTRB(24, 16, 24, 4) : EdgeInsets.zero,
        decoration: BoxDecoration(
          color: AppTheme.surfaceCard,
          borderRadius: BorderRadius.circular(isWide ? 20 : 0),
        ),
      );
    }

    final carousel = Stack(
      children: [
        CarouselSlider.builder(
          itemCount: slides.length,
          options: CarouselOptions(
            height: heroHeight,
            viewportFraction: 1.0,
            autoPlay: slides.length > 1,
            autoPlayInterval: const Duration(seconds: 7),
            onPageChanged: (index, _) => setState(() => _activeIndex = index),
          ),
          itemBuilder: (context, index, _) {
            final item = slides[index];
            final bg = item.backdropUrl.isNotEmpty ? item.backdropUrl : item.posterUrl;
            return GestureDetector(
              onTap: () => widget.onDetail(item),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (bg.isNotEmpty)
                    CachedNetworkImage(
                      imageUrl: bg,
                      fit: BoxFit.cover,
                      alignment: isWide ? Alignment.topCenter : Alignment.center,
                      filterQuality: FilterQuality.medium,
                      memCacheWidth: isWide ? 1400 : 720,
                      placeholder: (_, _) => Container(color: AppTheme.surfaceCard),
                      errorWidget: (_, _, _) => Container(color: AppTheme.surfaceCard),
                    ),
                  if (isWide)
                    Container(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            AppTheme.bgObsidian.withValues(alpha: 0.94),
                            AppTheme.bgObsidian.withValues(alpha: 0.65),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.48, 0.88],
                        ),
                      ),
                    ),
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [
                          Colors.black.withValues(alpha: isWide ? 0.18 : 0.45),
                          Colors.black.withValues(alpha: 0.12),
                          AppTheme.bgObsidian.withValues(alpha: 0.85),
                          AppTheme.bgObsidian,
                        ],
                        stops: const [0.0, 0.35, 0.78, 1.0],
                      ),
                    ),
                  ),
                  Positioned(
                    left: isWide ? 32 : 16,
                    right: isWide ? 32 : 16,
                    bottom: isWide ? 34 : 28,
                    child: Align(
                      alignment: Alignment.bottomLeft,
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxWidth: isWide ? 540 : double.infinity),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.16),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                                  ),
                                  child: Text(
                                    item.isSeries ? 'SERIES' : 'MOVIE',
                                    style: const TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 1.0,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                if (item.rating > 0) ...[
                                  const Icon(Icons.star_rounded, size: 15, color: AppTheme.accentAmber),
                                  const SizedBox(width: 3),
                                  Text(
                                    item.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: AppTheme.accentAmber,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                ],
                                if (item.year.isNotEmpty)
                                  Text(
                                    item.year,
                                    style: const TextStyle(fontSize: 12.5, color: AppTheme.textSecondary),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              item.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: isWide ? 32 : 24,
                                fontWeight: FontWeight.w800,
                                height: 1.12,
                                letterSpacing: -0.4,
                                color: Colors.white,
                              ),
                            ),
                            if (item.overview.isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Text(
                                item.overview,
                                maxLines: isWide ? 3 : 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: isWide ? 13.5 : 12.5,
                                  color: AppTheme.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                            ],
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                ElevatedButton.icon(
                                  onPressed: () => widget.onPlay(item),
                                  icon: const Icon(Icons.play_arrow_rounded, color: Colors.black, size: 22),
                                  label: const Text(
                                    'Mulai Putar',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isWide ? 22 : 18,
                                      vertical: isWide ? 12 : 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                OutlinedButton(
                                  onPressed: () => widget.onDetail(item),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                                    backgroundColor: Colors.black.withValues(alpha: 0.35),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isWide ? 20 : 16,
                                      vertical: isWide ? 12 : 10,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(24),
                                    ),
                                  ),
                                  child: const Text(
                                    'Detail',
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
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
          },
        ),
        Positioned(
          bottom: isWide ? 18 : 10,
          left: isWide ? null : 0,
          right: isWide ? 28 : 0,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(slides.length, (i) {
              final active = i == _activeIndex;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                margin: const EdgeInsets.symmetric(horizontal: 3),
                width: active ? 20 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active ? Colors.white : Colors.white.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(3),
                ),
              );
            }),
          ),
        ),
      ],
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

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shimmer/shimmer.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';

class MediaCard extends StatefulWidget {
  final MediaItem item;
  final VoidCallback onTap;
  final bool landscape;
  final double? width;
  final double? progress;
  final bool showAudioLabel;
  final bool showMeta;

  const MediaCard({
    super.key,
    required this.item,
    required this.onTap,
    this.landscape = false,
    this.width,
    this.progress,
    this.showAudioLabel = false,
    this.showMeta = true,
  });

  @override
  State<MediaCard> createState() => _MediaCardState();
}

class _MediaCardState extends State<MediaCard> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final cardW = widget.width ?? (widget.landscape ? 228.0 : 128.0);
    final imgUrl = widget.landscape && item.backdropUrl.isNotEmpty
        ? item.backdropUrl
        : (item.posterUrl.isNotEmpty ? item.posterUrl : item.backdropUrl);

    return RepaintBoundary(
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) {
          setState(() => _pressed = false);
          HapticFeedback.selectionClick();
          widget.onTap();
        },
        child: AnimatedScale(
          scale: _pressed ? 0.94 : 1.0,
          duration: const Duration(milliseconds: 110),
          curve: Curves.easeOutCubic,
          child: SizedBox(
            width: cardW,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AspectRatio(
                  aspectRatio: widget.landscape ? 16 / 9 : 2 / 3,
                  child: Container(
                    decoration: BoxDecoration(
                      color: AppTheme.surfaceCard,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.7,
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (imgUrl.isNotEmpty)
                          CachedNetworkImage(
                            imageUrl: imgUrl,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                            memCacheWidth: widget.landscape ? 520 : 340,
                            fadeInDuration: const Duration(milliseconds: 170),
                            placeholder: (_, _) => const _CardShimmer(),
                            errorWidget: (_, _, _) => _CardFallback(title: item.title),
                          )
                        else
                          _CardFallback(title: item.title),
                        // Vignette bawah halus ala Netflix
                        Positioned.fill(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                stops: const [0.58, 1.0],
                                colors: [
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.72),
                                ],
                              ),
                            ),
                          ),
                        ),
                        // Badge kiri atas
                        if (widget.showAudioLabel || item.badge.isNotEmpty)
                          Positioned(
                            top: 7,
                            left: 7,
                            right: 7,
                            child: Align(
                              alignment: Alignment.topLeft,
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6.5, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: item.isDubIndo
                                      ? AppTheme.accentEmerald
                                      : (item.badge.toLowerCase().contains('viral') ||
                                              item.badge.toLowerCase().contains('trending'))
                                          ? AppTheme.accentNetflix.withValues(alpha: 0.92)
                                          : Colors.black.withValues(alpha: 0.72),
                                  borderRadius: BorderRadius.circular(5),
                                  border: item.isDubIndo
                                      ? null
                                      : Border.all(
                                          color: Colors.white.withValues(alpha: 0.16),
                                          width: 0.6,
                                        ),
                                ),
                                child: Text(
                                  widget.showAudioLabel
                                      ? (item.isDubIndo
                                          ? 'DUB INDO'
                                          : (item.isSeries
                                              ? 'SUB INDO • SERIES'
                                              : 'SUB INDO • FILM'))
                                      : item.badge,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 8.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.3,
                                    color: item.isDubIndo ? Colors.black : Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        // Rating badge kanan bawah kaca transparan
                        if (item.rating > 0 && widget.progress == null)
                          Positioned(
                            right: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.68),
                                borderRadius: BorderRadius.circular(5),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(Icons.star_rounded,
                                      size: 11, color: AppTheme.accentAmber),
                                  const SizedBox(width: 2),
                                  Text(
                                    item.rating.toStringAsFixed(1),
                                    style: const TextStyle(
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        // Progress bar merah Netflix untuk Continue Watching
                        if (widget.progress != null && widget.progress! > 0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              height: 3.5,
                              color: Colors.white.withValues(alpha: 0.22),
                              alignment: Alignment.centerLeft,
                              child: FractionallySizedBox(
                                widthFactor: widget.progress!.clamp(0.04, 1.0),
                                child: Container(color: AppTheme.accentNetflix),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (widget.showMeta) ...[
                  const SizedBox(height: 6),
                  Text(
                    item.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.textPrimary,
                      letterSpacing: -0.1,
                    ),
                  ),
                  const SizedBox(height: 1.5),
                  Text(
                    [
                      if (item.year.isNotEmpty) item.year,
                      item.isSeries ? 'Series' : 'Film',
                    ].join(' • '),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class Top10MediaCard extends StatelessWidget {
  final int rank;
  final MediaItem item;
  final VoidCallback onTap;

  const Top10MediaCard({
    super.key,
    required this.rank,
    required this.item,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rankStr = rank.toString();
    final leftOffset = rank >= 10 ? 52.0 : 40.0;
    final fontSize = rank >= 10 ? 94.0 : 112.0;

    return RepaintBoundary(
      child: SizedBox(
        width: leftOffset + 120,
        height: 186,
        child: Stack(
          alignment: Alignment.bottomLeft,
          children: [
            Positioned(
              left: 0,
              bottom: -8,
              child: IgnorePointer(
                child: Stack(
                  children: [
                    Text(
                      rankStr,
                      style: TextStyle(
                        fontSize: fontSize,
                        fontWeight: FontWeight.w900,
                        height: 0.9,
                        letterSpacing: -6,
                        foreground: Paint()
                          ..style = PaintingStyle.stroke
                          ..strokeWidth = 3.0
                          ..color = Colors.white.withValues(alpha: 0.65),
                      ),
                    ),
                    Text(
                      rankStr,
                      style: TextStyle(
                        fontSize: fontSize,
                        fontWeight: FontWeight.w900,
                        height: 0.9,
                        letterSpacing: -6,
                        color: AppTheme.bgObsidian,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Positioned(
              left: leftOffset,
              top: 4,
              child: MediaCard(
                item: item,
                width: 118,
                showMeta: false,
                onTap: onTap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CardShimmer extends StatelessWidget {
  const _CardShimmer();

  @override
  Widget build(BuildContext context) {
    return Shimmer.fromColors(
      baseColor: const Color(0xFF15151E),
      highlightColor: const Color(0xFF252534),
      child: Container(color: const Color(0xFF15151E)),
    );
  }
}

class _CardFallback extends StatelessWidget {
  final String title;
  const _CardFallback({required this.title});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF251319), Color(0xFF14141C)],
        ),
      ),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(10),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.movie_rounded, color: Colors.white38, size: 26),
          const SizedBox(height: 6),
          Text(
            title,
            textAlign: TextAlign.center,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10.5,
              color: AppTheme.textSecondary,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

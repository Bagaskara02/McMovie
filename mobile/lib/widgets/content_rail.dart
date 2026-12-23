import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import 'media_card.dart';

class ContentRail extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final List<MediaItem> items;
  final bool landscape;
  final bool isTop10;
  final void Function(MediaItem item) onItemTap;
  final VoidCallback? onExploreMore;

  const ContentRail({
    super.key,
    required this.title,
    this.eyebrow,
    required this.items,
    this.landscape = false,
    this.isTop10 = false,
    required this.onItemTap,
    this.onExploreMore,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final isWide = MediaQuery.sizeOf(context).width >= 680;
    final hPad = isWide ? 24.0 : 16.0;
    final cardW = isWide ? (landscape ? 264.0 : 148.0) : (landscape ? 228.0 : 128.0);
    final displayItems = isTop10
        ? items.take(10).toList()
        : (items.length > 20 ? items.take(20).toList() : items);

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: hPad),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (eyebrow != null && eyebrow!.isNotEmpty) ...[
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 3,
                              height: 10,
                              margin: const EdgeInsets.only(right: 6),
                              decoration: BoxDecoration(
                                color: AppTheme.accentNetflix,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            Text(
                              eyebrow!,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 1.1,
                                color: AppTheme.textSecondary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                      ],
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: isWide ? 19 : 17,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                          color: AppTheme.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onExploreMore != null)
                  TextButton(
                    onPressed: onExploreMore,
                    style: TextButton.styleFrom(
                      foregroundColor: AppTheme.textSecondary,
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Lihat Semua',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                        SizedBox(width: 2),
                        Icon(Icons.chevron_right_rounded, size: 17),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 11),
          SizedBox(
            height: isTop10
                ? 188
                : (isWide ? (landscape ? 198 : 270) : (landscape ? 174 : 238)),
            child: isTop10
                ? ListView.separated(
                    scrollDirection: Axis.horizontal,
                    physics: const ClampingScrollPhysics(),
                    clipBehavior: Clip.hardEdge,
                    cacheExtent: 360,
                    addAutomaticKeepAlives: false,
                    addSemanticIndexes: false,
                    padding: EdgeInsets.symmetric(horizontal: hPad),
                    itemCount: displayItems.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final item = displayItems[index];
                      return Top10MediaCard(
                        rank: index + 1,
                        item: item,
                        onTap: () => onItemTap(item),
                      );
                    },
                  )
                : Builder(
                    builder: (_) {
                      final gap = isWide ? 14.0 : 11.0;
                      return ListView.builder(
                        scrollDirection: Axis.horizontal,
                        physics: const ClampingScrollPhysics(),
                        clipBehavior: Clip.hardEdge,
                        cacheExtent: 360,
                        itemExtent: cardW + gap,
                        addAutomaticKeepAlives: false,
                        addSemanticIndexes: false,
                        padding: EdgeInsets.only(left: hPad, right: hPad - gap),
                        itemCount: displayItems.length,
                        itemBuilder: (context, index) {
                          final item = displayItems[index];
                          return Padding(
                            padding: EdgeInsets.only(right: gap),
                            child: MediaCard(
                              item: item,
                              landscape: landscape,
                              width: cardW,
                              onTap: () => onItemTap(item),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
          SizedBox(height: isWide ? 24 : 20),
        ],
      ),
    );
  }
}

class HomeShimmerSkeleton extends StatelessWidget {
  const HomeShimmerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final heroH = (size.height * 0.56).clamp(380.0, 500.0);

    return Shimmer.fromColors(
      baseColor: const Color(0xFF14141C),
      highlightColor: const Color(0xFF242433),
      child: SingleChildScrollView(
        physics: const NeverScrollableScrollPhysics(),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(height: heroH, width: double.infinity, color: Colors.white),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 20,
                width: 190,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 192,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: 4,
                separatorBuilder: (_, _) => const SizedBox(width: 11),
                itemBuilder: (_, _) => Container(
                  width: 128,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 24),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                height: 20,
                width: 150,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 192,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: 4,
                separatorBuilder: (_, _) => const SizedBox(width: 11),
                itemBuilder: (_, _) => Container(
                  width: 128,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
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

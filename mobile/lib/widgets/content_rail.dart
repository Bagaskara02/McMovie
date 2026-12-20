import 'package:flutter/material.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import 'media_card.dart';

class ContentRail extends StatelessWidget {
  final String title;
  final String? eyebrow;
  final List<MediaItem> items;
  final bool landscape;
  final VoidCallback? onExploreMore;
  final void Function(MediaItem item) onItemTap;

  const ContentRail({
    super.key,
    required this.title,
    this.eyebrow,
    required this.items,
    this.landscape = false,
    this.onExploreMore,
    required this.onItemTap,
  });

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final isWide = MediaQuery.sizeOf(context).width >= 680;
    final hPad = isWide ? 24.0 : 16.0;
    final cardW = isWide ? (landscape ? 256.0 : 148.0) : null;

    return Column(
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
                    if (eyebrow != null && eyebrow!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          eyebrow!,
                          style: TextStyle(
                            fontSize: isWide ? 10.5 : 10,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.4,
                            color: AppTheme.textSecondary,
                          ),
                        ),
                      ),
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: isWide ? 19.5 : 17,
                        fontWeight: FontWeight.w700,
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
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text('Lihat Semua', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                      SizedBox(width: 2),
                      Icon(Icons.chevron_right_rounded, size: 16),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: isWide ? (landscape ? 196 : 272) : (landscape ? 172 : 242),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.hardEdge,
            cacheExtent: 320,
            padding: EdgeInsets.symmetric(horizontal: hPad),
            itemCount: items.length > 20 ? 20 : items.length,
            separatorBuilder: (_, _) => SizedBox(width: isWide ? 16 : 12),
            itemBuilder: (context, index) {
              final item = items[index];
              return MediaCard(
                item: item,
                landscape: landscape,
                width: cardW,
                onTap: () => onItemTap(item),
              );
            },
          ),
        ),
        SizedBox(height: isWide ? 24 : 20),
      ],
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import '../widgets/media_card.dart';

class CollectionScreen extends StatefulWidget {
  final String title;
  final String? eyebrow;
  final String? subtitle;
  final List<MediaItem> items;
  final void Function(MediaItem item) onItemTap;

  const CollectionScreen({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    required this.items,
    required this.onItemTap,
  });

  @override
  State<CollectionScreen> createState() => _CollectionScreenState();
}

class _CollectionScreenState extends State<CollectionScreen> {
  String _sortMode = 'newest'; // 'newest' | 'chronological' | 'rating'

  List<MediaItem> get _sortedItems {
    final copy = List<MediaItem>.from(widget.items);
    switch (_sortMode) {
      case 'chronological':
        copy.sort((a, b) => a.releaseDate.compareTo(b.releaseDate));
      case 'rating':
        copy.sort((a, b) {
          final cmp = b.rating.compareTo(a.rating);
          return cmp != 0 ? cmp : b.popularity.compareTo(a.popularity);
        });
      default:
        copy.sort((a, b) => b.releaseDate.compareTo(a.releaseDate));
    }
    return copy;
  }

  Widget _buildSortChip(String mode, String label) {
    final active = _sortMode == mode;
    return GestureDetector(
      onTap: () {
        if (_sortMode == mode) return;
        HapticFeedback.selectionClick();
        setState(() => _sortMode = mode);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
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
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? Colors.white : Colors.white70,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isWide = MediaQuery.sizeOf(context).width >= 680;
    final hPad = isWide ? 24.0 : 16.0;
    final sorted = _sortedItems;

    return Scaffold(
      backgroundColor: AppTheme.bgObsidian,
      appBar: AppBar(
        backgroundColor: AppTheme.bgObsidian,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        elevation: 0,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(right: 16),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(
                color: AppTheme.surfaceCard,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.borderHairline),
              ),
              child: Text(
                '${widget.items.length} Film',
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textSecondary,
                ),
              ),
            ),
          ),
        ],
      ),
      body: CustomScrollView(
        physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        cacheExtent: 600,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.eyebrow != null && widget.eyebrow!.isNotEmpty) ...[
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
                        widget.eyebrow!,
                        style: const TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: Color(0xFFFF8A90),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  if (widget.subtitle != null && widget.subtitle!.isNotEmpty) ...[
                    Text(
                      widget.subtitle!,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppTheme.textSecondary,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      physics: const ClampingScrollPhysics(),
                      children: [
                        _buildSortChip('newest', 'Terbaru'),
                        const SizedBox(width: 8),
                        _buildSortChip('chronological', 'Urutan Rilis'),
                        const SizedBox(width: 8),
                        _buildSortChip('rating', 'Rating Tertinggi'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 32),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: isWide ? 185 : 150,
                childAspectRatio: isWide ? 0.56 : 0.54,
                crossAxisSpacing: isWide ? 16 : 11,
                mainAxisSpacing: isWide ? 20 : 14,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, idx) {
                  final item = sorted[idx];
                  return MediaCard(
                    item: item,
                    onTap: () => widget.onItemTap(item),
                  );
                },
                childCount: sorted.length,
                addAutomaticKeepAlives: false,
                addSemanticIndexes: false,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

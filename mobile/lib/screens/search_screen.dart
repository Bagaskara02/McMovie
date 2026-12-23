import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/services/api_service.dart';
import '../core/theme/app_theme.dart';
import '../models/media_item.dart';
import '../widgets/media_card.dart';
import 'detail_screen.dart';

class SearchScreen extends StatefulWidget {
  final List<MediaItem> initialPopular;

  const SearchScreen({super.key, this.initialPopular = const []});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final TextEditingController _controller = TextEditingController();
  Timer? _debounce;
  List<MediaItem> _results = [];
  bool _loading = false;
  bool _hasSearched = false;
  String _audioFilter = 'all'; // 'all' | 'dub' | 'sub'

  static const _quickTags = [
    'Korea',
    'Netflix',
    'Indonesia',
    'Action',
    'Anime',
    'Horror',
    '2026',
    'Marvel',
  ];

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String val) {
    _debounce?.cancel();
    if (val.trim().isEmpty) {
      setState(() {
        _results = [];
        _hasSearched = false;
        _loading = false;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 280), () => _performSearch(val));
  }

  void _applyQuickTag(String tag) {
    HapticFeedback.selectionClick();
    _controller.text = tag;
    _controller.selection = TextSelection.fromPosition(TextPosition(offset: tag.length));
    _debounce?.cancel();
    _performSearch(tag);
  }

  Future<void> _performSearch(String query) async {
    setState(() => _loading = true);
    final res = await ApiService.searchAll(query);
    if (mounted) {
      setState(() {
        _results = res;
        _loading = false;
        _hasSearched = true;
      });
    }
  }

  Widget _buildFilterChip({
    required String id,
    required String label,
    required Color activeBg,
    required Color activeFg,
    Color? dotColor,
  }) {
    final active = _audioFilter == id;
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        setState(() => _audioFilter = id);
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: active ? activeBg : AppTheme.surfaceElevated,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? activeBg : AppTheme.borderHairline,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: active ? activeFg : dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active ? activeFg : AppTheme.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionHeader({
    required String badgeText,
    required String title,
    required int count,
    required bool isDub,
  }) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
            decoration: BoxDecoration(
              color: isDub ? AppTheme.accentEmerald : AppTheme.accentNetflix,
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(
              badgeText,
              style: TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w800,
                color: isDub ? Colors.black : Colors.white,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          Text(
            '$count judul',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: isDub ? AppTheme.accentEmerald : AppTheme.textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildResultsGrid(List<MediaItem> items, {bool showAudioLabel = true}) {
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid(
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          childAspectRatio: 0.54,
          crossAxisSpacing: 11,
          mainAxisSpacing: 14,
        ),
        delegate: SliverChildBuilderDelegate(
          (context, idx) {
            final item = items[idx];
            return MediaCard(
              item: item,
              showAudioLabel: showAudioLabel,
              onTap: () => Navigator.push(
                context,
                buildSmoothRoute(DetailScreen(item: item)),
              ),
            );
          },
          childCount: items.length,
          addAutomaticKeepAlives: false,
          addSemanticIndexes: false,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dubItems = _results.where((e) => e.isDubIndo).toList();
    final subItems = _results.where((e) => !e.isDubIndo).toList();
    final showDub = (_audioFilter == 'all' || _audioFilter == 'dub') && dubItems.isNotEmpty;
    final showSub = (_audioFilter == 'all' || _audioFilter == 'sub') && subItems.isNotEmpty;

    return Scaffold(
      backgroundColor: AppTheme.bgObsidian,
      appBar: AppBar(
        backgroundColor: AppTheme.bgObsidian,
        titleSpacing: 0,
        title: Container(
          height: 42,
          margin: const EdgeInsets.only(right: 16),
          decoration: BoxDecoration(
            color: AppTheme.surfaceElevated,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
          ),
          child: TextField(
            controller: _controller,
            autofocus: true,
            onChanged: _onChanged,
            textInputAction: TextInputAction.search,
            onSubmitted: _performSearch,
            style: const TextStyle(fontSize: 13.5, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Cari film, drakor, anime, atau dub indo...',
              hintStyle: const TextStyle(fontSize: 13, color: AppTheme.textMuted),
              border: InputBorder.none,
              prefixIcon: const Icon(Icons.search_rounded, color: AppTheme.textSecondary, size: 20),
              suffixIcon: _controller.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppTheme.textSecondary, size: 18),
                      onPressed: () {
                        _controller.clear();
                        _onChanged('');
                      },
                    )
                  : null,
              contentPadding: const EdgeInsets.symmetric(vertical: 11),
            ),
          ),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AppTheme.accentNetflixBright))
          : !_hasSearched
              ? CustomScrollView(
                  physics: const ClampingScrollPhysics(),
                  cacheExtent: 500,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Pencarian Cepat',
                              style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: _quickTags.map((tag) {
                                return ActionChip(
                                  onPressed: () => _applyQuickTag(tag),
                                  backgroundColor: AppTheme.surfaceCard,
                                  side: const BorderSide(color: AppTheme.borderHairline),
                                  label: Text(
                                    tag,
                                    style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            if (widget.initialPopular.isNotEmpty) ...[
                              const SizedBox(height: 22),
                              const Text(
                                'Populer Hari Ini',
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (widget.initialPopular.isNotEmpty)
                      _buildResultsGrid(widget.initialPopular.take(15).toList(), showAudioLabel: false),
                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                  ],
                )
              : _results.isEmpty
                  ? const Center(
                      child: Text(
                        'Tidak ada hasil yang cocok.',
                        style: TextStyle(fontSize: 13.5, color: AppTheme.textSecondary),
                      ),
                    )
                  : Column(
                      children: [
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          physics: const ClampingScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                          child: Row(
                            children: [
                              _buildFilterChip(
                                id: 'all',
                                label: 'Semua (${_results.length})',
                                activeBg: AppTheme.accentNetflix,
                                activeFg: Colors.white,
                              ),
                              const SizedBox(width: 8),
                              _buildFilterChip(
                                id: 'dub',
                                label: 'Dub Indo (${dubItems.length})',
                                activeBg: AppTheme.accentEmerald,
                                activeFg: Colors.black,
                                dotColor: AppTheme.accentEmerald,
                              ),
                              const SizedBox(width: 8),
                              _buildFilterChip(
                                id: 'sub',
                                label: 'Sub Indo / Original (${subItems.length})',
                                activeBg: Colors.white,
                                activeFg: Colors.black,
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: (!showDub && !showSub)
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        _audioFilter == 'dub'
                                            ? 'Tidak ada hasil Dubbing Indonesia.'
                                            : 'Tidak ada hasil Sub Indo / Original.',
                                        style: const TextStyle(
                                          fontSize: 13.5,
                                          color: AppTheme.textSecondary,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      TextButton(
                                        onPressed: () => setState(() => _audioFilter = 'all'),
                                        child: Text(
                                          'Tampilkan Semua (${_results.length})',
                                          style: const TextStyle(
                                              color: AppTheme.accentNetflixBright),
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : CustomScrollView(
                                  physics: const ClampingScrollPhysics(),
                                  cacheExtent: 500,
                                  slivers: [
                                    if (showDub) ...[
                                      SliverToBoxAdapter(
                                        child: _buildSectionHeader(
                                          badgeText: 'DUB INDO',
                                          title: 'Audio Dubbing Indonesia',
                                          count: dubItems.length,
                                          isDub: true,
                                        ),
                                      ),
                                      _buildResultsGrid(dubItems),
                                    ],
                                    if (showSub) ...[
                                      SliverToBoxAdapter(
                                        child: _buildSectionHeader(
                                          badgeText: 'SUB INDO',
                                          title: 'Film & Series (Sub Indo / Original)',
                                          count: subItems.length,
                                          isDub: false,
                                        ),
                                      ),
                                      _buildResultsGrid(subItems),
                                    ],
                                    const SliverToBoxAdapter(child: SizedBox(height: 24)),
                                  ],
                                ),
                        ),
                      ],
                    ),
    );
  }
}

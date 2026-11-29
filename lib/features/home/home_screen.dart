import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../core/tools.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../widgets/ad_banner_widget.dart';
import '../../widgets/ad_native_card.dart';
import '../../widgets/hero_header.dart';
import '../../widgets/theme_toggle.dart';
import '../../widgets/tool_card.dart';

/// Home: gradient hero, iOS-style search, category-sectioned tool grid.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  String _query = '';
  late final TextEditingController _searchController;
  late final FocusNode _searchFocusNode;
  PfCategory? _selectedCategory;
  List<String> _pinnedToolIds = const [
    'pdf_merge',
    'image_compress',
  ];

  @override
  void initState() {
    super.initState();
    _searchController = TextEditingController();
    _searchFocusNode = FocusNode();
    _searchFocusNode.addListener(_onSearchFocusChanged);
    _loadFavorites();
  }

  void _onSearchFocusChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _searchFocusNode.removeListener(_onSearchFocusChanged);
    _searchFocusNode.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _clearSearch() {
    if (_query.isNotEmpty || _searchController.text.isNotEmpty) {
      setState(() {
        _query = '';
        _searchController.clear();
      });
    }
    _searchFocusNode.unfocus();
  }

  void _handleBack() {
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (hasKeyboard || _searchFocusNode.hasFocus) {
      _searchFocusNode.unfocus();
      if (_query.isEmpty && _searchController.text.isEmpty) {
        if (mounted) setState(() {});
      }
    } else if (_query.isNotEmpty || _searchController.text.isNotEmpty) {
      _clearSearch();
    } else if (_selectedCategory != null) {
      setState(() => _selectedCategory = null);
    }
  }

  Future<void> _loadFavorites() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('pf.favorite_tools');
    if (saved != null && mounted) {
      setState(() => _pinnedToolIds = saved);
    }
  }

  Future<void> _togglePin(String toolId) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = List<String>.from(_pinnedToolIds);
    final isPinnedNow = !updated.contains(toolId);
    if (isPinnedNow) {
      updated.add(toolId);
    } else {
      updated.remove(toolId);
    }
    await prefs.setStringList('pf.favorite_tools', updated);
    if (mounted) {
      setState(() => _pinnedToolIds = updated);
      final tool = kPfTools.firstWhere(
        (t) => t.id == toolId,
        orElse: () => kPfTools.first,
      );
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isPinnedNow
                ? 'Pinned "${tool.title}" to Quick Access'
                : 'Unpinned "${tool.title}"',
          ),
          duration: const Duration(seconds: 2),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final filteredByCategory = _selectedCategory == null
        ? kPfTools
        : kPfTools.where((t) => t.category == _selectedCategory).toList();

    final tools = filteredByCategory
        .where((t) =>
            _query.isEmpty ||
            t.title.toLowerCase().contains(_query) ||
            t.subtitle.toLowerCase().contains(_query))
        .toList();

    final pinnedTools = kPfTools
        .where((t) => _pinnedToolIds.contains(t.id))
        .toList();

    final categories = PfCategory.values
        .where((c) =>
            (_selectedCategory == null || c == _selectedCategory) &&
            tools.any((t) => t.category == c))
        .toList();

    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 900 ? 4 : (width >= 560 ? 3 : 2);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final cardMainAxisExtent =
        (148.0 + ((textScale - 1.0).clamp(0.0, 1.5) * 48.0)).ceilToDouble();
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final isSearching = _query.isNotEmpty ||
        _searchController.text.isNotEmpty ||
        _searchFocusNode.hasFocus ||
        _selectedCategory != null ||
        hasKeyboard;

    return PopScope(
      canPop: !isSearching,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        bottomNavigationBar: const AdBannerWidget(),
        body: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            if (_searchFocusNode.hasFocus) {
              _searchFocusNode.unfocus();
            }
          },
          child: CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
          SliverHeroHeader(
            title: loc.appName,
            leading: ThemeToggleIcon(
              color: Colors.white,
              background: Colors.white.withValues(alpha: 0.16),
            ),
            actions: [
              HeroAction(
                icon: Icons.history_rounded,
                tooltip: loc.historyTitle,
                onPressed: () => context.push('/history'),
              ),
              HeroAction(
                icon: Icons.settings_outlined,
                tooltip: loc.settingsTitle,
                onPressed: () => context.push('/settings'),
              ),
            ],
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    onChanged: (v) =>
                        setState(() => _query = v.trim().toLowerCase()),
                    onTapOutside: (_) {
                      if (_searchFocusNode.hasFocus) {
                        _searchFocusNode.unfocus();
                      }
                    },
                    decoration: InputDecoration(
                      hintText: loc.homeSearchHint,
                      prefixIcon: Icon(
                        Icons.search_rounded,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      suffixIcon: (_query.isNotEmpty ||
                              _searchController.text.isNotEmpty)
                          ? IconButton(
                              icon: const Icon(Icons.close_rounded, size: 20),
                              tooltip: 'Clear search',
                              onPressed: _clearSearch,
                            )
                          : null,
                      filled: true,
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _PrivacyBadge(),
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      children: [
                        FilterChip(
                          label: Text('All (${kPfTools.length})'),
                          selected: _selectedCategory == null,
                          onSelected: (_) {
                            PfHaptics.tap();
                            setState(() => _selectedCategory = null);
                          },
                          showCheckmark: false,
                          backgroundColor: Colors.transparent,
                          selectedColor: PfColors.primaryLight.withValues(alpha: 0.18),
                          side: BorderSide(
                            color: _selectedCategory == null
                                ? (Theme.of(context).brightness == Brightness.dark
                                    ? PfColors.primaryDark
                                    : PfColors.primaryLight)
                                : Theme.of(context).dividerColor.withValues(alpha: 0.25),
                            width: 1.2,
                          ),
                          labelStyle: TextStyle(
                            fontSize: 12.5,
                            fontWeight: _selectedCategory == null
                                ? FontWeight.w700
                                : FontWeight.w500,
                            color: _selectedCategory == null
                                ? (Theme.of(context).brightness == Brightness.dark
                                    ? PfColors.primaryDark
                                    : PfColors.primaryLight)
                                : null,
                          ),
                        ),
                        for (final c in PfCategory.values
                            .where((c) => kPfTools.any((t) => t.category == c))) ...[
                          const SizedBox(width: 8),
                          FilterChip(
                            avatar: Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: c.color,
                                shape: BoxShape.circle,
                              ),
                            ),
                            label: Text(
                              '${categoryLabel(loc, c)} (${kPfTools.where((t) => t.category == c).length})',
                            ),
                            selected: _selectedCategory == c,
                            onSelected: (_) {
                              PfHaptics.tap();
                              setState(() =>
                                  _selectedCategory = _selectedCategory == c ? null : c);
                            },
                            showCheckmark: false,
                            backgroundColor: Colors.transparent,
                            selectedColor: c.color.withValues(alpha: 0.16),
                            side: BorderSide(
                              color: _selectedCategory == c
                                  ? c.color
                                  : Theme.of(context).dividerColor.withValues(alpha: 0.25),
                              width: 1.2,
                            ),
                            labelStyle: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _selectedCategory == c
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: _selectedCategory == c ? c.color : null,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_query.isEmpty && pinnedTools.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: (Theme.of(context).brightness == Brightness.dark
                                ? PfColors.primaryDark
                                : PfColors.primaryLight)
                            .withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Icon(
                        Icons.bolt_rounded,
                        size: 15,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? PfColors.primaryDark
                            : PfColors.primaryLight,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Quick Access',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Long-press to pin',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.end,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: Theme.of(context).colorScheme.onSurfaceVariant,
                              fontSize: 11,
                            ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  mainAxisExtent: cardMainAxisExtent,
                ),
                itemCount: pinnedTools.length,
                itemBuilder: (context, i) {
                  final tool = pinnedTools[i];
                  return ToolCard(
                    tool: tool,
                    isPinned: true,
                    onTap: () => context.push(tool.route),
                    onTogglePin: () => _togglePin(tool.id),
                  );
                },
              ),
            ),
          ],
          for (final category in categories) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 10),
                child: Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration:
                          BoxDecoration(color: category.color, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      categoryLabel(loc, category),
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                          ),
                    ),
                  ],
                ),
              ),
            ),
            () {
              final categoryTools =
                  tools.where((t) => t.category == category).toList(growable: false);
              return SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: crossAxisCount,
                    mainAxisSpacing: 12,
                    crossAxisSpacing: 12,
                    mainAxisExtent: cardMainAxisExtent,
                  ),
                  itemCount: categoryTools.length,
                  itemBuilder: (context, i) {
                    final tool = categoryTools[i];
                    return ToolCard(
                      tool: tool,
                      isPinned: _pinnedToolIds.contains(tool.id),
                      onTap: () => context.push(tool.route),
                      onTogglePin: () => _togglePin(tool.id),
                    );
                  },
                ),
              );
            }(),
            if (_query.isEmpty &&
                _selectedCategory == null &&
                category == PfCategory.pdf)
              const SliverToBoxAdapter(child: AdNativeCard()),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 40)),
        ],
      ),
    ),
  ),
);
  }
}

class _PrivacyBadge extends StatelessWidget {
  const _PrivacyBadge();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: isDark
              ? [
                  const Color(0xFF142028),
                  const Color(0xFF10161D),
                ]
              : [
                  const Color(0xFFE6FFFA),
                  const Color(0xFFF0FDF4),
                ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isDark
              ? PfColors.primaryDark.withValues(alpha: 0.25)
              : PfColors.primaryLight.withValues(alpha: 0.28),
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: PfColors.primaryLight.withValues(alpha: isDark ? 0.08 : 0.06),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: isDark
                  ? PfColors.primaryDark.withValues(alpha: 0.18)
                  : PfColors.primaryLight.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(
              Icons.verified_user_rounded,
              size: 16,
              color: isDark ? PfColors.primaryDark : PfColors.primaryLight,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              loc.privacyBadge,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.1,
                color: isDark ? const Color(0xFFE2E8F0) : const Color(0xFF0F172A),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

String categoryLabel(AppLocalizations loc, PfCategory category) => switch (category) {
      PfCategory.pdf => loc.categoryPdf,
      PfCategory.image => loc.categoryImage,
      PfCategory.zip => loc.categoryZip,
      PfCategory.ocr => loc.categoryOcr,
      PfCategory.sign => loc.categorySign,
      PfCategory.vault => loc.categoryVault,
    };

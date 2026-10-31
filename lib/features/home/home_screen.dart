import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/theme.dart';
import '../../core/tools.dart';
import '../../l10n/generated/app_localizations.dart';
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
  List<String> _pinnedToolIds = const [
    'pdf_merge',
    'pdf_compress',
    'pdf_split',
    'images_to_pdf',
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
    final tools = kPfTools
        .where((t) =>
            _query.isEmpty ||
            t.title.toLowerCase().contains(_query) ||
            t.subtitle.toLowerCase().contains(_query))
        .toList();

    final pinnedTools = kPfTools
        .where((t) => _pinnedToolIds.contains(t.id))
        .toList();

    final categories = PfCategory.values
        .where((c) => tools.any((t) => t.category == c))
        .toList();

    final width = MediaQuery.sizeOf(context).width;
    final crossAxisCount = width >= 900 ? 4 : (width >= 560 ? 3 : 2);
    final hasKeyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    final isSearching = _query.isNotEmpty ||
        _searchController.text.isNotEmpty ||
        _searchFocusNode.hasFocus ||
        hasKeyboard;

    return PopScope(
      canPop: !isSearching,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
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
                icon: Icons.workspace_premium_rounded,
                tooltip: 'PureFile Pro',
                onPressed: () => context.push('/pro'),
              ),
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
                  // iOS-search-flavored field: filled capsule, leading glass
                  // icon, no borders until focus.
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
                      prefixIcon: Icon(Icons.search_rounded,
                          color: Theme.of(context)
                              .colorScheme
                              .onSurfaceVariant),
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
                    const Icon(Icons.star_rounded, size: 20, color: Colors.amber),
                    const SizedBox(width: 8),
                    Text(
                      'Quick Access',
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                          ),
                    ),
                    const Spacer(),
                    Text(
                      'Long-press to pin',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                            fontSize: 11,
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
                  childAspectRatio: 1.3,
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
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 12,
                  childAspectRatio: 1.3,
                ),
                itemCount: tools.where((t) => t.category == category).length,
                itemBuilder: (context, i) {
                  final tool =
                      tools.where((t) => t.category == category).elementAt(i);
                  return ToolCard(
                    tool: tool,
                    isPinned: _pinnedToolIds.contains(tool.id),
                    onTap: () => context.push(tool.route),
                    onTogglePin: () => _togglePin(tool.id),
                  );
                },
              ),
            ),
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
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        gradient: PfColors.heroGradient,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color: PfColors.primaryLight.withValues(alpha: 0.25),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.verified_user_rounded, size: 18, color: Colors.white),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              loc.privacyBadge,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.1,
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
      PfCategory.scan => loc.categoryScan,
      PfCategory.ocr => loc.categoryOcr,
      PfCategory.sign => loc.categorySign,
      PfCategory.vault => loc.categoryVault,
    };

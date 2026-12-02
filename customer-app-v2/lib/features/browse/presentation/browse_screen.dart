import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/responsive.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_bar.dart';
import '../../../core/widgets/app_chip.dart';
import '../../../core/widgets/cart_strips.dart';
import '../../../core/widgets/search_bar.dart';
import '../../../core/widgets/skeletons.dart';
import '../../../core/widgets/states.dart';
import '../../../models/catalog_models.dart';
import '../../catalog/presentation/widgets/category_tile.dart';
import '../../catalog/presentation/widgets/product_card.dart';
import '../../catalog/presentation/quick_add.dart';
import '../../catalog/presentation/widgets/sort_sheet.dart';
import 'browse_filter_sheet.dart';
import 'browse_providers.dart';

const _sortLabels = {
  'featured': 'Featured',
  'price_asc': 'Price: Low to High',
  'price_desc': 'Price: High to Low',
  'newest': 'Newest',
  'rating': 'Top rated',
};

/// Active-filter badge for the toolbar button ("Filter" vs "Filter · 2").
String _filterLabel(BrowseFilter filter) {
  final count =
      (filter.brand != null ? 1 : 0) +
      (filter.minPrice != null || filter.maxPrice != null ? 1 : 0) +
      (filter.minDiscount != null ? 1 : 0) +
      (filter.featured == true ? 1 : 0);
  return count == 0 ? 'Filter' : 'Filter · $count';
}

/// S5 · Category / PLP (`/browse?category=`, tab 2):
/// - Without `?category=` (and when [showAllProducts] is false), shows the full
///   category directory so tapping the Category tab opens all categories.
/// - With `?category=` (or [showAllProducts] true, e.g. `/browse/all`), shows
///   pinned category chips → toolbar (count + Filter + Sort) → adaptive grid.
class BrowseScreen extends ConsumerStatefulWidget {
  const BrowseScreen({super.key, this.showAllProducts = false});

  final bool showAllProducts;

  @override
  ConsumerState<BrowseScreen> createState() => _BrowseScreenState();
}

class _BrowseScreenState extends ConsumerState<BrowseScreen> {
  late final ScrollController _scroll = ScrollController()
    ..addListener(_onScroll);

  /// Last `?category=` the filter was synced from. The URL is the source of
  /// truth: chips navigate, and route changes (deep link, back button) sync
  /// the filter post-frame.
  String? _lastRouteCategory;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    if (pos.pixels >= pos.maxScrollExtent - 200) {
      ref.read(browseItemsProvider.notifier).loadMore();
    }
  }

  Future<void> _openFilter() async {
    final filter = ref.read(browseFilterProvider);
    final total = ref.read(browseItemsProvider).total;
    // Await the brands so the sheet always opens with data (cached after
    // the first open); failures just mean "All brands".
    List<Brand> brands = const [];
    try {
      brands = await ref.read(browseBrandsProvider.future);
    } catch (_) {}
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => BrowseFilterSheet(
        initial: BrowseFilters(
          brand: filter.brand,
          minPrice: filter.minPrice,
          maxPrice: filter.maxPrice,
          minDiscount: filter.minDiscount,
          featured: filter.featured,
        ),
        brands: brands,
        resultCount: total,
        onApply: (f) => ref
            .read(browseFilterProvider.notifier)
            .applyFilters(
              featured: f.featured,
              minDiscount: f.minDiscount,
              brand: f.brand,
              minPrice: f.minPrice,
              maxPrice: f.maxPrice,
            ),
      ),
    );
  }

  Future<void> _openSort() async {
    final selected = ref.read(browseFilterProvider).sortId;
    await showModalBottomSheet<void>(
      context: context,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => SortSheet(
        options: const [
          SortOption(id: 'featured', label: 'Featured'),
          SortOption(id: 'price_asc', label: 'Price: Low to High'),
          SortOption(id: 'price_desc', label: 'Price: High to Low'),
          SortOption(id: 'newest', label: 'Newest'),
          SortOption(id: 'rating', label: 'Top rated'),
        ],
        selectedId: selected,
        onSelect: (id) => ref.read(browseFilterProvider.notifier).setSort(id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rawCategory = GoRouterState.of(
      context,
    ).uri.queryParameters['category'];
    final routeCategory = (rawCategory == null || rawCategory.isEmpty)
        ? null
        : rawCategory;
    if (routeCategory != _lastRouteCategory) {
      _lastRouteCategory = routeCategory;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(browseFilterProvider.notifier).syncFromRoute(routeCategory);
        }
      });
    }

    final filter = ref.watch(browseFilterProvider);
    final items = ref.watch(browseItemsProvider);
    final categories = ref.watch(browseCategoriesProvider);
    final showCategoriesList = routeCategory == null && !widget.showAllProducts;

    return Scaffold(
      appBar: EasyGetAppBar(
        title: showCategoriesList ? 'Categories' : 'Category',
        showBack: widget.showAllProducts,
        bottom: AppSearchBar(onMic: () => context.go('/search?listen=1')),
      ),
      body: Stack(
        children: [
          if (showCategoriesList)
            _AllCategoriesBody(categories: categories)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ChipsRow(
                  categories: categories.value ?? const [],
                  selected: filter.category,
                  onSelect: (slug) => context.go(
                    slug == null
                        ? (widget.showAllProducts ? '/browse/all' : '/browse')
                        : '/browse?category=$slug',
                  ),
                ),
                _Toolbar(
                  total: items.total,
                  totalKnown: items.totalKnown,
                  loadedCount: items.items.length,
                  filterLabel: _filterLabel(filter),
                  sortLabel: _sortLabels[filter.sortId] ?? 'Featured',
                  onFilter: _openFilter,
                  onSort: _openSort,
                ),
                Expanded(
                  child: _Grid(
                    items: items,
                    controller: _scroll,
                    onClearFilters: () {
                      ref.read(browseFilterProvider.notifier).clearFilters();
                      context.go(
                        widget.showAllProducts ? '/browse/all' : '/browse',
                      );
                    },
                  ),
                ),
              ],
            ),
          Positioned(
            right: AppSpace.lg,
            bottom: MediaQuery.paddingOf(context).bottom + AppSpace.sm,
            child: const CartFloatingButton(),
          ),
        ],
      ),
    );
  }
}

/// Pinned category chips (All + parent hubs). A child PLP highlights its
/// parent hub rather than adding a chip for every leaf.
class _ChipsRow extends StatelessWidget {
  const _ChipsRow({
    required this.categories,
    required this.selected,
    required this.onSelect,
  });

  final List<Category> categories;
  final String? selected;
  final ValueChanged<String?> onSelect;

  String? _selectedParentSlug() {
    if (selected == null) return null;
    Category? match;
    for (final category in categories) {
      if (category.slug == selected) {
        match = category;
        break;
      }
    }
    if (match == null) return null;
    if (match.parent == null) return match.slug;
    for (final category in categories) {
      if (category.id == match.parent) return category.slug;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final parents = categories
        .where((category) => category.parent == null)
        .toList();
    final selectedParent = _selectedParentSlug();
    return SizedBox(
      height: 56,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: 6,
        ),
        children: [
          AppChip(
            label: 'All',
            selected: selected == null,
            onTap: () => onSelect(null),
          ),
          for (final category in parents) ...[
            const SizedBox(width: AppSpace.sm),
            AppChip(
              label: category.name,
              selected: selectedParent == category.slug,
              onTap: () => onSelect(category.slug),
            ),
          ],
        ],
      ),
    );
  }
}

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.total,
    required this.totalKnown,
    required this.loadedCount,
    required this.filterLabel,
    required this.sortLabel,
    required this.onFilter,
    required this.onSort,
  });

  final int total;
  final bool totalKnown;
  final int loadedCount;
  final String filterLabel;
  final String sortLabel;
  final VoidCallback onFilter;
  final VoidCallback onSort;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: Row(
        children: [
          Flexible(
            child: Text(
              totalKnown ? '$total items' : '$loadedCount items',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.tabularNumber(scheme.onSurfaceVariant),
            ),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: onFilter,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
            ),
            icon: const Icon(AppIcons.filter, size: 18),
            label: Text(filterLabel),
          ),
          Flexible(
            flex: 2,
            child: TextButton.icon(
              onPressed: onSort,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: AppSpace.sm),
              ),
              icon: const Icon(AppIcons.dropdown, size: 18),
              label: Text(
                'Sort: $sortLabel',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Two-pane category directory: parent hubs on a left rail, the selected
/// hub's children as cards on the right. Every leaf opens the descendant-
/// inclusive PLP at `/browse?category=<slug>`; the hub header can open the
/// parent PLP (products from the whole subtree).
class _AllCategoriesBody extends ConsumerStatefulWidget {
  const _AllCategoriesBody({required this.categories});

  final AsyncValue<List<Category>> categories;

  @override
  ConsumerState<_AllCategoriesBody> createState() => _AllCategoriesBodyState();
}

class _AllCategoriesBodyState extends ConsumerState<_AllCategoriesBody> {
  int? _selectedParentId;

  Future<void> _refresh() async {
    ref.invalidate(browseCategoriesProvider);
    await ref.read(browseCategoriesProvider.future);
  }

  @override
  Widget build(BuildContext context) {
    return widget.categories.when(
      loading: () => const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: Padding(
          padding: EdgeInsets.all(AppSpace.lg),
          child: SkeletonGrid(count: 6),
        ),
      ),
      error: (_, _) => ErrorState(
        body: 'We could not load categories.',
        onRetry: () => ref.invalidate(browseCategoriesProvider),
      ),
      data: (cats) {
        if (cats.isEmpty) {
          return const EmptyState(
            title: 'No categories yet',
            body: 'Check back soon for fresh picks.',
          );
        }
        final parents = cats
            .where((category) => category.parent == null)
            .toList();
        final loadedIds = {for (final category in cats) category.id};
        // Orphans (parent not in the payload) stay reachable as hubs instead
        // of vanishing from the directory.
        for (final category in cats) {
          final parent = category.parent;
          if (parent != null && !loadedIds.contains(parent)) {
            parents.add(category);
          }
        }
        if (parents.isEmpty) parents.addAll(cats);
        final children = <int, List<Category>>{};
        for (final category in cats) {
          final parent = category.parent;
          if (parent != null) {
            children.putIfAbsent(parent, () => []).add(category);
          }
        }

        var selected = parents.first;
        for (final parent in parents) {
          if (parent.id == _selectedParentId) {
            selected = parent;
            break;
          }
        }
        final selectedChildren = children[selected.id] ?? const <Category>[];

        return LayoutBuilder(
          builder: (context, constraints) {
            final railWidth = constraints.maxWidth < 380 ? 104.0 : 128.0;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: railWidth,
                  child: _ParentRail(
                    parents: parents,
                    selectedId: selected.id,
                    onSelect: (parent) =>
                        setState(() => _selectedParentId = parent.id),
                  ),
                ),
                Expanded(
                  child: _ChildrenPane(
                    parent: selected,
                    children: selectedChildren,
                    onRefresh: _refresh,
                    onOpenParent: () =>
                        context.go('/browse?category=${selected.slug}'),
                    onOpenChild: (child) =>
                        context.go('/browse?category=${child.slug}'),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}

class _ParentRail extends StatelessWidget {
  const _ParentRail({
    required this.parents,
    required this.selectedId,
    required this.onSelect,
  });

  final List<Category> parents;
  final int selectedId;
  final ValueChanged<Category> onSelect;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return ColoredBox(
      color: colors.sunken,
      child: ListView.builder(
        padding: EdgeInsets.fromLTRB(
          AppSpace.sm,
          AppSpace.sm,
          AppSpace.sm,
          AppResponsive.bottomNavClearance(context),
        ),
        itemCount: parents.length,
        itemBuilder: (context, i) {
          final parent = parents[i];
          final selected = parent.id == selectedId;
          return Padding(
            padding: const EdgeInsets.only(bottom: AppSpace.xs),
            child: InkWell(
              key: Key('category-rail-${parent.slug}'),
              borderRadius: BorderRadius.circular(AppRadii.card),
              onTap: () => onSelect(parent),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpace.sm,
                  vertical: AppSpace.sm,
                ),
                decoration: BoxDecoration(
                  color: selected ? scheme.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(AppRadii.card),
                ),
                child: Column(
                  children: [
                    CategoryTile(
                      category: parent,
                      size: 44,
                      showLabel: false,
                      onTap: () => onSelect(parent),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      parent.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style:
                          AppTypography.caption(
                            selected
                                ? scheme.onSurface
                                : scheme.onSurfaceVariant,
                          ).copyWith(
                            fontWeight: selected
                                ? FontWeight.w700
                                : FontWeight.w500,
                          ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ChildrenPane extends StatelessWidget {
  const _ChildrenPane({
    required this.parent,
    required this.children,
    required this.onRefresh,
    required this.onOpenParent,
    required this.onOpenChild,
  });

  final Category parent;
  final List<Category> children;
  final Future<void> Function() onRefresh;
  final VoidCallback onOpenParent;
  final ValueChanged<Category> onOpenChild;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomPad = AppResponsive.bottomNavClearance(context);
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final maxW = constraints.maxWidth;
          final hPad = AppResponsive.pagePadding(maxW);
          final cols = AppResponsive.columns(
            maxW - hPad * 2,
            minCardWidth: 150,
            max: 3,
          );
          return CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpace.md,
                  hPad,
                  AppSpace.sm,
                ),
                sliver: SliverToBoxAdapter(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              parent.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.screenTitle(
                                scheme.onSurface,
                              ),
                            ),
                            if (parent.productCount > 0)
                              Text(
                                '${parent.productCount} items',
                                style: AppTypography.tabularNumber(
                                  scheme.onSurfaceVariant,
                                ),
                              ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: onOpenParent,
                        child: const Text('View all'),
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  hPad,
                  AppSpace.sm,
                  hPad,
                  bottomPad,
                ),
                sliver: SliverGrid(
                  key: const Key('browse-category-grid'),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: AppSpace.md,
                    crossAxisSpacing: AppSpace.md,
                    childAspectRatio: 1.45,
                  ),
                  delegate: SliverChildBuilderDelegate((context, i) {
                    if (children.isEmpty) {
                      return CategoryGridCard(
                        category: parent,
                        onTap: onOpenParent,
                      );
                    }
                    final child = children[i];
                    return CategoryGridCard(
                      category: child,
                      onTap: () => onOpenChild(child),
                    );
                  }, childCount: children.isEmpty ? 1 : children.length),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Grid extends ConsumerWidget {
  const _Grid({
    required this.items,
    required this.controller,
    required this.onClearFilters,
  });

  final BrowseItemsState items;
  final ScrollController controller;
  final VoidCallback onClearFilters;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.loading) {
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: Padding(
          padding: EdgeInsets.all(AppSpace.lg),
          child: SkeletonGrid(count: 4),
        ),
      );
    }
    if (items.error != null) {
      return ErrorState(
        body: 'We could not load products.',
        onRetry: () => ref.read(browseItemsProvider.notifier).refresh(),
      );
    }
    if (items.items.isEmpty) {
      return EmptyState(
        title: 'No products here',
        body: 'Try a different category or clear your filters.',
        actionLabel: 'Clear filters',
        onAction: onClearFilters,
      );
    }

    final textScale = AppResponsive.textScale(context);
    final bottomPad = AppResponsive.bottomNavClearance(context);
    return Column(
      children: [
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => ref.read(browseItemsProvider.notifier).refresh(),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final maxW = constraints.maxWidth;
                final hPad = AppResponsive.pagePadding(maxW);
                final cols = AppResponsive.columns(maxW);
                final width = AppResponsive.gridItemWidth(
                  maxW,
                  columns: cols,
                  horizontalPadding: hPad,
                );
                return GridView.builder(
                  controller: controller,
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    AppSpace.sm,
                    hPad,
                    bottomPad,
                  ),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: cols,
                    mainAxisSpacing: AppSpace.md,
                    crossAxisSpacing: AppSpace.md,
                    childAspectRatio: ProductCard.gridAspect(
                      width,
                      textScale: textScale,
                    ),
                  ),
                  itemCount: items.items.length,
                  itemBuilder: (_, i) {
                    final product = items.items[i];
                    return ProductCard(
                      product: product,
                      density: ProductDensity.grid,
                      width: width,
                      onTap: () => context.push('/product/${product.slug}'),
                      onQuickAdd: () => quickAddFromCard(context, product),
                    );
                  },
                );
              },
            ),
          ),
        ),
        // Full-width centered loading footer (never a left-column tile).
        if (items.loadingMore)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
            child: Center(
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
      ],
    );
  }
}

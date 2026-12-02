import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/responsive.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_bar.dart';
import '../../../core/widgets/cart_strips.dart';
import '../../../core/widgets/rewards_placeholder.dart';
import '../../../core/widgets/search_bar.dart';
import '../../../core/widgets/section_header.dart';
import '../../delivery/presentation/delivery_eta.dart';
import '../../engagement/presentation/notifications_providers.dart';
import '../../../core/widgets/skeletons.dart';
import '../../../core/widgets/states.dart';
import '../../../models/catalog_models.dart';
import '../../../models/storefront_models.dart';
import '../../catalog/presentation/widgets/category_tile.dart';
import '../../catalog/presentation/widgets/product_card.dart';
import '../../catalog/presentation/quick_add.dart';
import 'home_providers.dart';

/// S4 · Home (`/home`, tab 1): offer ticker → banner carousel → category
/// grid → product rails → story block. Server-driven sections render from a
/// single `GET /storefront/platform/`; the category grid reads `categories()`.
/// Skeleton → populated / empty / error(+retry); pull-to-refresh re-fires all.
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  bool _headerVisible = true;

  Future<void> _refresh() async {
    ref
      ..invalidate(homeStorefrontProvider)
      ..invalidate(homeCategoriesProvider);
    await ref.read(homeStorefrontProvider.future);
    await ref.read(homeCategoriesProvider.future);
  }

  void _setHeaderVisible(bool value) {
    if (_headerVisible == value) return;
    setState(() => _headerVisible = value);
  }

  bool _onScrollNotification(ScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;

    if (notification is UserScrollNotification) {
      if (notification.direction == ScrollDirection.reverse &&
          notification.metrics.pixels > 16) {
        _setHeaderVisible(false);
      } else if (notification.direction == ScrollDirection.forward) {
        _setHeaderVisible(true);
      }
    } else if (notification is ScrollUpdateNotification &&
        notification.metrics.pixels <= 0) {
      _setHeaderVisible(true);
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final storefront = ref.watch(homeStorefrontProvider);
    final categories = ref.watch(homeCategoriesProvider);
    final scheme = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final topInset = MediaQuery.paddingOf(context).top;

    final appBar = EasyGetAppBar(
      addressRow: const _HomeAddressRow(),
      actions: [
        const _BellAction(),
        IconButton(
          key: const Key('home-account'),
          onPressed: () => context.push('/account'),
          icon: const Icon(AppIcons.account),
          tooltip: 'Account',
        ),
      ],
      bottom: _HomeSearchRow(
        onMic: () => context.go('/search?listen=1'),
      ),
    );

    return Scaffold(
      body: NotificationListener<ScrollNotification>(
        onNotification: _onScrollNotification,
        child: Column(
          children: [
            Container(
              height: topInset,
              color: scheme.surfaceContainerLowest.withValues(alpha: 0.92),
            ),
            ClipRect(
              child: AnimatedAlign(
                duration: reduceMotion ? Duration.zero : AppMotion.base,
                curve: AppMotion.curve,
                alignment: Alignment.bottomCenter,
                heightFactor: _headerVisible ? 1.0 : 0.0,
                child: AnimatedOpacity(
                  duration: reduceMotion ? Duration.zero : AppMotion.micro,
                  opacity: _headerVisible ? 1.0 : 0.0,
                  child: SizedBox(
                    height: appBar.preferredSize.height,
                    child: MediaQuery.removePadding(
                      context: context,
                      removeTop: true,
                      child: appBar,
                    ),
                  ),
                ),
              ),
            ),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                child: _Body(
                  storefront: storefront,
                  categories: categories,
                  onRefresh: _refresh,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Measured home search row: the search field takes ~225dp and a small
/// promotional banner occupies the remaining ~90dp. The banner is a visual
/// placeholder only — no reward, balance or invented offer is advertised.
class _HomeSearchRow extends StatelessWidget implements PreferredSizeWidget {
  const _HomeSearchRow({required this.onMic});

  final VoidCallback onMic;

  @override
  Size get preferredSize => const Size.fromHeight(64);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg, AppSpace.sm, AppSpace.lg, AppSpace.sm),
      child: Row(
        children: [
          Expanded(child: AppSearchBar(onMic: onMic)),
          const SizedBox(width: AppSpace.sm),
          SizedBox(
            width: 72,
            height: 48,
            child: Semantics(
              enabled: false,
              label: 'Fresh deals banner',
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    color: colors.primaryTint,
                    borderRadius: BorderRadius.circular(AppRadii.button),
                    border: Border.all(color: colors.glassBorder),
                  ),
                  child: Center(
                    child: Text(
                      'Fresh\ndeals',
                      textAlign: TextAlign.center,
                      style: AppTypography.label(scheme.primary, size: 11),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Bell with the unread-count badge → notifications inbox.
class _BellAction extends ConsumerWidget {
  const _BellAction();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread =
        ref.watch(unreadCountProvider).value ?? 0;
    final icon = IconButton(
      key: const Key('home-notifications'),
      onPressed: () => context.push('/notifications'),
      icon: const Icon(AppIcons.notification),
      tooltip: 'Notifications',
    );
    if (unread <= 0) return icon;
    return Badge(
      key: const Key('notif-badge'),
      label: Text(unread > 99 ? '99+' : '$unread'),
      backgroundColor: Theme.of(context).freshColors.marigold,
      child: icon,
    );
  }
}

/// Home-tab delivery address row (chevron → address sheet in S13).
/// Delivery address row: the shopper's own default address (label · city),
/// or a "Set location" prompt when none exists. Taps open /addresses —
/// nothing here is hardcoded.
class _HomeAddressRow extends ConsumerWidget {
  const _HomeAddressRow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final address = ref.watch(deliveryAddressProvider).value;
    final line = address == null
        ? 'Set location'
        : '${address.label} · ${address.city}';
    return InkWell(
      borderRadius: BorderRadius.circular(AppRadii.pill),
      onTap: () => context.push('/addresses'),
      child: Row(
        key: const Key('home-address-row'),
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(AppIcons.location, size: 20, color: scheme.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Measured from the real app: ETA on its own line above the
                // address, both left-aligned under the status bar.
                const KeyedSubtree(
                  key: Key('home-eta-pill'),
                  child: DeliveryEtaPill(flat: true),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(line,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.bodyMedium(scheme.onSurface)),
                    ),
                    Icon(AppIcons.dropdown,
                        size: 18, color: scheme.onSurfaceVariant),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Body extends StatelessWidget {
  const _Body({
    required this.storefront,
    required this.categories,
    required this.onRefresh,
  });

  final AsyncValue<StorefrontRender> storefront;
  final AsyncValue<List<Category>> categories;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (storefront.isLoading || categories.isLoading) {
      return const _HomeSkeleton();
    }
    if (storefront.hasError || categories.hasError) {
      return ErrorState(
        body: 'We could not load the store.',
        onRetry: () => onRefresh(),
      );
    }

    final render = storefront.value!;
    final cats = categories.value!;
    if (render.sections.isEmpty && cats.isEmpty) {
      return const EmptyState(
        title: 'Nothing here yet',
        body: 'Check back soon for fresh picks.',
      );
    }

    return _HomeContent(render: render, categories: cats, onRefresh: onRefresh);
  }
}

/// Section-kind inference: the live backend ships sections with an empty
/// `type`, so the renderer reads the CONTENT (product/category slugs,
/// images, titles) instead of trusting the label. Unknown shapes render as
/// a promo strip rather than vanishing.
String sectionKind(StorefrontSection section) {
  final declared = section.type.trim().toUpperCase();
  if (declared == 'HERO' ||
      declared == 'BANNER' ||
      declared == 'PRODUCT_ROW' ||
      declared == 'CATEGORY_GRID' ||
      declared == 'RICH_TEXT' ||
      declared == 'IMAGE_GALLERY') {
    return declared;
  }
  final items = section.items;
  if (items.any((i) => (i.productSlug ?? '').isNotEmpty)) {
    return 'PRODUCT_ROW';
  }
  if (items.any((i) => (i.categorySlug ?? '').isNotEmpty)) {
    return 'CATEGORY_GRID';
  }
  // Image-led sections are banners even when the backend omits a type;
  // checking the image first keeps titled promos out of Home.
  if (items.any((i) => (i.image ?? '').isNotEmpty)) return 'BANNER';
  if ((section.image ?? '').isNotEmpty) return 'BANNER';
  if ((section.title ?? '').isNotEmpty ||
      (section.subtitle ?? '').isNotEmpty) {
    return 'PROMO';
  }
  return 'SKIP';
}

class _HomeContent extends StatelessWidget {
  const _HomeContent({
    required this.render,
    required this.categories,
    required this.onRefresh,
  });

  final StorefrontRender render;
  final List<Category> categories;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    // Storefront BANNER/HERO sections are intentionally omitted: Home starts
    // with real catalogue and category content instead of promo carousels.
    const hiddenKinds = {'HERO', 'BANNER', 'IMAGE_GALLERY'};
    final sections = render.sections
        .where((s) => !hiddenKinds.contains(sectionKind(s)))
        .toList(growable: false);
    final hasProductRows =
        sections.any((s) => sectionKind(s) == 'PRODUCT_ROW');
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: onRefresh,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (render.ticker != null && render.ticker!.items.isNotEmpty)
                  _TickerLine(text: render.ticker!.items.first),
                for (final entry in sections.asMap().entries) ...[
                  if (entry.key > 0)
                    const SizedBox(height: AppSpace.md),
                  _SectionBody(section: entry.value),
                ],
                if (categories.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                        AppSpace.lg, AppSpace.lg, AppSpace.lg, AppSpace.sm),
                    child: SectionHeader(
                      title: 'Shop by category',
                      onSeeAll: () => context.push('/browse/all'),
                    ),
                  ),
                  _CategoryGrid(categories: categories),
                ],
                // Visual-only Engagement tiles from the real app. EasyGet has
                // no reward endpoints, so they are disabled and labelled Soon.
                const RewardsPlaceholder(),
                // The storefront carries no product rows on this backend: fall
                // back to catalog rails so Home always shows products.
                if (!hasProductRows) ...[
                  _FallbackRail(
                    title: 'Hot sales',
                    provider: hotSalesProvider,
                  ),
                  _FallbackRail(
                    title: 'Top rated',
                    provider: topRatedProvider,
                  ),
                  _FallbackRail(
                    title: 'New arrivals',
                    provider: newArrivalsProvider,
                  ),
                ],
                const _AllProducts(),
                SizedBox(height: AppResponsive.bottomNavClearance(context)),
              ],
            ),
          ),
        ),
        Positioned(
          left: AppSpace.sm,
          right: AppSpace.lg,
          bottom: MediaQuery.paddingOf(context).bottom + AppSpace.sm,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              const Expanded(child: CartFreeDeliveryStrip()),
              const SizedBox(width: AppSpace.sm),
              const CartFloatingButton(),
            ],
          ),
        ),
      ],
    );
  }
}

/// Dispatches one section to its renderer. CATEGORY_GRID sections defer to
/// the API-driven category track above (never duplicated).
class _SectionBody extends StatelessWidget {
  const _SectionBody({required this.section});

  final StorefrontSection section;

  @override
  Widget build(BuildContext context) {
    switch (sectionKind(section)) {
      case 'PRODUCT_ROW':
        return _ProductRail(section: section);
      case 'RICH_TEXT':
        return _StoryBlock(section: section);
      case 'PROMO':
        return _PromoStrip(section: section);
      case 'CATEGORY_GRID':
      case 'SKIP':
        return const SizedBox.shrink();
      default:
        return const SizedBox.shrink();
    }
  }
}

/// Title-led promo strip for typeless sale sections (e.g. DIWALI SALE).
class _PromoStrip extends StatelessWidget {
  const _PromoStrip({required this.section});

  final StorefrontSection section;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    String caption = section.subtitle ?? '';
    if (caption.isEmpty) {
      for (final item in section.items) {
        if ((item.caption ?? '').isNotEmpty) {
          caption = item.caption!;
          break;
        }
      }
    }
    return Container(
      margin: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.lg, AppSpace.lg, 0),
      padding: const EdgeInsets.all(AppSpace.xl),
      decoration: BoxDecoration(
        color: colors.primaryTint,
        borderRadius: BorderRadius.circular(AppRadii.card),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(section.title ?? '',
              style: AppTypography.sectionHeadline(scheme.onSurface)),
          if (caption.isNotEmpty) ...[
            const SizedBox(height: AppSpace.xs),
            Text(caption,
                style: AppTypography.label(colors.marigold, size: 14)),
          ],
        ],
      ),
    );
  }
}

/// Catalog-driven rail used only when the storefront has no product rows.
/// Loading → skeleton, error/empty → hidden (never an error wall on Home).
class _FallbackRail extends ConsumerWidget {
  const _FallbackRail({required this.title, required this.provider});

  final String title;
  final FutureProvider<CatalogPage> provider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = ref.watch(provider);
    return page.when(
      loading: () => const Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(
                AppSpace.lg, AppSpace.xl, AppSpace.lg, AppSpace.sm),
            child: SkeletonRail(count: 4),
          ),
        ],
      ),
      error: (_, _) => const SizedBox.shrink(),
      data: (rows) {
        if (rows.results.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                  AppSpace.lg, AppSpace.xl, AppSpace.lg, AppSpace.sm),
              child: SectionHeader(title: title),
            ),
            SizedBox(
              height: 216,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding:
                    const EdgeInsets.symmetric(horizontal: AppSpace.lg),
                itemCount: rows.results.length,
                separatorBuilder: (_, _) =>
                    const SizedBox(width: AppSpace.md),
                itemBuilder: (_, i) {
                  final product = rows.results[i];
                  return ProductCard(
                    product: product,
                    density: ProductDensity.rail,
                    width: 100,
                    onTap: () =>
                        context.push('/product/${product.slug}'),
                    onQuickAdd: () =>
                        quickAddFromCard(context, product),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

/// "All products" (Amazon-style): the whole catalog as a paged 2-col grid
/// with an explicit Show-more footer. Always rendered, rails or not.
class _AllProducts extends ConsumerWidget {
  const _AllProducts();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(allProductsProvider);
    final notifier = ref.read(allProductsProvider.notifier);
    final scheme = Theme.of(context).colorScheme;

    Widget footer() {
      if (state.loadingMore) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: AppSpace.lg),
          child: Center(
            child: SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        );
      }
      if (state.hasMore) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpace.lg, AppSpace.sm, AppSpace.lg, 0),
          child: SizedBox(
            height: 52,
            width: double.infinity,
            child: OutlinedButton(
              key: const Key('all-products-more'),
              onPressed: notifier.loadMore,
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                    color: Theme.of(context).freshColors.faint),
                shape: RoundedRectangleBorder(
                  borderRadius:
                      BorderRadius.circular(AppRadii.button),
                ),
              ),
              child: Text(
                'Show more · ${state.items.length} shown',
                style: AppTypography.label(scheme.primary, size: 14),
              ),
            ),
          ),
        );
      }
      if (state.items.length > AllProductsController.serverPageSize) {
        return Padding(
          padding: const EdgeInsets.only(top: AppSpace.md),
          child: Center(
            child: Text(
              'You have seen all ${state.items.length} products',
              style: AppTypography.caption(scheme.onSurfaceVariant),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    final textScale = AppResponsive.textScale(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(
              AppSpace.lg, AppSpace.xl, AppSpace.lg, AppSpace.sm),
          child: SectionHeader(title: 'All products'),
        ),
        if (state.loading)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: SkeletonGrid(count: 4),
          )
        else if (state.error != null)
          Padding(
            padding:
                const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: OutlinedButton(
              onPressed: notifier.refresh,
              child: const Text('Retry'),
            ),
          )
        else ...[
          LayoutBuilder(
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
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: EdgeInsets.symmetric(horizontal: hPad),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: AppSpace.md,
                  crossAxisSpacing: AppSpace.md,
                  childAspectRatio: ProductCard.gridAspect(
                    width,
                    textScale: textScale,
                  ),
                ),
                itemCount: state.items.length,
                itemBuilder: (_, i) {
                  final product = state.items[i];
                  return ProductCard(
                    product: product,
                    density: ProductDensity.grid,
                    width: width,
                    onTap: () =>
                        context.push('/product/${product.slug}'),
                    onQuickAdd: () =>
                        quickAddFromCard(context, product),
                  );
                },
              );
            },
          ),
          footer(),
        ],
      ],
    );
  }
}

class _HomeSkeleton extends StatelessWidget {
  const _HomeSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SingleChildScrollView(
      physics: NeverScrollableScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.all(AppSpace.lg),
            child: SkeletonLine(width: 220),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: AppSpace.lg),
            child: SkeletonLine(height: 120, radius: AppRadii.image),
          ),
          SizedBox(height: AppSpace.lg),
          SkeletonRail(count: 4),
        ],
      ),
    );
  }
}

/// Offer ticker: a single quiet line (no animation wars).
class _TickerLine extends StatelessWidget {
  const _TickerLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Container(
      key: const Key('home-ticker'),
      padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg, vertical: AppSpace.sm),
      child: Row(
        children: [
          Icon(AppIcons.offer, size: 16, color: colors.marigold),
          const SizedBox(width: AppSpace.sm),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.label(scheme.onSurface, size: 12),
            ),
          ),
        ],
      ),
    );
  }
}

/// "Shop by category": a strictly horizontal, non-wrapping track of image
/// tiles (first 8 + See all in the header, which pushes the Browse tab).
class _CategoryGrid extends StatelessWidget {
  const _CategoryGrid({required this.categories});

  final List<Category> categories;

  @override
  Widget build(BuildContext context) {
    final tiles = categories.take(8).toList();
    return SizedBox(
      key: const Key('home-category-track'),
      height: 108,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding:
            const EdgeInsets.symmetric(horizontal: AppSpace.lg),
        itemCount: tiles.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppSpace.md),
        itemBuilder: (_, i) => CategoryTile(
          category: tiles[i],
          size: 72,
          onTap: () =>
              context.go('/browse?category=${tiles[i].slug}'),
        ),
      ),
    );
  }
}

/// Product rail: horizontal 100dp cards from section items.
class _ProductRail extends StatelessWidget {
  const _ProductRail({required this.section});

  final StorefrontSection section;

  @override
  Widget build(BuildContext context) {
    final items = section.items
        .where((i) => (i.productSlug ?? '').isNotEmpty)
        .toList();
    if (items.isEmpty) return const SizedBox.shrink();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
              AppSpace.lg, AppSpace.xl, AppSpace.lg, AppSpace.sm),
          child: SectionHeader(title: section.title ?? 'For you'),
        ),
        SizedBox(
          height: 148 /
                  ProductCard.gridAspect(
                    148,
                    textScale: AppResponsive.textScale(context),
                  ) +
              4,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: AppSpace.lg),
            itemCount: items.length,
            separatorBuilder: (_, _) =>
                const SizedBox(width: AppSpace.md),
              itemBuilder: (_, i) {
                final item = items[i];
                final fallbackName = item.productSlug!
                    .split('-')
                    .where((w) => w.isNotEmpty)
                    .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
                    .join(' ');
                final product = CatalogProduct(
                  id: item.id,
                  name: (item.caption?.trim().isNotEmpty ?? false)
                      ? item.caption!.trim()
                      : fallbackName,
                  slug: item.productSlug!,
                  mrp: item.productPrice,
                  basePrice: item.productPrice,
                  primaryImage: item.image,
                );
                return ProductCard(
                  product: product,
                  density: ProductDensity.rail,
                  width: 148,
                  onTap: () =>
                      context.push('/product/${item.productSlug}'),
                  onQuickAdd: () =>
                      quickAddFromCard(context, product),
                );
              },
          ),
        ),
      ],
    );
  }
}

/// Story block: image + Fraunces line + body.
class _StoryBlock extends StatelessWidget {
  const _StoryBlock({required this.section});

  final StorefrontSection section;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
          AppSpace.lg, AppSpace.xl, AppSpace.lg, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if ((section.image ?? '').isNotEmpty)
            Container(
              height: 140,
              decoration: BoxDecoration(
                color: colors.sunken,
                borderRadius:
                    BorderRadius.circular(AppRadii.image),
              ),
              clipBehavior: Clip.antiAlias,
              child: CachedNetworkImage(
                imageUrl: section.image!,
                fit: BoxFit.cover,
                width: double.infinity,
                errorWidget: (_, _, _) => Icon(
                  AppIcons.imageBroken,
                  color: colors.faint,
                ),
              ),
            ),
          if (section.title != null) ...[
            const SizedBox(height: AppSpace.sm),
            Text(section.title!,
                style: AppTypography.sectionHeadline(scheme.onSurface)),
          ],
          if (section.subtitle != null) ...[
            const SizedBox(height: 4),
            Text(section.subtitle!,
                style: AppTypography.body(scheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}

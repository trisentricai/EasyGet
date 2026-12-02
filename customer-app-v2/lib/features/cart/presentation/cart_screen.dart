import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_icons.dart';
import '../../../core/theme/app_typography.dart';
import '../../../core/theme/responsive.dart';
import '../../../core/theme/tokens.dart';
import '../../../core/widgets/app_bar.dart';
import '../../../core/widgets/cart_strips.dart';
import '../../../core/widgets/fluid_sheet.dart';
import '../../../core/widgets/skeletons.dart';
import '../../../core/widgets/snackbar.dart';
import '../../../core/widgets/states.dart';
import '../../../models/cart_models.dart';
import '../../../models/catalog_models.dart';
import '../../catalog/presentation/widgets/product_card.dart';
import '../../catalog/presentation/widgets/qty_stepper.dart';
import '../../delivery/presentation/delivery_eta.dart';
import 'cart_controller.dart';

/// S8 · Cart (`/cart`, tab 4): ETA row → coupon row (validate sheet) → line
/// cards (stepper + remove w/ Undo) → server-truth bill → bottom CTA.
/// Owns its Scaffold (AppBar included), like Home.
class CartScreen extends ConsumerWidget {
  const CartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(cartControllerProvider);

    ref.listen(cartControllerProvider, (_, next) {
      final notice = next.mutationError;
      if (notice != null && notice.isNotEmpty) {
        showAppSnackbar(context, notice);
        ref.read(cartControllerProvider.notifier).clearNotice();
      }
    });

    return Scaffold(
      appBar: EasyGetAppBar(
        title: state.totalItems > 0
            ? 'Your cart (${state.totalItems})'
            : 'Your cart',
      ),
      body: _Body(state: state),
      bottomNavigationBar:
          state.loading || state.error != null || state.items.isEmpty
          ? null
          : _CheckoutBar(payable: state.payable),
    );
  }
}

class _Body extends ConsumerWidget {
  const _Body({required this.state});

  final CartViewState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (state.loading) {
      return const SingleChildScrollView(
        physics: NeverScrollableScrollPhysics(),
        child: Padding(
          padding: EdgeInsets.all(AppSpace.lg),
          child: Column(
            children: [
              SkeletonLine(),
              SizedBox(height: AppSpace.sm),
              SkeletonLine(),
              SizedBox(height: AppSpace.sm),
              SkeletonLine(width: 200),
            ],
          ),
        ),
      );
    }
    if (state.error != null) {
      return ErrorState(
        body: 'We could not load your cart.',
        onRetry: () => ref.read(cartControllerProvider.notifier).refresh(),
      );
    }
    if (state.items.isEmpty) {
      return EmptyState(
        title: 'Your cart is empty',
        body: 'Add something fresh to get started.',
        actionLabel: 'Explore categories',
        onAction: () => context.go('/browse'),
      );
    }

    return RefreshIndicator(
      onRefresh: () => ref.read(cartControllerProvider.notifier).refresh(),
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ResponsiveConstrained(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(
                  AppSpace.lg,
                  AppSpace.md,
                  AppSpace.lg,
                  0,
                ),
                child: DeliveryEtaPill(),
              ),
              _SavingsStrip(discount: state.discount),
              FreeDeliveryStrip(subtotal: state.subtotal),
              _CouponRow(state: state),
              for (final item in state.items)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpace.lg,
                    AppSpace.sm,
                    AppSpace.lg,
                    0,
                  ),
                  child: _LineCard(item: item),
                ),
              _BillBlock(state: state),
              const _TrustRows(),
              SizedBox(height: AppResponsive.bottomNavClearance(context)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Store promises, straight from the platform ticker (free delivery, returns,
/// COD) — real backend copy, never hardcoded marketing.
class _TrustRows extends ConsumerWidget {
  const _TrustRows();

  static const _icons = {
    'delivery': AppIcons.delivery,
    'return': AppIcons.back,
    'cash': AppIcons.wallet,
    'cod': AppIcons.wallet,
    'offer': AppIcons.offer,
    'price': AppIcons.offer,
  };

  IconData _iconFor(String text) {
    final lower = text.toLowerCase();
    for (final entry in _icons.entries) {
      if (lower.contains(entry.key)) return entry.value;
    }
    return AppIcons.check;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticker = ref.watch(cartTickerProvider).value ?? const [];
    if (ticker.isEmpty) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        0,
      ),
      child: Column(
        children: [
          for (final line in ticker.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: AppSpace.xs),
              child: Row(
                children: [
                  Icon(_iconFor(line), size: 18, color: scheme.primary),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Text(
                      line,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.body(scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Zepto-style savings banner. Only rendered for a server-validated coupon —
/// we never advertise a saving the order won't actually honour.
class _SavingsStrip extends StatelessWidget {
  const _SavingsStrip({required this.discount});

  final double discount;

  @override
  Widget build(BuildContext context) {
    if (discount <= 0) return const SizedBox.shrink();
    final colors = Theme.of(context).freshColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        0,
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpace.md,
          vertical: AppSpace.sm,
        ),
        decoration: BoxDecoration(
          color: colors.primaryTint,
          borderRadius: BorderRadius.circular(AppRadii.input),
        ),
        child: Row(
          children: [
            Icon(AppIcons.offer, size: 18, color: colors.success),
            const SizedBox(width: AppSpace.sm),
            Expanded(
              child: Text(
                'Yay! You saved ₹${_rupees(discount)} on this order',
                style: AppTypography.label(colors.success),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Coupon row: applied chip (code + discount + remove) or an Apply affordance.
class _CouponRow extends ConsumerWidget {
  const _CouponRow({required this.state});

  final CartViewState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;

    if (state.coupon != null) {
      final coupon = state.coupon!;
      return Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.md,
          AppSpace.lg,
          0,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpace.lg,
            vertical: AppSpace.sm,
          ),
          decoration: BoxDecoration(
            color: colors.primaryTint,
            borderRadius: BorderRadius.circular(AppRadii.input),
          ),
          child: Row(
            children: [
              Icon(AppIcons.offer, size: 18, color: scheme.primary),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  '${coupon.code} · −₹${_rupees(coupon.discount)}',
                  style: AppTypography.label(scheme.primary),
                ),
              ),
              InkWell(
                key: const Key('coupon-remove'),
                onTap: () =>
                    ref.read(cartControllerProvider.notifier).removeCoupon(),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpace.xs),
                  child: Icon(AppIcons.close, size: 18, color: scheme.primary),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.md,
        AppSpace.lg,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Apply coupons + payment offers & save more',
            style: AppTypography.label(colors.success, size: 12),
          ),
          const SizedBox(height: AppSpace.sm),
          InkWell(
            key: const Key('coupon-open'),
            onTap: () => _CouponSheet.show(context),
            borderRadius: BorderRadius.circular(AppRadii.input),
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpace.lg,
                vertical: AppSpace.md,
              ),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(AppRadii.input),
                border: Border.all(color: colors.faint),
              ),
              child: Row(
                children: [
                  Icon(AppIcons.offer, size: 20, color: scheme.primary),
                  const SizedBox(width: AppSpace.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Coupons & offers',
                            style:
                                AppTypography.bodyMedium(scheme.onSurface)),
                        const SizedBox(height: 2),
                        Text('Have a code? Apply it here',
                            style: AppTypography.caption(
                                scheme.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  Icon(AppIcons.forward,
                      size: 20, color: scheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Coupon bottom sheet: code field + Apply + inline backend errors.
class _CouponSheet extends ConsumerStatefulWidget {
  const _CouponSheet();

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      enableDrag: false,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppRadii.sheet),
        ),
      ),
      builder: (_) => const _CouponSheet(),
    );
  }

  @override
  ConsumerState<_CouponSheet> createState() => _CouponSheetState();
}

class _CouponSheetState extends ConsumerState<_CouponSheet> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    final couponError = ref.watch(cartControllerProvider).couponError;
    final applying = ref.watch(cartControllerProvider).applyingCoupon;

    return FluidSheet(
      header: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          AppSpace.xs,
          AppSpace.lg,
          AppSpace.sm,
        ),
        child: Text(
          'Coupons & offers',
          style: AppTypography.screenTitle(scheme.onSurface),
        ),
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpace.lg,
            AppSpace.sm,
            AppSpace.lg,
            AppSpace.lg + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 52,
                child: TextField(
                  key: const Key('coupon-field'),
                  controller: _code,
                  textCapitalization: TextCapitalization.characters,
                  onSubmitted: (_) => _apply(),
                  style: AppTypography.body(scheme.onSurface),
                  decoration: InputDecoration(
                    hintText: 'Have a code?',
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.lg,
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AppRadii.input),
                      borderSide: BorderSide(color: colors.faint),
                    ),
                  ),
                ),
              ),
              if (couponError != null) ...[
                const SizedBox(height: AppSpace.xs),
                Text(couponError, style: AppTypography.caption(scheme.error)),
              ],
              const SizedBox(height: AppSpace.md),
              // Visual-only Zepto affordance. EasyGet has no payment-offers
              // backend, so this is explicitly disabled rather than a fake tab.
              Semantics(
                enabled: false,
                label: 'Payment Offers — coming soon',
                child: IgnorePointer(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpace.md,
                      vertical: AppSpace.sm,
                    ),
                    decoration: BoxDecoration(
                      color: colors.sunken,
                      borderRadius: BorderRadius.circular(AppRadii.input),
                    ),
                    child: Row(
                      children: [
                        Icon(AppIcons.wallet,
                            size: 18, color: colors.faint),
                        const SizedBox(width: AppSpace.sm),
                        Expanded(
                          child: Text('Payment Offers',
                              style: AppTypography.body(scheme.onSurface)),
                        ),
                        Text('Soon',
                            style: AppTypography.caption(colors.faint)),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: AppSpace.md),
              SizedBox(
                height: 54,
                child: FilledButton(
                  key: const Key('coupon-apply'),
                  onPressed: applying ? null : _apply,
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.primary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(AppRadii.button),
                    ),
                  ),
                  child: applying
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Apply'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _apply() async {
    await ref.read(cartControllerProvider.notifier).applyCoupon(_code.text);
    if (!mounted) return;
    if (ref.read(cartControllerProvider).couponError == null) {
      Navigator.of(context).pop();
    }
  }
}

/// Line card: 76dp thumb, quick "name / unit / price" middle, stepper +
/// line total + danger remove. The product name, slug and photo come from
/// the variant's live product fields (null on older payloads → variant
/// fallbacks), so lines never render as a bare unit with a placeholder.
class _LineCard extends ConsumerWidget {
  const _LineCard({required this.item});

  final CartItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final title = (item.productName?.isNotEmpty ?? false)
        ? item.productName!
        : item.variantName;
    final unit = item.variantLabel.isNotEmpty && item.variantLabel != title
        ? item.variantLabel
        : null;
    return ProductCard(
      product: CatalogProduct(
        id: item.id,
        name: title,
        // Line cards show the variant unit in the brand caption slot —
        // same 18dp line browsable cards use for the brand.
        brand: unit,
        slug: item.productSlug ?? '',
        mrp: item.price,
        basePrice: item.price,
        primaryImage: item.imageUrl,
      ),
      density: ProductDensity.line,
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          QtyStepper(
            quantity: item.quantity,
            compact: true,
            onChanged: (next) {
              if (next <= 0) {
                _remove(ref, context);
              } else {
                ref.read(cartControllerProvider.notifier).setQty(item.id, next);
              }
            },
          ),
          Text(
            '₹${_rupees(item.lineTotal)}',
            style: AppTypography.tabularPrice(scheme.onSurface, size: 14),
          ),
          TextButton(
            key: Key('line-remove-${item.id}'),
            onPressed: () => _remove(ref, context),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: scheme.error,
            ),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
  }

  Future<void> _remove(WidgetRef ref, BuildContext context) async {
    final removed = await ref
        .read(cartControllerProvider.notifier)
        .removeLine(item);
    if (!context.mounted || removed == null) return;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    unawaited(
      messenger
          .showSnackBar(
            SnackBar(
              content: Text('Removed ${item.variantName}'),
              behavior: SnackBarBehavior.floating,
              action: SnackBarAction(
                label: 'Undo',
                onPressed: () => ref
                    .read(cartControllerProvider.notifier)
                    .undoRemove(removed),
              ),
              // Same 3s standard as every other cart notice.
              duration: const Duration(seconds: 3),
            ),
          )
          .closed
          .then((reason) {
            if (reason != SnackBarClosedReason.action) {
              ref.read(cartControllerProvider.notifier).refresh();
            }
          }),
    );
  }
}

/// Server-truth bill: subtotal + validated coupon discount + total.
/// Delivery has no cart-API source, so it resolves at checkout.
class _BillBlock extends StatelessWidget {
  const _BillBlock({required this.state});

  final CartViewState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Container(
      margin: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.lg,
        AppSpace.lg,
        0,
      ),
      padding: const EdgeInsets.all(AppSpace.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.card),
        border: Border.all(color: colors.faint),
      ),
      child: Column(
        children: [
          _row(
            context,
            'Subtotal',
            '₹${_rupees(state.subtotal)}',
            scheme.onSurface,
          ),
          if (state.coupon != null) ...[
            const SizedBox(height: AppSpace.xs),
            _row(
              context,
              'Coupon ${state.coupon!.code}',
              '−₹${_rupees(state.discount)}',
              colors.success,
              strong: true,
            ),
          ],
          const SizedBox(height: AppSpace.xs),
          _row(context, 'Delivery', 'At checkout', scheme.onSurfaceVariant),
          const Divider(height: AppSpace.lg),
          _row(
            context,
            'Total',
            '₹${_rupees(state.payable)}',
            scheme.onSurface,
            strong: true,
            size: 16,
          ),
        ],
      ),
    );
  }

  Widget _row(
    BuildContext context,
    String label,
    String value,
    Color color, {
    bool strong = false,
    double size = 14,
  }) {
    final style = strong
        ? AppTypography.tabularPrice(color, size: size)
        : AppTypography.tabularNumber(color, size: size);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: AppTypography.body(
            Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: style),
      ],
    );
  }
}

class _CheckoutBar extends StatelessWidget {
  const _CheckoutBar({required this.payable});

  final double payable;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(top: BorderSide(color: scheme.outlineVariant)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppSpace.lg,
        AppSpace.sm,
        AppSpace.lg,
        AppSpace.sm,
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 54,
          width: double.infinity,
          child: FilledButton(
            key: const Key('cart-checkout'),
            onPressed: () => context.push('/checkout'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.primary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.button),
              ),
            ),
            child: Text(
              'Proceed to checkout · ₹${_rupees(payable)}',
              style: AppTypography.label(scheme.onPrimary, size: 16),
            ),
          ),
        ),
      ),
    );
  }
}

String _rupees(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(2);

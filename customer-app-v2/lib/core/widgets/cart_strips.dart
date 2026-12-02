import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cart/presentation/cart_controller.dart';
import '../../features/delivery/presentation/delivery_eta.dart';
import '../theme/app_icons.dart';
import '../theme/app_typography.dart';
import '../theme/tokens.dart';

/// Zepto's fixed storefront strip: a real pincode threshold plus the real
/// server-cart subtotal. Hidden when the backend has no free-delivery rule.
class FreeDeliveryStrip extends ConsumerWidget {
  const FreeDeliveryStrip({super.key, required this.subtotal});

  final double subtotal;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eta = ref.watch(deliveryEtaProvider).value;
    if (eta == null || eta.freeOver <= 0) return const SizedBox.shrink();

    final remaining = eta.freeOver - subtotal;
    final unlocked = remaining <= 0;
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Container(
      key: const Key('free-delivery-strip'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpace.md,
        vertical: AppSpace.sm,
      ),
      decoration: BoxDecoration(
        color: colors.primaryTint,
        borderRadius: BorderRadius.circular(AppRadii.input),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(
                unlocked ? AppIcons.check : AppIcons.delivery,
                size: 16,
                color: scheme.primary,
              ),
              const SizedBox(width: AppSpace.sm),
              Expanded(
                child: Text(
                  unlocked
                      ? 'Free delivery unlocked'
                      : 'Shop for ₹${_rupees(remaining)}, Unlock free delivery',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.label(scheme.primary, size: 11),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpace.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (subtotal / eta.freeOver).clamp(0.0, 1.0),
              minHeight: 3,
              backgroundColor: scheme.outlineVariant,
              valueColor: AlwaysStoppedAnimation<Color>(scheme.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// Cart-backed variant for Home/Browse: the strip follows the live cart
/// subtotal, so the remaining amount is never invented by the client.
class CartFreeDeliveryStrip extends ConsumerWidget {
  const CartFreeDeliveryStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final subtotal = ref.watch(cartControllerProvider).subtotal;
    return FreeDeliveryStrip(subtotal: subtotal);
  }
}

/// Measured floating cart affordance (88×35dp): fixed above the nav, with the
/// live server item count. Hidden at zero, as in the real storefront.
class CartFloatingButton extends ConsumerWidget {
  const CartFloatingButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(cartControllerProvider).totalItems;
    if (count <= 0) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Cart, $count items',
      child: Container(
        key: const Key('floating-cart'),
        height: 35,
        decoration: BoxDecoration(
          color: scheme.primary,
          borderRadius: BorderRadius.circular(AppRadii.button),
          boxShadow: [
            BoxShadow(
              color: Theme.of(context).freshColors.primaryDark,
              offset: const Offset(1, 1),
              blurRadius: 0,
            ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => context.go('/cart'),
            borderRadius: BorderRadius.circular(AppRadii.button),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpace.md),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(AppIcons.bag, size: 16, color: scheme.onPrimary),
                  const SizedBox(width: AppSpace.xs),
                  Text('Cart',
                      style: AppTypography.label(scheme.onPrimary, size: 13)),
                  const SizedBox(width: AppSpace.xs),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: scheme.onPrimary,
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                    ),
                    child: Text(
                      '$count',
                      style: AppTypography.tabularSmall(scheme.primary,
                          size: 10),
                    ),
                  ),
                ],
              ),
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

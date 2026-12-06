import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/cart/data/cart_repository.dart';
import '../theme/app_icons.dart';
import '../theme/app_typography.dart';
import '../theme/tokens.dart';

/// Floating glass-styled 3-tab capsule for Home · Category · Cart.
///
/// The capsule is inset from the screen edges with layered translucent fills
/// and soft elevation. It intentionally avoids real backdrop or image blur:
/// Impeller on the target Android GPU leaks a nested blur across the whole
/// screen, so the frosted look is painted with alpha surfaces only. Auto-hide
/// motion is unchanged.
class EasyGetBottomNav extends ConsumerWidget {
  const EasyGetBottomNav({
    super.key,
    required this.navigationShell,
    this.visible = true,
  });

  final StatefulNavigationShell navigationShell;
  final bool visible;

  static const _cartIndex = 2;

  static const _items = [
    (
      label: 'Home',
      icon: AppIcons.home,
      selectedIcon: AppIcons.homeSelected,
    ),
    (
      label: 'Category',
      icon: AppIcons.browse,
      selectedIcon: AppIcons.browseSelected,
    ),
    (
      label: 'Cart',
      icon: AppIcons.cart,
      selectedIcon: AppIcons.cartSelected,
    ),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final count = ref.watch(cartCountProvider).value ?? 0;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = theme.freshColors;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final highContrast = MediaQuery.highContrastOf(context);

    final isDark = theme.brightness == Brightness.dark;
    final bar = SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpace.lg,
          0,
          AppSpace.lg,
          AppSpace.sm,
        ),
        child: Container(
          key: const Key('easyget-floating-nav'),
          height: 62,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppRadii.pill),
            border: Border.all(
              color: highContrast
                  ? scheme.outline
                  : scheme.outline.withValues(alpha: isDark ? 0.55 : 0.7),
              width: highContrast ? 1.5 : 1,
            ),
            color: highContrast ? scheme.surface : null,
            gradient: highContrast
                ? null
                : LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.glassSurface.withValues(alpha: isDark ? 0.88 : 0.92),
                      colors.glassSurface.withValues(alpha: isDark ? 0.72 : 0.78),
                    ],
                  ),
            boxShadow: [
              BoxShadow(
                color: scheme.shadow.withValues(alpha: isDark ? 0.45 : 0.18),
                blurRadius: 22,
                offset: const Offset(0, 10),
              ),
              BoxShadow(
                color: scheme.primary.withValues(alpha: isDark ? 0.10 : 0.07),
                blurRadius: 14,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              for (var i = 0; i < _items.length; i++)
                Expanded(
                  child: _NavTabItem(
                    label: _items[i].label,
                    icon: _items[i].icon,
                    selectedIcon: _items[i].selectedIcon,
                    selected: navigationShell.currentIndex == i,
                    cartCount: i == _cartIndex ? count : 0,
                    isCart: i == _cartIndex,
                    reduceMotion: reduceMotion,
                    onTap: () {
                      unawaited(HapticFeedback.lightImpact());
                      navigationShell.goBranch(
                        i,
                        initialLocation: i == navigationShell.currentIndex,
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedSlide(
        offset: visible ? Offset.zero : const Offset(0, 1.8),
        duration: reduceMotion ? Duration.zero : AppMotion.base,
        curve: AppMotion.curve,
        child: AnimatedOpacity(
          opacity: visible ? 1 : 0,
          duration: reduceMotion ? Duration.zero : AppMotion.micro,
          child: bar,
        ),
      ),
    );
  }
}

class _NavTabItem extends StatelessWidget {
  const _NavTabItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.cartCount,
    required this.isCart,
    required this.reduceMotion,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final int cartCount;
  final bool isCart;
  final bool reduceMotion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;
    final isDark = theme.brightness == Brightness.dark;

    final iconWidget = isCart
        ? _CartIcon(count: cartCount, selected: selected)
        : Icon(selected ? selectedIcon : icon, size: 22, color: fg);

    return Semantics(
      selected: selected,
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduceMotion ? Duration.zero : AppMotion.micro,
          curve: AppMotion.curve,
          margin: const EdgeInsets.symmetric(horizontal: AppSpace.xs),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          decoration: BoxDecoration(
            color: selected
                ? scheme.primary.withValues(alpha: isDark ? 0.18 : 0.10)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadii.pill),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(alpha: 0.08),
                      blurRadius: 8,
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              iconWidget,
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.label(fg, size: 11).copyWith(
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartIcon extends StatelessWidget {
  const _CartIcon({required this.count, required this.selected});

  final int count;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = (selected || count > 0)
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;
    final icon = Icon(
      selected ? AppIcons.cartSelected : AppIcons.cart,
      size: 22,
      color: color,
    );
    if (count <= 0) return icon;
    return Badge(
      key: const Key('cart-badge'),
      backgroundColor: theme.colorScheme.primary,
      label: Text(
        count > 99 ? '99+' : '$count',
        style: AppTypography.tabularSmall(Colors.white, size: 10),
      ),
      child: icon,
    );
  }
}

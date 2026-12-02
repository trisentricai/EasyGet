import 'package:flutter/material.dart';

import '../theme/app_icons.dart';
import '../theme/app_typography.dart';
import '../theme/responsive.dart';
import '../theme/tokens.dart';

/// Visual-only stand-ins for the engagement tiles visible in the real Zepto
/// app. EasyGet has no rewards/referral/spin endpoints, so these are disabled
/// and say "Soon" — no balances, points or prizes are invented.
class RewardsPlaceholder extends StatelessWidget {
  const RewardsPlaceholder({super.key});

  static const _tiles = [
    (icon: AppIcons.review, label: 'Review & earn'),
    (icon: AppIcons.referral, label: 'Refer friends'),
    (icon: AppIcons.spin, label: 'Spin & win'),
  ];

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colors = Theme.of(context).freshColors;
    return Semantics(
      enabled: false,
      label: 'Rewards — coming soon',
      child: IgnorePointer(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpace.lg, AppSpace.lg, AppSpace.lg, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Rewards',
                  style: AppTypography.label(scheme.onSurface, size: 14)),
              const SizedBox(height: AppSpace.sm),
              SizedBox(
                height: 78 * AppResponsive.textScale(context),
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: _tiles.length,
                  separatorBuilder: (_, _) =>
                      const SizedBox(width: AppSpace.sm),
                  itemBuilder: (_, i) {
                    final tile = _tiles[i];
                    return Container(
                      key: Key('rewards-soon-$i'),
                      width: 132,
                      padding: const EdgeInsets.symmetric(
                          horizontal: AppSpace.md, vertical: AppSpace.sm),
                      decoration: BoxDecoration(
                        color: colors.sunken,
                        borderRadius: BorderRadius.circular(AppRadii.card),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(tile.icon, size: 18, color: colors.faint),
                          const SizedBox(height: 2),
                          Text(tile.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.caption(scheme.onSurface)),
                          Text('Soon',
                              style: AppTypography.caption(colors.faint,
                                  size: 10)),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

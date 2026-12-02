import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/core/theme/app_type.dart';

/// Day-rail — the signature timeline: Check-in → Now → Check-out.
///
/// A single horizontal ledger line instead of three generic KPI cards.
/// Pure (all inputs are parameters) so it stays unit-testable.
class DayRail extends StatelessWidget {
  const DayRail({
    super.key,
    required this.now,
    this.checkInTime,
    this.checkOutTime,
  });

  final DateTime now;
  final DateTime? checkInTime;
  final DateTime? checkOutTime;

  static final _time = DateFormat('HH:mm');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = AppStatusColors.of(context);
    final text = Theme.of(context).textTheme;

    final checkedIn = checkInTime != null;
    final checkedOut = checkOutTime != null;

    Widget node({
      required String caption,
      required String value,
      required bool reached,
      required Color color,
      required Color foreground,
      required IconData icon,
      bool isNow = false,
    }) {
      return Semantics(
        label: '$caption: $value',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: isNow ? 40 : 34,
              height: isNow ? 40 : 34,
              decoration: BoxDecoration(
                color: reached ? color : scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadius.sm),
                border: reached ? null : Border.all(color: scheme.outline),
              ),
              child: Icon(
                icon,
                size: 18,
                color: reached ? foreground : scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              value,
              style: AppType.numeric(
                text.labelLarge?.copyWith(
                  color: reached ? scheme.onSurface : scheme.onSurfaceVariant,
                ),
              ),
            ),
            Text(caption, style: text.labelSmall),
          ],
        ),
      );
    }

    Widget track(double flex, {required bool filled, required Color color}) {
      return Expanded(
        flex: (flex * 100).round().clamp(1, 100),
        child: Container(
          height: 2,
          margin: const EdgeInsets.only(bottom: 44),
          decoration: BoxDecoration(
            color: filled ? color : scheme.outline,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: scheme.outline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Today', style: text.labelMedium),
          const SizedBox(height: AppSpacing.md),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              node(
                caption: 'Check-in',
                value: checkedIn ? _time.format(checkInTime!) : '--:--',
                reached: checkedIn,
                color: status.success,
                foreground: status.onSuccess,
                icon: Icons.login,
              ),
              track(1, filled: checkedIn, color: status.success),
              node(
                caption: 'Now',
                value: _time.format(now),
                reached: true,
                color: scheme.primary,
                foreground: scheme.onPrimary,
                icon: Icons.schedule,
                isNow: true,
              ),
              track(1, filled: checkedOut, color: scheme.primary),
              node(
                caption: 'Check-out',
                value: checkedOut ? _time.format(checkOutTime!) : '--:--',
                reached: checkedOut,
                color: scheme.primary,
                foreground: scheme.onPrimary,
                icon: Icons.logout,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

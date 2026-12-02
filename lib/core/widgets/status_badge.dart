import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_theme.dart';

/// Semantic status mark — icon + text, never color alone.
///
/// Replaces ~15 ad-hoc status chips/pills across tickets, tasks,
/// attendance, sites, tracking and reports. Colors resolve from the
/// active theme, so light/dark stay correct with no hardcoded values.
class StatusBadge extends StatelessWidget {
  const StatusBadge._({
    super.key,
    required this.label,
    required this.icon,
    required this.kind,
  });

  factory StatusBadge.success(String label, {Key? key}) => StatusBadge._(
    key: key,
    label: label,
    icon: Icons.check_circle_outline,
    kind: _BadgeKind.success,
  );

  factory StatusBadge.warning(String label, {Key? key}) => StatusBadge._(
    key: key,
    label: label,
    icon: Icons.schedule_outlined,
    kind: _BadgeKind.warning,
  );

  factory StatusBadge.danger(String label, {Key? key}) => StatusBadge._(
    key: key,
    label: label,
    icon: Icons.error_outline,
    kind: _BadgeKind.danger,
  );

  factory StatusBadge.info(String label, {Key? key, IconData? icon}) =>
      StatusBadge._(
        key: key,
        label: label,
        icon: icon ?? Icons.info_outline,
        kind: _BadgeKind.info,
      );

  factory StatusBadge.verified(String label, {Key? key}) => StatusBadge._(
    key: key,
    label: label,
    icon: Icons.verified_outlined,
    kind: _BadgeKind.verified,
  );

  factory StatusBadge.neutral(String label, {Key? key, IconData? icon}) =>
      StatusBadge._(
        key: key,
        label: label,
        icon: icon ?? Icons.circle_outlined,
        kind: _BadgeKind.neutral,
      );

  final String label;
  final IconData icon;
  final _BadgeKind kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final status = AppStatusColors.of(context);
    late final Color color;
    late final Color soft;
    switch (kind) {
      case _BadgeKind.success:
        color = status.success;
        soft = status.successSoft;
      case _BadgeKind.warning:
        color = status.warning;
        soft = status.warningSoft;
      case _BadgeKind.danger:
        color = scheme.error;
        soft = scheme.errorContainer;
      case _BadgeKind.info:
        color = scheme.primary;
        soft = scheme.primaryContainer;
      case _BadgeKind.verified:
        color = scheme.secondary;
        soft = scheme.secondaryContainer;
      case _BadgeKind.neutral:
        color = scheme.onSurfaceVariant;
        soft = scheme.surfaceContainerLow;
    }
    final text = Theme.of(context).textTheme.labelMedium?.copyWith(
      color: color,
      fontWeight: FontWeight.w700,
    );
    return Semantics(
      label: label,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: soft,
          borderRadius: BorderRadius.circular(AppRadius.sm),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: color),
            const SizedBox(width: AppSpacing.xs),
            Flexible(child: Text(label, style: text)),
          ],
        ),
      ),
    );
  }
}

enum _BadgeKind { success, warning, danger, info, verified, neutral }

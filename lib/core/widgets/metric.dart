import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_spacing.dart';
import 'package:attendance/core/theme/app_type.dart';

/// Operational metric — tabular numeral + caption.
///
/// For KPIs, times, distances, counts. Numerals align like a ledger.
class Metric extends StatelessWidget {
  const Metric({
    super.key,
    required this.value,
    required this.caption,
    this.accent = false,
  });

  final String value;
  final String caption;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          value,
          style: AppType.numeric(
            text.headlineSmall?.copyWith(color: accent ? scheme.primary : null),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(caption, style: text.bodySmall),
      ],
    );
  }
}

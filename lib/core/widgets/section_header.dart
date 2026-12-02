import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_spacing.dart';

/// Section header — overline caption + title + optional trailing action.
///
/// One hierarchy for every screen section; replaces repeated header rows.
class SectionHeader extends StatelessWidget {
  const SectionHeader({
    super.key,
    this.overline,
    required this.title,
    this.action,
  });

  final String? overline;
  final String title;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (overline != null) Text(overline!, style: text.labelMedium),
              if (overline != null) const SizedBox(height: AppSpacing.xs),
              Text(title, style: text.titleLarge),
            ],
          ),
        ),
        if (action != null) ...[const SizedBox(width: AppSpacing.md), action!],
      ],
    );
  }
}

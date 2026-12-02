import 'package:flutter/material.dart';

/// Displays emoji reaction chips below a message.
/// Tapping a chip toggles the current user's reaction.
/// Chips the user has reacted to appear with a blue border.
class ReactionsRow extends StatelessWidget {
  final Map<String, List<String>> reactions;
  final String currentUserId;
  final void Function(String emoji) onTap;

  const ReactionsRow({
    super.key,
    required this.reactions,
    required this.currentUserId,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: reactions.entries.map((entry) {
          final reacted = entry.value.contains(currentUserId);
          return GestureDetector(
            onTap: () => onTap(entry.key),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: reacted
                    ? scheme.primary.withValues(alpha: 0.15)
                    : scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: reacted ? scheme.primary : Colors.transparent,
                  width: 1,
                ),
              ),
              child: Text(
                '${entry.key} ${entry.value.length}',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}

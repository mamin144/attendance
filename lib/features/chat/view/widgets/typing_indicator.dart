import 'package:flutter/material.dart';

/// Animated "X is typing…" indicator shown above the input field.
/// Uses three bouncing dots with staggered animations.
class TypingIndicator extends StatefulWidget {
  final List<String> names;

  const TypingIndicator({super.key, required this.names});

  @override
  State<TypingIndicator> createState() => _TypingIndicatorState();
}

class _TypingIndicatorState extends State<TypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  String get _label {
    final n = widget.names;
    if (n.length == 1) return '${n[0]} is typing…';
    if (n.length == 2) return '${n[0]} and ${n[1]} are typing…';
    return '${n[0]} and ${n.length - 1} others are typing…';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
      child: Row(
        children: [
          // Three staggered dots
          ...List.generate(3, (i) {
            return AnimatedBuilder(
              animation: _ctrl,
              builder: (_, _) {
                // Each dot peaks at a different point in the cycle
                final phase = (_ctrl.value + i * 0.33) % 1.0;
                final size =
                    4.0 + (phase < 0.5 ? phase * 2 : (1 - phase) * 2) * 3;
                return Container(
                  width: size,
                  height: size,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  decoration: BoxDecoration(
                    color: scheme.onSurfaceVariant,
                    shape: BoxShape.circle,
                  ),
                );
              },
            );
          }),
          const SizedBox(width: 8),
          Text(
            _label,
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

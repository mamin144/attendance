import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_spacing.dart';

/// Standard screen chrome — AppBar + gutter + tablet max-width.
///
/// Every screen gets the same gutter and the same centered max width on
/// expanded displays, so tablets never render stretched phone UI.
class AppScaffold extends StatelessWidget {
  const AppScaffold({
    super.key,
    this.title,
    this.actions,
    this.centerTitle = false,
    required this.body,
    this.scrollable = true,
    this.floatingActionButton,
    this.bottomNavigationBar,
    this.drawer,
  });

  final String? title;
  final List<Widget>? actions;
  final bool centerTitle;
  final Widget body;
  final bool scrollable;
  final Widget? floatingActionButton;
  final Widget? bottomNavigationBar;
  final Widget? drawer;

  static const double _maxWidth = 720;

  @override
  Widget build(BuildContext context) {
    final content = Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxWidth),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: body,
        ),
      ),
    );
    return Scaffold(
      appBar: title == null
          ? null
          : AppBar(title: Text(title!), actions: actions),
      drawer: drawer,
      body: SafeArea(
        child: scrollable ? SingleChildScrollView(child: content) : content,
      ),
      floatingActionButton: floatingActionButton,
      bottomNavigationBar: bottomNavigationBar,
    );
  }
}

/// Adaptive columns — phone stacks, tablets use the room.
///
/// [compactColumns] is almost always 1; medium/expanded widen density
/// without turning the screen into a desktop grid.
class AdaptiveColumns extends StatelessWidget {
  const AdaptiveColumns({
    super.key,
    required this.children,
    this.compactColumns = 1,
    this.mediumColumns = 2,
    this.expandedColumns = 3,
    this.spacing = AppSpacing.md,
  });

  final List<Widget> children;
  final int compactColumns;
  final int mediumColumns;
  final int expandedColumns;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 1024
            ? expandedColumns
            : width >= 600
            ? mediumColumns
            : compactColumns;
        if (columns <= 1) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++) ...[
                if (i > 0) SizedBox(height: spacing),
                children[i],
              ],
            ],
          );
        }
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(
                width:
                    (constraints.maxWidth - spacing * (columns - 1)) / columns,
                child: child,
              ),
          ],
        );
      },
    );
  }
}

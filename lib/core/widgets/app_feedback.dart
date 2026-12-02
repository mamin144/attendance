import 'package:flutter/material.dart';
import 'package:attendance/core/theme/app_radius.dart';
import 'package:attendance/core/theme/app_spacing.dart';

/// Unified empty state — what happened, why, what next.
///
/// Replaces 5+ bespoke empty widgets (feed, tickets x2, chat, reports).
class AppEmptyState extends StatelessWidget {
  const AppEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.hint,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? hint;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(icon, size: 28, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            if (hint != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(hint!, style: text.bodySmall, textAlign: TextAlign.center),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: AppSpacing.lg),
              OutlinedButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Unified error state — problem, context, recovery action.
///
/// Inline (not snackbar-only) for load failures with a retry path.
class AppErrorState extends StatelessWidget {
  const AppErrorState({
    super.key,
    this.title = 'Something didn\'t load',
    required this.message,
    this.onRetry,
  });

  final String title;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: scheme.errorContainer,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Icon(
                Icons.cloud_off_outlined,
                size: 28,
                color: scheme.error,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(title, style: text.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: AppSpacing.xs),
            Text(message, style: text.bodySmall, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.lg),
              FilledButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Try again'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Context-aware loading — skeleton rows that trace the final layout.
///
/// Restrained: static boxes, no shimmer library, no spinners for content.
class SkeletonList extends StatelessWidget {
  const SkeletonList({super.key, this.rows = 3});

  final int rows;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        for (var i = 0; i < rows; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.md),
            child: Container(
              height: 72,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(AppRadius.lg),
              ),
            ),
          ),
      ],
    );
  }
}

/// Destructive confirmation — explicit, reversible-by-choice.
///
/// Used for unbind, delete group/leave, deactivate site.
Future<bool> confirmDestructiveAction({
  required BuildContext context,
  required String title,
  required String message,
  required String confirmLabel,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Feedback messenger — icon-coded, one call site instead of 19 bespoke.
///
/// Prefer inline states for load failures; snackbars for transient
/// confirmations and background-action results.
///
/// Duplicate suppression: independent guard surfaces (auth-gate restore,
/// shell binding watcher, sync pre-check) can all observe the SAME
/// server event a fraction of a second apart and fire the identical
/// text back to back; the user would see stacked identical toasts. One
/// identical message inside a short window is shown once. Dedupe is by
/// exact text only — different messages always display.
///
/// The dedupe state is keyed to the CURRENT [ScaffoldMessengerState] by
/// identity: a fresh app under test pumps a fresh messenger, so dedupe
/// can never leak across widget tests — production has one app-wide
/// messenger per lifetime and keeps the window working.
const _duplicateWindow = Duration(seconds: 4);

Object? _lastMessenger;
String? _lastShownMessage;
DateTime? _lastShownAt;
DateTime Function()? _clockForTest;

/// Test-only reset so tests never inherit dedupe state from each other.
@visibleForTesting
void resetAppFeedbackDedupeForTest() {
  _lastMessenger = null;
  _lastShownMessage = null;
  _lastShownAt = null;
  _clockForTest = null;
}

void showAppSnack(
  BuildContext context,
  String message, {
  AppSnackKind kind = AppSnackKind.info,
}) {
  final messenger = ScaffoldMessenger.of(context);
  final clock = _clockForTest ?? DateTime.now;
  final now = clock();
  if (identical(_lastMessenger, messenger) &&
      _lastShownMessage != null &&
      _lastShownAt != null &&
      message == _lastShownMessage &&
      now.difference(_lastShownAt!) < _duplicateWindow) {
    return;
  }
  _lastMessenger = messenger;
  _lastShownMessage = message;
  _lastShownAt = now;
  final scheme = Theme.of(context).colorScheme;
  final (icon, color) = switch (kind) {
    AppSnackKind.success => (Icons.check_circle_outline, scheme.primary),
    AppSnackKind.error => (Icons.error_outline, scheme.error),
    AppSnackKind.info => (Icons.info_outline, scheme.onInverseSurface),
  };
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: AppSpacing.sm),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

enum AppSnackKind { success, error, info }

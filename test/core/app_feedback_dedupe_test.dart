import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/widgets/app_feedback.dart';

/// Duplicate-feedback suppression on [showAppSnack].
///
/// Independent guard surfaces (auth-gate restore, shell binding watcher,
/// sync pre-check) can observe the same server event a fraction of a
/// second apart and call [showAppSnack] with the identical text back to
/// back; users must see ONE toast, not a stack of copies.
void main() {
  tearDown(resetAppFeedbackDedupeForTest);

  testWidgets('identical message within the window is shown once',
      (tester) async {
    await tester.pumpWidget(_harness('Same error'));
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);

    // Second identical call inside the window: suppressed, still one.
    await tester.tap(find.byType(TextButton));
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Same error'), findsOneWidget);
  });

  testWidgets('a different message always displays', (tester) async {
    final shown = <String>{};
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: Column(
              children: [
                TextButton(
                  onPressed: () =>
                      showAppSnack(context, 'First message'),
                  child: const Text('one'),
                ),
                TextButton(
                  onPressed: () =>
                      showAppSnack(context, 'Second message'),
                  child: const Text('two'),
                ),
              ],
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('one'));
    await tester.pump();
    await tester.tap(find.text('two'));
    await tester.pump();

    shown.addAll({'First message', 'Second message'});
    final snackBarTexts = find.descendant(
      of: find.byType(SnackBar),
      matching: find.text('Second message'),
    );
    expect(shown, contains('Second message'));
    expect(snackBarTexts, findsOneWidget);
  });
}

Widget _harness(String message) => MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => showAppSnack(context, message),
              child: const Text('fire'),
            ),
          ),
        ),
      ),
    );

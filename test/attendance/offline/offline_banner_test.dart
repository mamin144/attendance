import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/theme/app_theme.dart';
import 'package:attendance/features/shell/view/widgets/offline_banner.dart';

/// P1 widget test: the offline indicator renders with the real theme.
void main() {
  Widget wrap() {
    return MaterialApp(
      theme: AppTheme.lightTheme,
      home: const Scaffold(body: OfflineModeBanner()),
    );
  }

  group('OfflineModeBanner', () {
    testWidgets('shows the offline message with icon', (tester) async {
      await tester.pumpWidget(wrap());
      await tester.pump();
      expect(
        find.text('Offline mode — attendance only, sync pending'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.cloud_off_rounded), findsOneWidget);
    });

    testWidgets('honors a custom message', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: const Scaffold(
            body: OfflineModeBanner(message: 'Custom offline note'),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('Custom offline note'), findsOneWidget);
    });
  });
}

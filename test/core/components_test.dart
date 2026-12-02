import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/widgets/app_feedback.dart';
import 'package:attendance/core/widgets/day_rail.dart';
import 'package:attendance/core/widgets/metric.dart';
import 'package:attendance/core/widgets/section_header.dart';
import 'package:attendance/core/widgets/status_badge.dart';

import '../helpers/test_app.dart';

/// Smoke contract for the shared component system: every component renders
/// its content, honors actions, and stays theme-aware.
void main() {
  group('StatusBadge', () {
    testWidgets('renders icon plus label', (tester) async {
      await pumpThemedApp(tester, StatusBadge.success('Checked in'));
      expect(find.text('Checked in'), findsOneWidget);
      expect(find.byIcon(Icons.check_circle_outline), findsOneWidget);
    });

    testWidgets('all variants render without crashing', (tester) async {
      await pumpThemedApp(
        tester,
        Column(
          children: [
            StatusBadge.success('ok'),
            StatusBadge.warning('wait'),
            StatusBadge.danger('no'),
            StatusBadge.info('note'),
            StatusBadge.verified('site'),
            StatusBadge.neutral('n/a'),
          ],
        ),
      );
      expect(find.text('ok'), findsOneWidget);
      expect(find.text('wait'), findsOneWidget);
      expect(find.text('no'), findsOneWidget);
    });
  });

  group('DayRail', () {
    testWidgets('shows check-in, now and pending check-out', (tester) async {
      await pumpThemedApp(
        tester,
        DayRail(
          now: DateTime(2026, 10, 7, 12),
          checkInTime: DateTime(2026, 10, 7, 9),
        ),
      );
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('12:00'), findsOneWidget);
      expect(find.text('--:--'), findsOneWidget);
      expect(find.text('Check-in'), findsOneWidget);
      expect(find.text('Check-out'), findsOneWidget);
    });

    testWidgets('completed rail shows both times', (tester) async {
      await pumpThemedApp(
        tester,
        DayRail(
          now: DateTime(2026, 10, 7, 18),
          checkInTime: DateTime(2026, 10, 7, 9),
          checkOutTime: DateTime(2026, 10, 7, 17, 30),
        ),
      );
      expect(find.text('09:00'), findsOneWidget);
      expect(find.text('17:30'), findsOneWidget);
      expect(find.text('--:--'), findsNothing);
    });
  });

  group('SectionHeader + Metric', () {
    testWidgets('header shows overline, title and action', (tester) async {
      await pumpThemedApp(
        tester,
        SectionHeader(
          overline: 'Today',
          title: 'Attendance',
          action: TextButton(onPressed: () {}, child: const Text('View')),
        ),
      );
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Attendance'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
    });

    testWidgets('metric shows value and caption', (tester) async {
      await pumpThemedApp(
        tester,
        const Metric(value: '18', caption: 'Present'),
      );
      expect(find.text('18'), findsOneWidget);
      expect(find.text('Present'), findsOneWidget);
    });
  });

  group('AppEmptyState + AppErrorState', () {
    testWidgets('empty state fires its action', (tester) async {
      var fired = false;
      await pumpThemedApp(
        tester,
        AppEmptyState(
          icon: Icons.inbox_outlined,
          title: 'No tickets',
          hint: 'Nothing assigned to you.',
          actionLabel: 'Refresh',
          onAction: () => fired = true,
        ),
      );
      expect(find.text('No tickets'), findsOneWidget);
      await tester.tap(find.text('Refresh'));
      expect(fired, isTrue);
    });

    testWidgets('error state fires retry', (tester) async {
      var fired = false;
      await pumpThemedApp(
        tester,
        AppErrorState(message: 'No connection.', onRetry: () => fired = true),
      );
      await tester.tap(find.text('Try again'));
      expect(fired, isTrue);
    });
  });
}

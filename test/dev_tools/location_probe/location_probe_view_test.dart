// Debug Location Probe — widget smoke test for the diagnostic screen.
//
// Only a smoke test: we pump the real screen with a fake cubit and verify
// that the probe surface exists, the reference fields clear on start, a bounded
// run produces a row, and the export never carries a coordinate. We deliberately
// do not touch Firebase, attendance, or an employee account.
//
// Each test builds its own source + cubit pair so every scenario is pinned:
// bounded runs get an exact list of readings, and the cancellation test gets a
// single in-flight read it controls with a Completer. No Duration(days: 1) and
// no pumpAndSettle() across a deliberately-stalled read.
//
// Run only this file:
//   flutter test test/dev_tools/location_probe/location_probe_view_test.dart

import 'dart:async';

import 'package:attendance/features/dev_tools/location_probe/cubit/location_probe_cubit.dart';
import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:attendance/features/dev_tools/location_probe/service/probe_location_source.dart';
import 'package:attendance/features/dev_tools/location_probe/view/location_probe_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('shows the debug banner and control group', (tester) async {
    final cubit = _cubit(FakeSource(), maxReadings: 10);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    expect(find.textContaining('Debug measurement tool'), findsOneWidget);
    expect(find.text('Latitude'), findsOneWidget);
    expect(find.text('Longitude'), findsOneWidget);
    expect(find.textContaining('Environment'), findsOneWidget);
    expect(find.text('Start measurement'), findsOneWidget);
    expect(find.text('Stop'), findsOneWidget);
    expect(find.text('Reset'), findsOneWidget);
    expect(find.textContaining('No readings yet.'), findsOneWidget);

    await cubit.close();
  });

  testWidgets('accepts a reference point and clears it on start',
      (tester) async {
    final cubit = _cubit(_oneSuccessSource(), maxReadings: 10);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).at(0), '30.0444196');
    await tester.enterText(find.byType(TextField).at(1), '31.2357116');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start measurement'));
    await tester.pumpAndSettle();

    // The view clears the fields after configuring so they are not left on
    // screen next to a screenshot of the results.
    expect(find.text('30.0444196'), findsNothing);
    expect(find.text('31.2357116'), findsNothing);

    await cubit.close();
  });

  testWidgets('a bounded run produces one row', (tester) async {
    final cubit = _cubit(_oneSuccessSource(), maxReadings: 1);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start measurement'));
    await tester.pumpAndSettle();

    // The run ends at the one-reading cap, and the single row text is
    // stable; look for it instead of the private widget type.
    expect(find.textContaining('acc 12.0 m'), findsOneWidget);
    expect(find.textContaining('mock=no'), findsOneWidget);
    expect(find.textContaining('success'), findsOneWidget);
    expect(cubit.state.stopReason, ProbeStopReason.limit);

    await cubit.close();
  });

  testWidgets('stops the run on manual stop and discards the in-flight read',
      (tester) async {
    final pending = Completer<ProbeReadResult>();
    final cubit = _cubit(FakeSource.pending(pending), maxReadings: 10);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    expect(cubit.state.samples, isEmpty);

    await tester.tap(find.text('Start measurement'));
    // Stop while the first read is still in flight. pump() only: settling
    // would wait on the stalled read.
    await tester.pump(const Duration(milliseconds: 1));

    await tester.tap(find.text('Stop'));
    await tester.pumpAndSettle();

    expect(cubit.state.stopReason, ProbeStopReason.manual);
    expect(cubit.state.status, LocationProbeStatus.finished);
    // An in-flight read is discarded, not appended to the run.
    expect(cubit.state.samples, isEmpty);

    // Now complete the stalled read. The run token has already advanced, so
    // the late result must still not append — this is the real cancellation
    // guard being exercised.
    pending.complete(_successRead());
    await tester.pumpAndSettle();
    expect(cubit.state.samples, isEmpty);

    await cubit.close();
  });

  testWidgets('shows the refusal hint when permission is denied',
      (tester) async {
    final source = FakeSource(
      results: [
        ProbeReadResult(
          outcome: ProbeOutcome.permissionDenied,
          permission: ProbePermission.denied,
          failureReason: 'location permission not granted',
        ),
      ],
    );
    final cubit = _cubit(source, maxReadings: 10);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start measurement'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Location permission was refused'),
      findsOneWidget,
    );
    expect(cubit.state.stopReason, ProbeStopReason.permissionDenied);

    await cubit.close();
  });

  testWidgets('copies the coordinate-free export', (tester) async {
    final cubit = _cubit(_oneSuccessSource(), maxReadings: 1);
    await tester.pumpWidget(_app(cubit));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Start measurement'));
    await tester.pumpAndSettle();

    // The run has finished with at least one sample; the export buttons are
    // enabled. They live at the bottom of a lazy ListView, so drag the list
    // up before looking for them — off-viewport children are never built.
    await tester.drag(find.byType(ListView), const Offset(0, -400));
    await tester.pumpAndSettle();

    expect(find.text('Copy CSV'), findsOneWidget);
    await tester.tap(find.text('Copy CSV'));
    await tester.pumpAndSettle();

    final csv = cubit.exportCsv();
    expect(csv, isNotNull);
    expect(csv!, isNot(contains('30.0444196')));
    expect(csv, isNot(contains('31.2357116')));
    expect(csv, contains('environment'));

    await cubit.close();
  });
}

Widget _app(LocationProbeCubit cubit) => MaterialApp(
  theme: ThemeData(useMaterial3: true),
  home: LocationProbeView(cubit: cubit),
);

/// Test cubit factory: instant spacing so bounded runs complete inside
/// pumpAndSettle, with an explicit reading cap per scenario.
FakeCubit _cubit(FakeSource source, {required int maxReadings}) => FakeCubit(
  source: source,
  maxReadings: maxReadings,
  window: const Duration(seconds: 30),
);

FakeSource _oneSuccessSource() => FakeSource(results: [_successRead()]);

ProbeReadResult _successRead() => const ProbeReadResult(
  outcome: ProbeOutcome.success,
  permission: ProbePermission.whileInUse,
  accuracyM: 12.0,
  fixAgeS: 1.0,
  timeToFixS: 2.0,
  errorMeters: 7.5,
  mockSignal: false,
);

/// Test cubit: forwards the tunables and keeps the run loop instant.
class FakeCubit extends LocationProbeCubit {
  FakeCubit({
    required ProbeLocationSource source,
    required super.maxReadings,
    required super.window,
  }) : super(
          source: source,
          spacing: Duration.zero,
          delay: (_) async {},
        );
}

/// Test source: replays a fixed list of [results] in order. Once the list is
/// exhausted the read fails loudly as a timeout instead of inventing rows.
///
/// For cancellation scenarios use [FakeSource.pending]: the single [readOnce]
/// call awaits a future the test completes when it chooses.
class FakeSource implements ProbeLocationSource {
  FakeSource({this.version = '12', this.results = const []})
      : pendingResult = null;

  FakeSource.pending(Completer<ProbeReadResult> completer)
      : version = '12',
        results = const [],
        pendingResult = completer.future;

  final String version;
  final List<ProbeReadResult> results;
  final Future<ProbeReadResult>? pendingResult;
  int _index = 0;

  @override
  Future<String> platformVersionLabel() async => version;

  @override
  Future<ProbeReadResult> readOnce({
    double? referenceLatitude,
    double? referenceLongitude,
  }) async {
    if (pendingResult != null) {
      return await pendingResult!;
    }

    if (_index < results.length) {
      final result = results[_index];
      _index++;
      return result;
    }

    // A scripted list was exhausted while the run still asked for a read:
    // surface that as a timeout rather than silently fabricating success rows.
    return const ProbeReadResult(
      outcome: ProbeOutcome.timeout,
      permission: ProbePermission.unknown,
      failureReason: 'test script exhausted',
    );
  }
}

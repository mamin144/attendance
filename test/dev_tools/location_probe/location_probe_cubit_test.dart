// Debug Location Probe — cubit behaviour tests.
//
// The cubit owns the two things the owner made binding: a bounded run (30 s or
// 10 readings, foreground only, manual stop) and the privacy rule that a
// typed reference point never reaches state or an export.
//
// No platform channel is involved: the source is a test seam.
//
// Run only this file:
//   flutter test test/dev_tools/location_probe/location_probe_cubit_test.dart

import 'dart:async';

import 'package:attendance/features/dev_tools/location_probe/cubit/location_probe_cubit.dart';
import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:attendance/features/dev_tools/location_probe/service/probe_location_source.dart';
import 'package:flutter_test/flutter_test.dart';

ProbeReadResult success({double? errorMeters}) => ProbeReadResult(
  outcome: ProbeOutcome.success,
  permission: ProbePermission.whileInUse,
  accuracyM: 12.0,
  fixAgeS: 1.0,
  timeToFixS: 2.0,
  errorMeters: errorMeters,
  mockSignal: false,
);

ProbeReadResult failure(ProbeOutcome outcome) => ProbeReadResult(
  outcome: outcome,
  permission: outcome == ProbeOutcome.permissionDenied
      ? ProbePermission.denied
      : ProbePermission.whileInUse,
  failureReason: outcome.name,
);

/// Test seam: no plugin, no permission prompt, no clock.
class _FakeSource implements ProbeLocationSource {
  _FakeSource();

  static const String version = '12';
  int reads = 0;
  ProbeReadResult Function(int index)? build;
  Completer<void>? gate;
  final Completer<void> firstReadStarted = Completer<void>();

  @override
  Future<String> platformVersionLabel() async => version;

  @override
  Future<ProbeReadResult> readOnce({
    double? referenceLatitude,
    double? referenceLongitude,
  }) async {
    final index = reads++;
    if (!firstReadStarted.isCompleted) firstReadStarted.complete();
    if (gate != null) await gate!.future;
    return build?.call(index) ?? success();
  }
}

void main() {
  group('bounded run', () {
    test('stops at the reading cap', () async {
      final source = _FakeSource()..build = (_) => success();
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 10,
        delay: (_) async {},
      );

      await cubit.start();

      expect(source.reads, 10);
      expect(cubit.state.samples, hasLength(10));
      expect(cubit.state.status, LocationProbeStatus.finished);
      expect(cubit.state.stopReason, ProbeStopReason.limit);
      expect(cubit.state.platformVersion, '12');
    });

    test('stops when the time window runs out first', () async {
      var elapsed = Duration.zero;
      final source = _FakeSource()..build = (_) => success();
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 100,
        window: const Duration(seconds: 5),
        spacing: const Duration(seconds: 2),
        now: () => DateTime(2026, 1, 1).add(elapsed),
        delay: (duration) async => elapsed += duration,
      );

      await cubit.start();

      // 3 readings fit in 5 s at 2 s spacing; the 4th would start at 5 s.
      expect(source.reads, 3);
      expect(cubit.state.samples, hasLength(3));
      expect(cubit.state.stopReason, ProbeStopReason.window);
      expect(elapsed, const Duration(seconds: 5));
    });

    test('manual stop discards the in-flight read', () async {
      final source = _FakeSource()..build = (_) => success();
      final gate = Completer<void>();
      source.gate = gate;
      final cubit = LocationProbeCubit(source: source, delay: (_) async {});

      final run = cubit.start();
      await source.firstReadStarted.future;

      expect(cubit.state.isRunning, isTrue);
      expect(cubit.exportCsv(), isNull, reason: 'no export mid-run');

      cubit.stop();
      gate.complete();
      await run;

      expect(cubit.state.samples, isEmpty);
      expect(cubit.state.status, LocationProbeStatus.finished);
      expect(cubit.state.stopReason, ProbeStopReason.manual);
    });

    test('a second start while running is ignored', () async {
      final source = _FakeSource()..build = (_) => success();
      final gate = Completer<void>();
      source.gate = gate;
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 3,
        delay: (_) async {},
      );

      final run = cubit.start();
      await source.firstReadStarted.future;
      await cubit.start(); // must not start a second loop

      gate.complete();
      await run;

      expect(source.reads, 3);
      expect(cubit.state.samples, hasLength(3));
    });

    test('does not read again once permission is refused', () async {
      final source = _FakeSource()
        ..build = (_) => failure(ProbeOutcome.permissionDenied);
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 10,
        delay: (_) async {},
      );

      await cubit.start();

      expect(source.reads, 1);
      expect(cubit.state.samples, hasLength(1));
      expect(cubit.state.samples.single.outcome, ProbeOutcome.permissionDenied);
      expect(cubit.state.stopReason, ProbeStopReason.permissionDenied);
    });

    test('does not read again once location services are off', () async {
      final source = _FakeSource()
        ..build = (_) => failure(ProbeOutcome.servicesDisabled);
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 10,
        delay: (_) async {},
      );

      await cubit.start();

      expect(source.reads, 1);
      expect(cubit.state.stopReason, ProbeStopReason.servicesDisabled);
    });

    test('keeps failing readings rather than hiding them', () async {
      final source = _FakeSource()
        ..build = (index) =>
            index.isEven ? success() : failure(ProbeOutcome.timeout);
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 4,
        delay: (_) async {},
      );

      await cubit.start();

      expect(cubit.state.samples, hasLength(4));
      expect(
        cubit.state.samples.map((s) => s.outcome).toList(),
        [
          ProbeOutcome.success,
          ProbeOutcome.timeout,
          ProbeOutcome.success,
          ProbeOutcome.timeout,
        ],
      );
    });

    test('reset clears the readings and returns to idle', () async {
      final source = _FakeSource()..build = (_) => success();
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 2,
        delay: (_) async {},
      );

      await cubit.start();
      expect(cubit.state.hasSamples, isTrue);

      cubit.reset();

      expect(cubit.state.status, LocationProbeStatus.idle);
      expect(cubit.state.samples, isEmpty);
      expect(cubit.state.stopReason, ProbeStopReason.none);
    });
  });

  group('session identity', () {
    test('is a random 16-hex-char id', () {
      final cubit = LocationProbeCubit(source: _FakeSource());
      expect(cubit.state.sessionId, matches(RegExp(r'^[0-9a-f]{16}$')));
    });

    test('is not reused between instances', () {
      final first = LocationProbeCubit(source: _FakeSource()).state.sessionId;
      final second = LocationProbeCubit(source: _FakeSource()).state.sessionId;
      expect(first, isNot(second));
    });
  });

  group('reference point privacy', () {
    test('rejects an impossible reference instead of computing nonsense', () {
      final cubit = LocationProbeCubit(source: _FakeSource());

      expect(
        () => cubit.configureReference(latitude: 91, longitude: 31),
        throwsArgumentError,
      );
      expect(
        () => cubit.configureReference(latitude: 30, longitude: 181),
        throwsArgumentError,
      );
      expect(
        () => cubit.configureReference(latitude: double.nan, longitude: 31),
        throwsArgumentError,
      );
      expect(cubit.state.referenceConfigured, isFalse);
    });

    test('the typed coordinates never appear in state or exports', () async {
      const latitude = 30.0444196;
      const longitude = 31.2357116;
      final source = _FakeSource()..build = (_) => success(errorMeters: 8.0);
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 1,
        delay: (_) async {},
      );

      cubit.configureReference(latitude: latitude, longitude: longitude);
      expect(cubit.state.referenceConfigured, isTrue);

      await cubit.start();

      final csv = cubit.exportCsv()!;
      final json = cubit.exportJson()!;
      for (final haystack in [csv, json, cubit.state.toString()]) {
        expect(haystack, isNot(contains('30.0444196')));
        expect(haystack, isNot(contains('31.2357116')));
      }
      // The distance is the only derived value that survives.
      expect(csv, contains('8.0'));
      expect(cubit.state.samples.single.errorMeters, 8.0);
    });

    test('without a reference, errorMeters stays empty', () async {
      final source = _FakeSource()..build = (_) => success();
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 1,
        delay: (_) async {},
      );

      await cubit.start();

      expect(cubit.state.samples.single.errorMeters, isNull);
      expect(cubit.exportCsv(), isNotNull);
    });

    test('clearing the reference turns errorMeters off again', () {
      final cubit = LocationProbeCubit(source: _FakeSource());
      cubit.configureReference(latitude: 30.0, longitude: 31.0);
      expect(cubit.state.referenceConfigured, isTrue);

      cubit.clearReference();
      expect(cubit.state.referenceConfigured, isFalse);
    });
  });

  group('environment', () {
    test('can be chosen before a run', () {
      final cubit = LocationProbeCubit(source: _FakeSource());
      expect(cubit.state.environment, ProbeEnvironment.outdoors);

      cubit.setEnvironment(ProbeEnvironment.indoors);
      expect(cubit.state.environment, ProbeEnvironment.indoors);
    });

    test('cannot change during a run', () async {
      final source = _FakeSource()..build = (_) => success();
      final gate = Completer<void>();
      source.gate = gate;
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 1,
        delay: (_) async {},
      );

      final run = cubit.start();
      await source.firstReadStarted.future;
      cubit.setEnvironment(ProbeEnvironment.indoors);
      expect(cubit.state.environment, ProbeEnvironment.outdoors);

      gate.complete();
      await run;
    });

    test('travels into the export', () async {
      final source = _FakeSource()..build = (_) => success();
      final cubit = LocationProbeCubit(
        source: source,
        maxReadings: 1,
        delay: (_) async {},
      );
      cubit.setEnvironment(ProbeEnvironment.urban);

      await cubit.start();

      expect(cubit.exportCsv(), contains('urban'));
      expect(cubit.exportJson(), contains('"environment": "urban"'));
    });
  });
}

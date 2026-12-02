// Debug Location Probe — compile-time gate tests.
//
// The gate is the only thing standing between a measuring instrument and a
// shipped product surface, so it is asserted here instead of trusted.
//
// Run only this file:
//   flutter test test/dev_tools/location_probe/probe_gate_test.dart

import 'package:attendance/features/dev_tools/location_probe/probe_gate.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LocationProbeGate.isEnabled', () {
    test('a release build never enables the probe', () {
      expect(
        LocationProbeGate.isEnabled(releaseMode: true, envEnabled: true),
        isFalse,
      );
    });

    test('an explicit disable wins in a debug build', () {
      expect(
        LocationProbeGate.isEnabled(releaseMode: false, envEnabled: false),
        isFalse,
      );
    });

    test('only debug + not-disabled enables the probe', () {
      expect(
        LocationProbeGate.isEnabled(releaseMode: false, envEnabled: true),
        isTrue,
      );
    });
  });

  group('compile-time constants', () {
    test('unit tests run in debug, so the probe is compiled in', () {
      // `flutter test` is a debug build. If this ever fails it means the test
      // harness switched to release, which would silently disable the probe
      // and hide every measurement bug.
      expect(kReleaseMode, isFalse);
      expect(LocationProbeGate.enabled, isTrue);
    });

    test('the boot switch is off unless dart-define asks for it', () {
      // No `--dart-define=ATT_PROBE_BOOT=true` in the test runner.
      expect(LocationProbeGate.bootDirectly, isFalse);
    });

    test('bootDirectly implies enabled', () {
      // A boot switch can never outlive the gate it belongs to.
      if (LocationProbeGate.bootDirectly) {
        expect(LocationProbeGate.enabled, isTrue);
      }
    });
  });
}

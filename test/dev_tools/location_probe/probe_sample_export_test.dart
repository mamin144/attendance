// Debug Location Probe — export privacy tests.
//
// The export is the only artefact that leaves the device, so these tests pin
// two things: it carries a distance but never a coordinate, and it refuses a
// free-text note that looks like one.
//
// Run only this file:
//   flutter test test/dev_tools/location_probe/probe_sample_export_test.dart

import 'dart:convert';

import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:flutter_test/flutter_test.dart';

ProbeSample sample({
  ProbeOutcome outcome = ProbeOutcome.success,
  ProbePermission permission = ProbePermission.whileInUse,
  double? accuracy = 12.5,
  double? fixAge = 1.2,
  double? timeToFix = 3.4,
  double? errorMeters = 8.0,
  bool? mockSignal = false,
  String? note,
}) {
  return ProbeSample(
    platform: 'android',
    platformVersion: '12',
    permission: permission,
    outcome: outcome,
    accuracyM: accuracy,
    fixAgeS: fixAge,
    timeToFixS: timeToFix,
    errorMeters: errorMeters,
    mockSignal: mockSignal,
    note: note,
  );
}

void main() {
  group('CSV export', () {
    test('has the fixed column order, including environment', () {
      final csv = probeExportCsv(
        sessionId: '0011223344556677',
        samples: [sample()],
        environment: 'indoors',
      );
      final lines = const LineSplitter().convert(csv);
      expect(lines.first, startsWith('# $probeExportBanner'));
      expect(lines[1], probeCsvColumns.join(','));
      expect(probeCsvColumns, contains('environment'));
      expect(lines[1], contains('environment'));
    });

    test('never carries a coordinate column', () {
      // Pin the exact header instead of substring-searching for 'lat':
      // 'platform' and 'platform_version' legitimately contain it, and a
      // substring test would break on any rename. Adding a column to
      // [probeCsvColumns] must be a conscious, reviewable change — that is
      // the privacy gate.
      final csv = probeExportCsv(
        sessionId: '0011223344556677',
        samples: [sample()],
        environment: 'outdoors',
      ).toLowerCase();
      final header = const LineSplitter().convert(csv)[1];
      expect(
        header.split(','),
        const <String>[
          'session_id',
          'platform',
          'platform_version',
          'permission',
          'environment',
          'accuracy_m',
          'fix_age_s',
          'time_to_fix_s',
          'error_meters',
          'outcome',
          'mock_signal',
          'note',
        ],
      );
      expect(csv, isNot(contains('latitude')));
      expect(csv, isNot(contains('longitude')));
    });

    test('writes the environment per row and keeps error in metres', () {
      final csv = probeExportCsv(
        sessionId: '0011223344556677',
        samples: [sample(errorMeters: 8.0)],
        environment: 'urban',
      );
      final row = const LineSplitter().convert(csv)[2];
      final values = row.split(',');
      final environmentIndex = probeCsvColumns.indexOf('environment');
      final errorIndex = probeCsvColumns.indexOf('error_meters');
      expect(values[environmentIndex], 'urban');
      expect(values[errorIndex], '8.0');
    });

    test('missing values are empty, not fake numbers', () {
      final csv = probeExportCsv(
        sessionId: '0011223344556677',
        samples: [
          sample(
            outcome: ProbeOutcome.timeout,
            accuracy: null,
            fixAge: null,
            timeToFix: 10,
            errorMeters: null,
            mockSignal: null,
          ),
        ],
        environment: 'indoors',
      );
      final values = const LineSplitter().convert(csv)[2].split(',');
      for (final column in ['accuracy_m', 'fix_age_s', 'error_meters']) {
        expect(values[probeCsvColumns.indexOf(column)], '');
      }
      expect(values[probeCsvColumns.indexOf('mock_signal')], '');
    });

    test('a note with a comma is quoted, not split', () {
      final csv = probeExportCsv(
        sessionId: '0011223344556677',
        samples: [sample(note: 'indoors, near window')],
        environment: 'indoors',
      );
      expect(csv, contains('"indoors, near window"'));
    });

    test('a coordinate-like note stops the export', () {
      expect(
        () => probeExportCsv(
          sessionId: '0011223344556677',
          samples: [sample(note: '30.0444196, 31.2357116')],
          environment: 'outdoors',
        ),
        throwsFormatException,
      );
    });
  });

  group('JSON export', () {
    test('keeps the session, environment, and readings', () {
      final json = probeExportJson(
        sessionId: '0011223344556677',
        samples: [sample(), sample(outcome: ProbeOutcome.timeout)],
        environment: 'urban',
      );
      final decoded = jsonDecode(json) as Map<String, Object?>;
      expect(decoded['session_id'], '0011223344556677');
      expect(decoded['environment'], 'urban');
      expect(decoded['samples'], hasLength(2));
    });

    test('has no coordinate keys at any level', () {
      final json = probeExportJson(
        sessionId: '0011223344556677',
        samples: [sample(errorMeters: 8.0)],
        environment: 'outdoors',
      ).toLowerCase();
      expect(json, isNot(contains('latitude')));
      expect(json, isNot(contains('longitude')));
    });

    test('a coordinate-like note stops the export', () {
      expect(
        () => probeExportJson(
          sessionId: '0011223344556677',
          samples: [sample(note: '30.0444196, 31.2357116')],
          environment: 'outdoors',
        ),
        throwsFormatException,
      );
    });

    test('a single decimal number in a note is not treated as coordinates', () {
      // One long decimal is not a pair; refusing it would block ordinary
      // notes for no privacy gain.
      final json = probeExportJson(
        sessionId: '0011223344556677',
        samples: [sample(note: 'accuracy was 12.3456 earlier')],
        environment: 'indoors',
      );
      expect(json, contains('accuracy was 12.3456 earlier'));
    });
  });

  group('mock signal vocabulary', () {
    test('yes / no / unknown are distinct', () {
      Map<String, String> rowFor(bool? signal) {
        final csv = probeExportCsv(
          sessionId: '0011223344556677',
          samples: [sample(mockSignal: signal)],
          environment: 'indoors',
        );
        final values = const LineSplitter().convert(csv)[2].split(',');
        return {
          'mock': values[probeCsvColumns.indexOf('mock_signal')],
        };
      }

      expect(rowFor(true)['mock'], 'yes');
      expect(rowFor(false)['mock'], 'no');
      expect(rowFor(null)['mock'], '');
    });
  });
}

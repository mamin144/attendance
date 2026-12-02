// Phase B measurement-harness tests.
//
// These cover the pure statistics/geometry harness only. They do not touch
// the attendance cubit, Firestore, or any app screen, and they never assert
// on production behaviour.
//
// Run only this file while Phase B is in progress:
//   flutter test test/location_reliability/baseline_stats_test.dart

import 'package:flutter_test/flutter_test.dart';

import '../../tool/location_baseline/stats.dart';

/// The shipped circle rule, restated independently so the harness is checked
/// against it rather than against itself.
GeofenceVerdict shippedVerdict(double distance, double radius, double? accuracy) {
  if (accuracy == null) {
    return distance <= radius ? GeofenceVerdict.inside : GeofenceVerdict.outside;
  }
  if (distance + accuracy <= radius) return GeofenceVerdict.inside;
  if (distance - accuracy > radius && accuracy <= 50.0) {
    return GeofenceVerdict.outside;
  }
  return GeofenceVerdict.inconclusive;
}

Sample sample({
  String platform = 'android',
  String device = 'test-device',
  String permission = 'precise',
  String environment = 'outdoors',
  double? accuracy = 10,
  double fixAge = 2,
  double timeToFix = 3,
  double signedDistance = 50,
  double radius = 100,
  String? note,
}) {
  return Sample(
    platform: platform,
    device: device,
    permission: permission,
    environment: environment,
    accuracyM: accuracy,
    fixAgeS: fixAge,
    timeToFixS: timeToFix,
    signedDistanceM: signedDistance,
    radiusM: radius,
    note: note,
  );
}

String csv(List<String> rows) => <String>[
  '# test capture, synthetic rows only',
  'platform,device,permission,environment,accuracy_m,fix_age_s,'
      'time_to_fix_s,signed_distance_m,radius_m,note',
  ...rows,
].join('\n');

void main() {
  group('percentile', () {
    test('linear interpolation on 1..10', () {
      final values = <double>[for (var i = 1; i <= 10; i++) i.toDouble()];
      expect(percentileOf(values, 0.50), closeTo(5.5, 1e-9));
      expect(percentileOf(values, 0.90), closeTo(9.1, 1e-9));
      expect(percentileOf(values, 0.95), closeTo(9.55, 1e-9));
    });

    test('single value and bounds', () {
      expect(percentileOf(<double>[7], 0.95), 7);
      expect(percentileOf(<double>[1, 3], 0), 1);
      expect(percentileOf(<double>[1, 3], 1), 3);
    });

    test('rejects an empty list', () {
      expect(() => percentileOf(<double>[], 0.5), throwsArgumentError);
    });
  });

  group('CSV parsing', () {
    test('ignores comments and blank lines, keeps quoted commas', () {
      final parsed = parseSamples(
        csv(<String>['android,Pixel,precise,outdoors,12,3,4,40,100,"edge, north"']),
      );
      expect(parsed, hasLength(1));
      expect(parsed.single.note, 'edge, north');
      expect(parsed.single.accuracyM, 12);
    });

    test('empty accuracy means unreported, not zero', () {
      final parsed = parseSamples(
        csv(<String>['web,Chrome,unknown,indoors,,9,6,-20,100,']),
      );
      expect(parsed.single.accuracyM, isNull);
    });

    test('rejects a missing required column', () {
      const bad = 'platform,device,permission,environment,accuracy_m\n'
          'android,Pixel,precise,outdoors,12';
      expect(() => parseSamples(bad), throwsFormatException);
    });

    test('rejects an unknown column', () {
      const bad = 'platform,device,permission,environment,accuracy_m,'
          'fix_age_s,time_to_fix_s,signed_distance_m,radius_m,latitude\n'
          'android,Pixel,precise,outdoors,12,3,4,40,100,30.05';
      expect(() => parseSamples(bad), throwsFormatException);
    });

    test('names the offending line on a non-numeric value', () {
      final bad = csv(<String>[
        'android,Pixel,precise,outdoors,12,3,4,40,100,',
        'android,Pixel,precise,outdoors,abc,3,4,40,100,',
      ]);
      expect(
        () => parseSamples(bad),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('line 4'),
          ),
        ),
      );
    });
  });

  group('reading quality (test settings, not policy)', () {
    test('confidence boundary is inclusive at 20 m', () {
      expect(classifyQuality(20), ReadingQuality.confident);
      expect(classifyQuality(20.1), ReadingQuality.marginal);
    });

    test('marginal band is inclusive at 35 m', () {
      expect(classifyQuality(35), ReadingQuality.marginal);
      expect(classifyQuality(35.1), ReadingQuality.retryOrWait);
    });

    test('unreported accuracy is never confident', () {
      expect(classifyQuality(null), ReadingQuality.unreported);
    });

    test('freshness boundary is inclusive at 15 s', () {
      expect(isUsableForPresent(15), isTrue);
      expect(isUsableForPresent(15.1), isFalse);
    });
  });

  group('geometry matches the shipped circle rule', () {
    test('equivalent for every distance/radius/accuracy combination', () {
      const radius = 100.0;
      for (final distance in <double>[0, 10, 50, 89, 90, 99, 100, 101, 110, 150, 250]) {
        for (final accuracy in <double>[0, 5, 10, 20, 35, 50, 51, 80]) {
          expect(
            verdictFor(
              signedDistanceM: radius - distance,
              accuracyM: accuracy,
            ),
            shippedVerdict(distance, radius, accuracy),
            reason: 'd=$distance a=$accuracy',
          );
        }
      }
    });

    test('null accuracy preserves the legacy distance-only rule', () {
      expect(verdictFor(signedDistanceM: 0, accuracyM: null), GeofenceVerdict.inside);
      expect(verdictFor(signedDistanceM: -0.001, accuracyM: null), GeofenceVerdict.outside);
    });

    test('no expansion: an outside point is never inside', () {
      for (final signed in <double>[-0.001, -1, -25, -200]) {
        for (final accuracy in <double>[0, 1, 10, 35, 50, 80, 500]) {
          expect(
            verdictFor(signedDistanceM: signed, accuracyM: accuracy),
            isNot(GeofenceVerdict.inside),
            reason: 'signed=$signed a=$accuracy',
          );
        }
      }
    });

    test('a crossing uncertainty region is inconclusive, not inside', () {
      expect(verdictFor(signedDistanceM: 0, accuracyM: 10), GeofenceVerdict.inconclusive);
      expect(verdictFor(signedDistanceM: 9.9, accuracyM: 10), GeofenceVerdict.inconclusive);
      expect(verdictFor(signedDistanceM: 10, accuracyM: 10), GeofenceVerdict.inside);
    });

    test('coarse fixes never produce a confident outside verdict', () {
      expect(verdictFor(signedDistanceM: -500, accuracyM: 60), GeofenceVerdict.inconclusive);
      expect(verdictFor(signedDistanceM: -500, accuracyM: 50), GeofenceVerdict.outside);
    });

    test('a positive tolerance is refused', () {
      expect(
        () => verdictFor(signedDistanceM: -1, accuracyM: 10, toleranceM: 5),
        throwsArgumentError,
      );
    });
  });

  group('grouping and aggregates', () {
    List<Sample> twoGroups() => <Sample>[
      sample(platform: 'android', device: 'Mi Note 10 Lite', accuracy: 12, fixAge: 2),
      sample(platform: 'android', device: 'Mi Note 10 Lite', accuracy: 18, fixAge: 30),
      sample(platform: 'web', device: 'Chrome', permission: 'approximate', accuracy: 40),
      sample(platform: 'web', device: 'Chrome', permission: 'approximate', accuracy: null),
    ];

    test('groups by platform/device/permission/environment, first-seen order', () {
      final groups = groupSamples(twoGroups());
      expect(groups, hasLength(2));
      expect(groups.first.platform, 'android');
      expect(groups.first.count, 2);
      expect(groups.last.permission, 'approximate');
      expect(groups.last.count, 2);
    });

    test('stale and quality counts are per-group', () {
      final android = groupSamples(twoGroups()).first;
      expect(android.staleCount, 1);
      expect(android.qualityCounts[ReadingQuality.confident], 2);

      final web = groupSamples(twoGroups()).last;
      expect(web.qualityCounts[ReadingQuality.retryOrWait], 1);
      expect(web.qualityCounts[ReadingQuality.unreported], 1);
    });

    test('freshness does not change the geometric verdict', () {
      final groups = groupSamples(<Sample>[
        sample(fixAge: 120, signedDistance: 50, accuracy: 10),
      ]);
      expect(groups.single.verdicts[GeofenceVerdict.inside], 1);
      expect(groups.single.staleCount, 1);
    });

    test('boundary-crossing is counted only for inside points within accuracy', () {
      final g = groupSamples(<Sample>[
        sample(signedDistance: 5, accuracy: 10),
        sample(signedDistance: 50, accuracy: 10),
        sample(signedDistance: -5, accuracy: 10),
      ]).single;
      expect(g.boundaryCrossingCount, 1);
    });
  });

  group('rendering', () {
    test('empty capture says so instead of inventing numbers', () {
      final md = renderMarkdown(<Sample>[]);
      expect(md, contains('_No samples captured yet._'));
    });

    test('report states the privacy rule and settings', () {
      final md = renderMarkdown(<Sample>[sample()]);
      expect(md, contains('No coordinates are recorded or printed'));
      expect(md, contains('not approved'));
      expect(md, contains('max reading age: 15 s'));
      expect(md, contains('boundary tolerance: 0.0 m'));
    });

    test('report never contains a coordinate-looking pair', () {
      final md = renderMarkdown(<Sample>[sample()]);
      expect(RegExp(r'\b3\d\.\d{3,}\b').hasMatch(md), isFalse);
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/validators.dart';
import 'package:attendance/features/attendance/offline/offline_event.dart';

/// Title and department are optional for every user (owner decision
/// 2026-12-02): the form, the offline queue and the rules all accept
/// them empty.
void main() {
  final rules = File(
    '${Directory.current.path}/firestore.rules',
  ).readAsStringSync();

  test('validators accept an empty title and department', () {
    expect(Validators.validateTitle(''), isNull);
    expect(Validators.validateTitle(null), isNull);
    expect(Validators.validateDepartment(''), isNull);
    expect(Validators.validateDepartment(null), isNull);
  });

  test('an offline event may have no department', () {
    final e = OfflineEvent.createCheckIn(
      ownerUid: 'emp-1',
      eventTime: DateTime(2026, 12, 2, 9),
      latitude: 30.05,
      longitude: 31.24,
      siteId: 'site-a',
      siteName: 'HQ',
      siteLatitude: 30.05,
      siteLongitude: 31.24,
      siteRadiusMeters: 100,
      siteCachedAtMs: 1,
      deviceId: 'android:abc',
      userName: 'Sara',
      department: '',
    );
    expect(e.department, '');
  });

  test('rules never require a non-empty title or department', () {
    expect(rules, isNot(contains("d.get('title', '').size() > 0")));
    expect(rules, isNot(contains("d.get('department', '').size() > 0")));
    expect(rules, isNot(contains("after.get('department', '').size() > 0")));
    expect(
      rules,
      isNot(contains("request.resource.data.get('department', '').size() > 0")),
    );
  });
}

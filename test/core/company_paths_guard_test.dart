import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static guards: company-owned data must never be read or written at
/// the database root. Every company collection goes through
/// `companyCollection(...)` / `companyCollectionFor(...)`.
///
/// Chat, tasks, tickets and feed are intentionally left as dead code
/// (hidden by `FeatureFlags.fullWorkspace`); the rules deny their root
/// collections, so they are exempt here.
void main() {
  final root = Directory.current.path;
  const exemptDirs = [
    'lib/core/company/',
    'lib/features/chat/',
    'lib/features/tasks/',
    'lib/features/tickets/',
    'lib/features/feed/',
  ];

  List<File> libFiles() => Directory('$root/lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .where((f) {
        final rel = f.path
            .substring(root.length + 1)
            .replaceAll(r'\', '/');
        return !exemptDirs.any(rel.startsWith);
      })
      .toList();

  test('no root company collections in lib', () {
    final bad = RegExp(
      r'\.collection\(\s*(AppConstants\.(attendanceCollection|sitesCollection|'
      r'locationRequestsCollection|faceProfilesCollection|mockAlertsCollection)|'
      r"collectionPath|AttendanceReviewCollection\.name|"
      r"'(attendance|attendance_sites|location_requests|"
      r"attendance_review_requests|faceProfiles|overtime_sessions|leave_requests|mockLocationAlerts)')\s*\)",
    );
    final offenders = <String>[];
    for (final f in libFiles()) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (bad.hasMatch(lines[i])) {
          offenders.add('${f.path.substring(root.length + 1)}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('user list queries filter by company', () {
    final start = RegExp(
      r"\.collection\(\s*(AppConstants\.usersCollection|'users')\s*\)",
    );
    final offenders = <String>[];
    for (final f in libFiles()) {
      final text = f.readAsStringSync();
      for (final m in start.allMatches(text)) {
        final end = text.indexOf(';', m.end);
        final chain = text.substring(m.end, end < 0 ? text.length : end);
        final singleDoc = chain.trimLeft().startsWith('.doc(');
        if (!singleDoc && !chain.contains("'companyIds'")) {
          final line = '\n'.allMatches(text.substring(0, m.start)).length + 1;
          offenders.add('${f.path.substring(root.length + 1)}:$line');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });

  test('storage paths start in the company folder', () {
    final rawRef = RegExp(r"\.ref\(\s*'|\.child\(\s*'attendance/");
    final offenders = <String>[];
    for (final f in libFiles()) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (rawRef.hasMatch(lines[i]) ||
            (i + 1 < lines.length &&
                lines[i].trimRight().endsWith('.ref(') &&
                lines[i + 1].trimLeft().startsWith("'"))) {
          offenders.add('${f.path.substring(root.length + 1)}:${i + 1}');
        }
      }
    }
    expect(offenders, isEmpty, reason: offenders.join('\n'));
  });
}

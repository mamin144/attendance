import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Static guards over `firestore.rules` / `storage.rules`.
///
/// Java (and so the Firebase emulator) is not available on the dev
/// machine, so these pin the structural decisions that keep the two
/// companies apart. A manual isolation check after deploy covers the
/// behaviour end to end.
void main() {
  final root = Directory.current.path;
  final rules = File('$root/firestore.rules').readAsStringSync();

  /// Text of the `match /companies/{companyId} { ... }` block.
  String companyBlock() {
    final start = rules.indexOf('match /companies/{companyId} {');
    expect(start, greaterThan(-1), reason: 'company block missing');
    var depth = 0;
    const head = 'match /companies/{companyId} ';
    for (var i = start + head.length; i < rules.length; i++) {
      if (rules[i] == '{') depth++;
      if (rules[i] == '}') depth--;
      if (depth == 0) return rules.substring(start, i + 1);
    }
    fail('unbalanced company block');
  }

  List<String> allowStatements(String text) => RegExp(
        r'allow [a-z, ]+:\s*if[\s\S]*?;',
      ).allMatches(text).map((m) => m.group(0)!).toList();

  test('every allow under companies has inCompany', () {
    final block = companyBlock();
    final allows = allowStatements(block);
    expect(allows, isNotEmpty);
    // The company document itself is owner-written / member-read.
    final missing = allows
        .where((a) => !a.contains('inCompany()'))
        .where((a) => !a.contains('isOwner()'))
        .where((a) => !RegExp(r'if\s+false;').hasMatch(a))
        .toList();
    expect(missing, isEmpty, reason: missing.join('\n---\n'));
  });

  test('company data paths live inside the company block', () {
    final block = companyBlock();
    for (final name in [
      'attendance',
      'attendance_sites',
      'location_requests',
      'attendance_review_requests',
      'overtime_sessions',
      'leave_requests',
      'mockLocationAlerts',
    ]) {
      expect(block, contains('match /$name/'), reason: name);
      final outside = rules.replaceFirst(block, '');
      expect(outside, isNot(contains('match /$name/')), reason: name);
    }
    expect(rules, isNot(contains('documents/attendance/')));
    expect(rules, isNot(contains('documents/attendance_review_requests/')));
  });

  test('admin cannot grant owner', () {
    expect(rules, isNot(contains("'hr', 'owner']")));
    expect(
      RegExp(r"role', null\) in \['admin', 'ceo', 'manager', 'employee', 'hr'\]")
          .allMatches(rules)
          .length,
      greaterThanOrEqualTo(2),
    );
  });

  test('companyId is protected', () {
    final fn = rules.substring(
      rules.indexOf('function touchesProtectedUserFields()'),
      rules.indexOf('function validUserCreate()'),
    );
    expect(fn, contains("('companyId' in changed)"));
    final binding = rules.substring(
      rules.indexOf('function firstBindingAllowed(uid)'),
      rules.indexOf('function validSiteData()'),
    );
    expect(binding, contains("after.get('companyId', null) == before.get('companyId', null)"));
  });

  test('user creation is pinned to the creator company', () {
    final users = rules.substring(
      rules.indexOf('match /users/{uid} {'),
      rules.indexOf('match /companies/{companyId} {'),
    );
    expect(users, contains('request.resource.data.companyId == myCompany()'));
    expect(users, contains("resource.data.get('companyId', null) == myCompany()"));
  });

  test('admin without a company cannot edit company-less docs or the owner',
      () {
    final users = rules.substring(
      rules.indexOf('match /users/{uid} {'),
      rules.indexOf('match /companies/{companyId} {'),
    );
    final update = users.substring(users.indexOf('allow update:'));
    expect(update, contains('myCompany() != null'));
    expect(update, contains("resource.data.get('role', '') != 'owner'"));
  });

  test('storage: only the photo owner writes, nobody deletes', () {
    final storage = File('$root/storage.rules').readAsStringSync();
    expect(
      storage,
      contains('match /companies/{companyId}/attendance/{uid}/{rest=**}'),
    );
    expect(storage, contains('uid == request.auth.uid'));
    expect(storage, contains('allow delete: if false;'));
  });

  test('only the owner writes the app-wide update floor', () {
    final i = rules.indexOf('match /system/{docId} {');
    expect(i, greaterThan(-1));
    final block = rules.substring(i, rules.indexOf('\n    }', i));
    expect(block, contains("allow write: if docId == 'app_version' && isOwner();"));
  });

  test('unused root collections are closed', () {
    for (final name in ['tasks', 'tickets', 'posts', 'channels', 'faceProfiles']) {
      final i = rules.indexOf('match /$name/');
      expect(i, greaterThan(-1), reason: name);
      final stmt = rules.substring(i, rules.indexOf('\n    }', i));
      expect(stmt, contains('if false;'), reason: name);
    }
  });

  test('storage rules only allow companies paths', () {
    final storage = File('$root/storage.rules').readAsStringSync();
    expect(storage, contains('match /companies/{companyId}/attendance/{uid}/{rest=**}'));
    final allows = allowStatements(storage);
    expect(allows.length, greaterThanOrEqualTo(2));
    for (final a in allows.where((a) => !a.contains('if false;'))) {
      expect(a, contains('inCompany(companyId)'));
    }
  });
}

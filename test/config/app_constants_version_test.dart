import 'dart:io';

import 'package:attendance/core/config/constants.dart';
import 'package:flutter_test/flutter_test.dart';

/// The fallback version constants must mirror pubspec's `version:`, or a
/// PackageInfo failure would make a current build look older than it is to
/// the update gate and to the rules' minimumBuild check.
void main() {
  test('fallback version constants match pubspec version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final match =
        RegExp(r'^version:\s*([0-9.]+)\+(\d+)', multiLine: true).firstMatch(pubspec)!;
    expect(AppConstants.appVersion, match.group(1));
    expect(AppConstants.appBuildNumber, int.parse(match.group(2)!));
  });
}

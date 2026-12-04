import 'package:attendance/features/attendance/cubit/attendance_cubit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

/// On the web "denied" from the permission query only means the browser
/// has not asked yet ("prompt"). Asking through the plugin starts a
/// position read with no time limit (minutes indoors on an iPhone), so
/// the punch's own bounded read does the asking instead.
void main() {
  test('web: not asked yet is not a refusal', () {
    expect(
      AttendanceCubit.webPermission(LocationPermission.denied),
      LocationPermission.unableToDetermine,
    );
  });

  test('web: a real refusal is kept', () {
    expect(
      AttendanceCubit.webPermission(LocationPermission.deniedForever),
      LocationPermission.deniedForever,
    );
    expect(
      AttendanceCubit.webPermission(LocationPermission.whileInUse),
      LocationPermission.whileInUse,
    );
  });
}

import 'package:geolocator/geolocator.dart';

/// Mock Geolocator for testing without real GPS
/// Simulates different location scenarios
class MockGeolocator {
  static bool _debugMode = true;

  // Default office coordinates (Cairo)
  static const double officeLatitude = 30.0507;
  static const double officeLongitude = 31.2489;

  // Offset for "outside office" simulation (~500m away)
  static const double outsideOffsetLatitude = 0.005;
  static const double outsideOffsetLongitude = 0.005;

  /// Get position at office (within 100m radius)
  static Future<Position> getPositionAtOffice() async {
    if (_debugMode) print('🧪 [MOCK] Getting position AT OFFICE');

    await Future.delayed(const Duration(milliseconds: 500));

    final position = Position(
      latitude: officeLatitude,
      longitude: officeLongitude,
      timestamp: DateTime.now(),
      accuracy: 15.0, // 15m accuracy
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
      headingAccuracy: 0.0,
    );

    if (_debugMode) {
      print('✅ [MOCK] Position obtained:');
      print('   Lat: ${position.latitude}, Long: ${position.longitude}');
      print('   Distance from office: 0m (At Office)');
    }

    return position;
  }

  /// Get position outside office (~500m away)
  static Future<Position> getPositionOutsideOffice() async {
    if (_debugMode) print('🧪 [MOCK] Getting position OUTSIDE OFFICE');

    await Future.delayed(const Duration(milliseconds: 500));

    final position = Position(
      latitude: officeLatitude + outsideOffsetLatitude,
      longitude: officeLongitude + outsideOffsetLongitude,
      timestamp: DateTime.now(),
      accuracy: 15.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
      headingAccuracy: 0.0,
    );

    if (_debugMode) {
      print('✅ [MOCK] Position obtained:');
      print('   Lat: ${position.latitude}, Long: ${position.longitude}');
      print('   Distance from office: ~500m (Outside Office)');
    }

    return position;
  }

  /// Stream of positions at office
  /// Emits new position every 5 seconds
  static Stream<Position> watchPositionAtOffice() async* {
    if (_debugMode) print('🧪 [MOCK] Starting position stream AT OFFICE');

    while (true) {
      await Future.delayed(const Duration(seconds: 5));
      final position = await getPositionAtOffice();
      if (_debugMode) {
        print('📡 [MOCK] Position stream update: ${position.latitude}');
      }
      yield position;
    }
  }

  /// Stream of positions outside office
  static Stream<Position> watchPositionOutsideOffice() async* {
    if (_debugMode) print('🧪 [MOCK] Starting position stream OUTSIDE OFFICE');

    while (true) {
      await Future.delayed(const Duration(seconds: 5));
      final position = await getPositionOutsideOffice();
      if (_debugMode) {
        print('📡 [MOCK] Position stream update: ${position.latitude}');
      }
      yield position;
    }
  }

  /// Mock permission request - always returns granted
  static Future<LocationPermission> requestPermission() async {
    if (_debugMode) print('🧪 [MOCK] Location permission requested');
    await Future.delayed(const Duration(milliseconds: 300));
    if (_debugMode) print('✅ [MOCK] Permission granted');
    return LocationPermission.whileInUse;
  }

  /// Enable/disable debug logging
  static void setDebugMode(bool enabled) {
    _debugMode = enabled;
  }

  // ------------------------------------------------------------------
  // Phase 2 test helpers. Production code must NEVER use MockGeolocator
  // as a location provider; these exist only for unit/widget tests that
  // inject positions explicitly (see AttendanceCubit.positionProvider).
  // ------------------------------------------------------------------

  /// Build a synthetic position at exact coordinates (synchronous).
  ///
  /// [isMocked] mirrors `Position.isMocked` so WP-01 tests can model a
  /// platform-reported simulated fix without real GPS.
  static Position positionAt(
    double latitude,
    double longitude, {
    double accuracy = 15.0,
    bool isMocked = false,
  }) {
    return Position(
      latitude: latitude,
      longitude: longitude,
      timestamp: DateTime.now(),
      accuracy: accuracy,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
      headingAccuracy: 0.0,
      isMocked: isMocked,
    );
  }

  /// Async variant matching the [PositionProvider] shape.
  static Future<Position> getPositionNear(
    double latitude,
    double longitude, {
    double accuracy = 15.0,
  }) async {
    await Future.delayed(const Duration(milliseconds: 50));
    return positionAt(latitude, longitude, accuracy: accuracy);
  }

  /// Position offset from a base point (e.g. outside every site radius,
  /// or simulating GPS drift near a boundary).
  static Position positionOffsetFrom({
    required double baseLatitude,
    required double baseLongitude,
    required double offsetLatitude,
    required double offsetLongitude,
    double accuracy = 15.0,
  }) {
    return positionAt(
      baseLatitude + offsetLatitude,
      baseLongitude + offsetLongitude,
      accuracy: accuracy,
    );
  }

  /// Get random position between office and outside
  /// Useful for testing edge cases
  static Future<Position> getRandomPosition({bool nearOffice = true}) async {
    if (_debugMode) {
      print('🧪 [MOCK] Getting random position (nearOffice: $nearOffice)');
    }

    await Future.delayed(const Duration(milliseconds: 500));

    double lat, lon;

    if (nearOffice) {
      // Within 50m of office
      lat =
          officeLatitude +
          ((-0.0002 + 0.0004) *
              (DateTime.now().millisecondsSinceEpoch % 100) /
              100);
      lon =
          officeLongitude +
          ((-0.0002 + 0.0004) *
              (DateTime.now().millisecondsSinceEpoch % 100) /
              100);
    } else {
      // Further than 100m
      lat =
          officeLatitude +
          (0.002 + 0.005 * (DateTime.now().millisecondsSinceEpoch % 100) / 100);
      lon =
          officeLongitude +
          (0.002 + 0.005 * (DateTime.now().millisecondsSinceEpoch % 100) / 100);
    }

    final position = Position(
      latitude: lat,
      longitude: lon,
      timestamp: DateTime.now(),
      accuracy: 15.0,
      altitude: 0.0,
      altitudeAccuracy: 0.0,
      heading: 0.0,
      speed: 0.0,
      speedAccuracy: 0.0,
      headingAccuracy: 0.0,
    );

    if (_debugMode) {
      print('✅ [MOCK] Random position: Lat: $lat, Long: $lon');
    }

    return position;
  }
}

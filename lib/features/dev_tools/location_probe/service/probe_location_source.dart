/// Debug-only location reader for the Location Probe.
///
/// Reads **one fresh fix per call** through geolocator and converts it into a
/// coordinate-free [ProbeSample]. It deliberately does not:
///
/// - call `getLastKnownPosition` (a cached fix is not evidence of "present");
/// - touch Firebase, Firestore, HTTP, or any API;
/// - call `AttendanceService`, `SiteService`, or any attendance path.
///
/// Android is the only platform that reports a mock-location signal; on web,
/// iOS, and desktop the probe records `null` ("platform reports nothing")
/// rather than implying the fix is genuine.
library;

import 'dart:async';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:attendance/features/dev_tools/location_probe/model/probe_geometry.dart';
import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

/// Result of one read attempt, already coordinate-free.
class ProbeReadResult {
  const ProbeReadResult({
    required this.outcome,
    required this.permission,
    this.accuracyM,
    this.fixAgeS,
    this.timeToFixS,
    this.errorMeters,
    this.mockSignal,
    this.failureReason,
  });

  final ProbeOutcome outcome;
  final ProbePermission permission;
  final double? accuracyM;
  final double? fixAgeS;
  final double? timeToFixS;
  final double? errorMeters;
  final bool? mockSignal;

  /// Short, coordinate-free explanation for a non-success outcome.
  final String? failureReason;
}

/// Seam so the cubit can be tested without a platform channel.
abstract class ProbeLocationSource {
  Future<ProbeReadResult> readOnce({
    double? referenceLatitude,
    double? referenceLongitude,
  });

  /// OS version on mobile, browser name + version on web, empty when the
  /// platform exposes nothing usable.
  Future<String> platformVersionLabel();
}

class GeolocatorProbeLocationSource implements ProbeLocationSource {
  const GeolocatorProbeLocationSource({
    this.perReadTimeout = const Duration(seconds: 10),
  });

  /// Caller-side budget for one read. Mirrors the attendance path's
  /// per-read timeout so the probe measures the same wait a user experiences.
  final Duration perReadTimeout;

  @override
  Future<String> platformVersionLabel() async {
    try {
      if (kIsWeb) {
        final info = await DeviceInfoPlugin().webBrowserInfo;
        return browserLabel(
          browserName: info.browserName.name,
          userAgent: info.userAgent ?? '',
        );
      }
      // OS version only. The device model is deliberately not collected:
      // a version string is not an identifier, a model plus app version on
      // a tiny team is much closer to one.
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          final info = await DeviceInfoPlugin().androidInfo;
          return info.version.release;
        case TargetPlatform.iOS:
          final info = await DeviceInfoPlugin().iosInfo;
          return info.systemVersion;
        default:
          return '';
      }
    } catch (_) {
      // Version enrichment is optional; never fail a reading over it.
      return '';
    }
  }

  @override
  Future<ProbeReadResult> readOnce({
    double? referenceLatitude,
    double? referenceLongitude,
  }) async {
    final requestedAt = DateTime.now();
    final permission = await _ensurePermission();
    if (permission == ProbePermission.denied ||
        permission == ProbePermission.deniedForever) {
      return ProbeReadResult(
        outcome: ProbeOutcome.permissionDenied,
        permission: permission,
        failureReason: 'location permission not granted',
      );
    }

    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
      ).timeout(perReadTimeout);
      final completedAt = DateTime.now();

      final hasReference =
          referenceLatitude != null && referenceLongitude != null;
      final errorMeters = hasReference
          ? distanceMeters(
              fromLatitude: position.latitude,
              fromLongitude: position.longitude,
              toLatitude: referenceLatitude,
              toLongitude: referenceLongitude,
            )
          : null;

      return ProbeReadResult(
        outcome: ProbeOutcome.success,
        permission: permission,
        accuracyM: position.accuracy,
        fixAgeS:
            completedAt.difference(position.timestamp).inMilliseconds / 1000.0,
        timeToFixS:
            completedAt.difference(requestedAt).inMilliseconds / 1000.0,
        errorMeters: errorMeters,
        // Only Android exposes this, and a `false` value proves nothing about
        // tampering. Elsewhere it stays null instead of pretending.
        mockSignal: _androidMockSignal(position),
      );
    } on TimeoutException {
      return ProbeReadResult(
        outcome: ProbeOutcome.timeout,
        permission: permission,
        timeToFixS: perReadTimeout.inMilliseconds / 1000.0,
        failureReason: 'no fix within ${perReadTimeout.inSeconds}s',
      );
    } on LocationServiceDisabledException {
      return ProbeReadResult(
        outcome: ProbeOutcome.servicesDisabled,
        permission: permission,
        failureReason: 'location services are off',
      );
    } catch (error) {
      // Type only: a plugin message is not worth risking in a shared log.
      return ProbeReadResult(
        outcome: ProbeOutcome.error,
        permission: permission,
        failureReason: error.runtimeType.toString(),
      );
    }
  }

  Future<ProbePermission> _ensurePermission() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      return mapPermission(permission);
    } catch (_) {
      // iOS Safari can fail the Permissions API outright; treat it as unknown
      // and let the read itself decide, exactly like the attendance path does.
      return ProbePermission.unknown;
    }
  }

  /// Pure mapping, so the permission vocabulary is testable.
  static ProbePermission mapPermission(LocationPermission permission) {
    return switch (permission) {
      LocationPermission.whileInUse => ProbePermission.whileInUse,
      LocationPermission.always => ProbePermission.always,
      LocationPermission.denied => ProbePermission.denied,
      LocationPermission.deniedForever => ProbePermission.deniedForever,
      LocationPermission.unableToDetermine => ProbePermission.unknown,
    };
  }
}

bool? _androidMockSignal(Position position) {
  if (kIsWeb) return null;
  if (defaultTargetPlatform != TargetPlatform.android) return null;
  return position.isMocked;
}

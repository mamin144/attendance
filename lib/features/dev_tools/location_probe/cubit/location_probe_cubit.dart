import 'dart:async';
import 'dart:math';

import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:attendance/features/dev_tools/location_probe/service/probe_location_source.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

part 'location_probe_state.dart';

/// Drives one bounded measurement run of the debug Location Probe.
///
/// Contract (owner-mandated):
///
/// - starts only when the tester calls [start];
/// - stops after [maxReadings] readings or [window], whichever comes first;
/// - reads a **fresh** fix each time and never a cached last position;
/// - holds the tester's reference point in private fields only, so the
///   coordinates never reach [LocationProbeState], a log, or an export —
///   only the computed `errorMeters`;
/// - touches no Firebase, API, employee account, or attendance code path.
///
/// [now] and [delay] are injectable so the reading limit, the window, and the
/// manual stop are testable without real time passing.
class LocationProbeCubit extends Cubit<LocationProbeState> {
  LocationProbeCubit({
    ProbeLocationSource? source,
    this.maxReadings = 10,
    this.window = const Duration(seconds: 30),
    this.spacing = const Duration(seconds: 2),
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
  }) : _source = source ?? const GeolocatorProbeLocationSource(),
       _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed,
       super(
         LocationProbeState(
           status: LocationProbeStatus.idle,
           sessionId: _newSessionId(),
           samples: const <ProbeSample>[],
           platform: _platformLabel(),
           maxReadings: maxReadings,
           windowSeconds: window.inSeconds,
         ),
       );

  final ProbeLocationSource _source;
  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;

  /// Reading cap for one run.
  final int maxReadings;

  /// Time cap for one run.
  final Duration window;

  /// Pause between reads. The platform's own fix latency sits on top.
  final Duration spacing;

  // Private on purpose: these are the only copies of a coordinate that
  // exist, and they die with the cubit.
  double? _referenceLatitude;
  double? _referenceLongitude;

  /// Bumped on every start/stop/reset so an in-flight read can never append
  /// to a run that has already ended.
  int _runToken = 0;

  /// True while a run should keep looping.
  bool _running = false;

  /// 8 random bytes, hex. Not derived from anything about the device.
  static String _newSessionId() {
    final random = Random.secure();
    return List<String>.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  static String _platformLabel() {
    if (kIsWeb) return 'web';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => 'android',
      TargetPlatform.iOS => 'ios',
      TargetPlatform.macOS => 'macos',
      TargetPlatform.windows => 'windows',
      TargetPlatform.linux => 'linux',
      TargetPlatform.fuchsia => 'fuchsia',
    };
  }

  /// Records the reference point for the next run.
  ///
  /// The numbers are validated and then kept privately. Rejects impossible
  /// coordinates instead of silently computing a nonsense `errorMeters`.
  void configureReference({required double latitude, required double longitude}) {
    if (latitude.isNaN ||
        longitude.isNaN ||
        latitude < -90 ||
        latitude > 90 ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError('reference point is out of range');
    }
    _referenceLatitude = latitude;
    _referenceLongitude = longitude;
    if (!isClosed) {
      emit(state.copyWith(referenceConfigured: true));
    }
  }

  /// Forgets the reference point. `errorMeters` stays empty afterwards.
  void clearReference() {
    _referenceLatitude = null;
    _referenceLongitude = null;
    if (!isClosed) {
      emit(state.copyWith(referenceConfigured: false));
    }
  }

  void setEnvironment(ProbeEnvironment environment) {
    if (state.isRunning) return;
    emit(state.copyWith(environment: environment));
  }

  /// Runs one bounded measurement. No-op if a run is already in progress.
  Future<void> start() async {
    if (state.isRunning) return;

    final token = ++_runToken;
    _running = true;
    emit(
      state.copyWith(
        status: LocationProbeStatus.running,
        samples: const <ProbeSample>[],
        stopReason: ProbeStopReason.none,
        // A stale version label from a previous run must not leak forward.
        platformVersion: '',
      ),
    );

    final version = await _source.platformVersionLabel();
    if (_isDone(token)) return;
    emit(state.copyWith(platformVersion: version));

    final startedAt = _now();
    var taken = 0;

    while (taken < maxReadings) {
      if (_isDone(token)) return;
      if (_now().difference(startedAt) >= window) {
        _finish(token, ProbeStopReason.window);
        return;
      }

      final result = await _source.readOnce(
        referenceLatitude: _referenceLatitude,
        referenceLongitude: _referenceLongitude,
      );
      if (_isDone(token)) return;

      final sample = ProbeSample(
        platform: state.platform,
        platformVersion: version,
        permission: result.permission,
        outcome: result.outcome,
        accuracyM: result.accuracyM,
        fixAgeS: result.fixAgeS,
        timeToFixS: result.timeToFixS,
        errorMeters: result.errorMeters,
        mockSignal: result.mockSignal,
        note: result.failureReason,
      );
      emit(state.copyWith(samples: [...state.samples, sample]));
      taken++;

      // A refused permission or switched-off service will not heal by
      // waiting; stop and say why instead of burning the whole window.
      if (result.outcome == ProbeOutcome.permissionDenied) {
        _finish(token, ProbeStopReason.permissionDenied);
        return;
      }
      if (result.outcome == ProbeOutcome.servicesDisabled) {
        _finish(token, ProbeStopReason.servicesDisabled);
        return;
      }
      if (taken >= maxReadings) {
        _finish(token, ProbeStopReason.limit);
        return;
      }

      final remaining = window - _now().difference(startedAt);
      if (remaining <= Duration.zero) {
        _finish(token, ProbeStopReason.window);
        return;
      }
      await _delay(spacing < remaining ? spacing : remaining);
      if (_isDone(token)) return;
    }

    _finish(token, ProbeStopReason.limit);
  }

  /// Stops the active run immediately. An in-flight read is discarded.
  void stop({ProbeStopReason reason = ProbeStopReason.manual}) {
    if (!state.isRunning) return;
    _finish(_runToken, reason);
  }

  /// Clears the current readings so a new run starts clean.
  void reset() {
    if (state.isRunning) return;
    _runToken++;
    _running = false;
    emit(
      state.copyWith(
        status: LocationProbeStatus.idle,
        samples: const <ProbeSample>[],
        stopReason: ProbeStopReason.none,
      ),
    );
  }

  /// Coordinate-free CSV for a manual, tester-initiated copy. Null while a
  /// run is still in progress, or when nothing has been measured.
  String? exportCsv() {
    if (state.isRunning || state.samples.isEmpty) return null;
    return probeExportCsv(
      sessionId: state.sessionId,
      samples: state.samples,
      environment: state.environment.name,
    );
  }

  /// Coordinate-free JSON for a manual, tester-initiated copy.
  String? exportJson() {
    if (state.isRunning || state.samples.isEmpty) return null;
    return probeExportJson(
      sessionId: state.sessionId,
      samples: state.samples,
      environment: state.environment.name,
    );
  }

  bool _isDone(int token) => isClosed || !_running || token != _runToken;

  void _finish(int token, ProbeStopReason reason) {
    if (isClosed || token != _runToken || !_running) return;
    _running = false;
    _runToken++;
    emit(
      state.copyWith(status: LocationProbeStatus.finished, stopReason: reason),
    );
  }
}

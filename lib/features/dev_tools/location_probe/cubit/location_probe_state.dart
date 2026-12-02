part of 'location_probe_cubit.dart';

/// Lifecycle of one probe run.
enum LocationProbeStatus { idle, running, finished }

/// Why a run stopped.
enum ProbeStopReason {
  none,

  /// Reached the reading limit.
  limit,

  /// Reached the time window.
  window,

  /// The tester pressed Stop.
  manual,

  /// The app left the foreground; the probe never reads in the background.
  background,

  /// Location permission was refused; no further reads are attempted.
  permissionDenied,

  /// Platform location services are off.
  servicesDisabled,
}

/// Where the tester is measuring. Test metadata only: it never changes what
/// the probe records, it only lets the aggregates be separated later.
enum ProbeEnvironment { indoors, outdoors, urban }

/// State of the debug Location Probe.
///
/// Intentionally holds **no coordinates**: the reference point the tester
/// types in lives only inside the cubit as a private field, so no computed
/// state, log line, or dump can carry it. [referenceConfigured] only says
/// whether `errorMeters` will be recorded.
class LocationProbeState extends Equatable {
  const LocationProbeState({
    required this.status,
    required this.sessionId,
    required this.samples,
    this.platform = '',
    this.platformVersion = '',
    this.stopReason = ProbeStopReason.none,
    this.referenceConfigured = false,
    this.environment = ProbeEnvironment.outdoors,
    this.maxReadings = 10,
    this.windowSeconds = 30,
  });

  final LocationProbeStatus status;

  /// Random, temporary, session-scoped. Never a device or account id.
  final String sessionId;

  final List<ProbeSample> samples;

  /// `android` | `ios` | `web` | ...
  final String platform;

  /// OS version on mobile, browser name + version on web; empty when the
  /// platform exposes nothing usable.
  final String platformVersion;

  final ProbeStopReason stopReason;

  final bool referenceConfigured;
  final ProbeEnvironment environment;
  final int maxReadings;
  final int windowSeconds;

  bool get isRunning => status == LocationProbeStatus.running;
  bool get hasSamples => samples.isNotEmpty;

  LocationProbeState copyWith({
    LocationProbeStatus? status,
    List<ProbeSample>? samples,
    String? platform,
    String? platformVersion,
    ProbeStopReason? stopReason,
    bool? referenceConfigured,
    ProbeEnvironment? environment,
  }) {
    return LocationProbeState(
      status: status ?? this.status,
      sessionId: sessionId,
      samples: samples ?? this.samples,
      platform: platform ?? this.platform,
      platformVersion: platformVersion ?? this.platformVersion,
      stopReason: stopReason ?? this.stopReason,
      referenceConfigured: referenceConfigured ?? this.referenceConfigured,
      environment: environment ?? this.environment,
      maxReadings: maxReadings,
      windowSeconds: windowSeconds,
    );
  }

  @override
  List<Object?> get props => [
    status,
    sessionId,
    samples,
    platform,
    platformVersion,
    stopReason,
    referenceConfigured,
    environment,
    maxReadings,
    windowSeconds,
  ];
}

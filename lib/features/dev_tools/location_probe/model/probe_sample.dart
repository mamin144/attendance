/// One measured reading from the debug Location Probe, plus its export forms.
///
/// Privacy contract (owner-mandated): this type has **no latitude/longitude
/// field at all**. A reading keeps only the horizontal accuracy, the fix age,
/// the time to first fix, the distance from the tester's locally typed
/// reference point (a number), the permission state, the platform label, the
/// outcome, and — on Android only — whether the platform itself flagged the
/// fix as simulated. Coordinates stay inside the service call and are never
/// stored, printed, or exported.
library;

/// Outcome of one requested reading.
enum ProbeOutcome {
  /// A fix was returned.
  success,

  /// No fix inside the per-read budget.
  timeout,

  /// Location permission is denied (or permanently denied).
  permissionDenied,

  /// Platform location services are switched off.
  servicesDisabled,

  /// Plugin or platform error.
  error,
}

/// Permission state exactly as the platform reports it.
///
/// `whileInUse`/`always` do **not** tell us whether the grant is precise or
/// approximate: geolocator 9 exposes no such distinction. The probe records
/// what it is given and never guesses, so a cell labelled `whileInUse` may
/// still have been an approximate grant.
enum ProbePermission { whileInUse, always, denied, deniedForever, unknown }

/// One reading.
class ProbeSample {
  const ProbeSample({
    required this.platform,
    required this.platformVersion,
    required this.permission,
    required this.outcome,
    this.accuracyM,
    this.fixAgeS,
    this.timeToFixS,
    this.errorMeters,
    this.mockSignal,
    this.note,
  });

  /// `android` | `ios` | `web` | `windows` | ...
  final String platform;

  /// Browser name plus version on web; empty when not applicable.
  final String platformVersion;

  final ProbePermission permission;
  final ProbeOutcome outcome;

  /// Horizontal accuracy in metres as reported; null when unreported.
  final double? accuracyM;

  /// Seconds between the fix timestamp and the moment it was read.
  final double? fixAgeS;

  /// Seconds from "start reading" to the returned fix.
  final double? timeToFixS;

  /// Distance in metres from the reference point the tester typed in.
  ///
  /// Null when no reference point was entered — the probe never invents one.
  final double? errorMeters;

  /// `true` = the platform flagged the fix as simulated (Android only).
  /// `false` = the platform explicitly reported a non-simulated fix.
  /// `null` = the platform exposes no such signal (web, iOS, desktop), which
  /// proves nothing either way and must never be reported as "real".
  final bool? mockSignal;

  /// Free text. Rejected at export if it looks like coordinates.
  final String? note;

  Map<String, String> toCsvRow({
    required String sessionId,
    required String environment,
  }) => <String, String>{
    'session_id': sessionId,
    'platform': platform,
    'platform_version': platformVersion,
    'permission': permission.name,
    'environment': environment,
    'accuracy_m': accuracyM?.toString() ?? '',
    'fix_age_s': fixAgeS?.toString() ?? '',
    'time_to_fix_s': timeToFixS?.toString() ?? '',
    'error_meters': errorMeters?.toString() ?? '',
    'outcome': outcome.name,
    'mock_signal': switch (mockSignal) {
      true => 'yes',
      false => 'no',
      null => '',
    },
    'note': note ?? '',
  };

  Map<String, Object?> toJson() => <String, Object?>{
    'platform': platform,
    'platform_version': platformVersion,
    'permission': permission.name,
    'accuracy_m': accuracyM,
    'fix_age_s': fixAgeS,
    'time_to_fix_s': timeToFixS,
    'error_meters': errorMeters,
    'outcome': outcome.name,
    'mock_signal': mockSignal,
    'note': note,
  };
}

/// Fixed column order for the CSV export.
const List<String> probeCsvColumns = <String>[
  'session_id',
  'platform',
  'platform_version',
  'permission',
  'environment',
  'accuracy_m',
  'fix_age_s',
  'time_to_fix_s',
  'error_meters',
  'outcome',
  'mock_signal',
  'note',
];

/// Header comment that travels with every export.
const String probeExportBanner =
    'debug Location Probe export - no coordinates are stored in this file';

/// Refuses a note that looks like a coordinate pair, so an accidental paste
/// cannot leak a location into a file that leaves the device.
void _rejectCoordinateLikeNote(String? note) {
  if (note == null) return;
  final matches = RegExp(
    r'-?\d{1,3}\.\d{4,}',
  ).allMatches(note).toList();
  if (matches.length >= 2) {
    throw FormatException(
      'note appears to contain coordinates; remove them before exporting',
    );
  }
}

String _csvEscape(String value) {
  if (value.contains(',') || value.contains('"') || value.contains('\n')) {
    return '"${value.replaceAll('"', '""')}"';
  }
  return value;
}

/// Manual, on-device export only. Nothing here writes to disk or network; the
/// caller decides when to hand the text to the clipboard.
String probeExportCsv({
  required String sessionId,
  required List<ProbeSample> samples,
  required String environment,
}) {
  final buffer = StringBuffer()
    ..writeln('# $probeExportBanner')
    ..writeln(probeCsvColumns.join(','));
  for (final sample in samples) {
    _rejectCoordinateLikeNote(sample.note);
    final row = sample.toCsvRow(sessionId: sessionId, environment: environment);
    buffer.writeln(
      probeCsvColumns.map((column) => _csvEscape(row[column] ?? '')).join(','),
    );
  }
  return buffer.toString();
}

/// Manual, on-device JSON export. Aggregates nothing; keeps the readings.
String probeExportJson({
  required String sessionId,
  required List<ProbeSample> samples,
  required String environment,
}) {
  for (final sample in samples) {
    _rejectCoordinateLikeNote(sample.note);
  }
  final buffer = StringBuffer()
    ..writeln('{')
    ..writeln('  "session_id": "$sessionId",')
    ..writeln('  "environment": "$environment",')
    ..writeln('  "note": "$probeExportBanner",')
    ..writeln('  "samples": [');
  for (var i = 0; i < samples.length; i++) {
    final json = samples[i].toJson().entries
        .map((e) => '"${e.key}": ${_jsonValue(e.value)}')
        .join(', ');
    buffer.writeln('    {$json}${i == samples.length - 1 ? '' : ','}');
  }
  buffer
    ..writeln('  ]')
    ..writeln('}');
  return buffer.toString();
}

String _jsonValue(Object? value) {
  if (value == null) return 'null';
  if (value is num) return value.toString();
  if (value is bool) return value.toString();
  return '"${value.toString().replaceAll('"', '\\"')}"';
}

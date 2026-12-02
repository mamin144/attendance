/// Pure-Dart measurement maths for the Phase B location baseline.
///
/// Deliberately contains no Flutter, no Firebase, no network, and no file
/// access: it classifies captured samples and renders aggregate statistics.
///
/// Privacy design: a sample never carries a latitude/longitude. It carries a
/// **signed distance to the geofence boundary** (positive = inside), which is
/// the only geometric quantity a verdict needs. This keeps absolute
/// coordinates out of logs, CSVs, and version control while still allowing
/// every accuracy/verdict question to be answered.
library;

import 'dart:convert';

/// Test settings proposed by the owner for Phase B measurement.
///
/// These are **not** approved production policy and must not be imported by
/// app code. They exist so the harness can classify field samples and show
/// the owner what each threshold would do before anything is enforced.
///
/// Owner's provisional values (2026-11-11):
/// - confident reading: horizontal accuracy <= 20 m
/// - 20 m .. 35 m: collect more consecutive readings; do not call it confident
/// - > 35 m: retry_or_wait / inconclusive, never automatic acceptance
/// - a reading older than 15 s is not usable as a present reading
/// - boundary tolerance: 0 m (never accept a point outside the zone)
/// - radius cap: unchanged; no value is defined here on purpose
abstract final class TestSettings {
  /// At or below this accuracy a reading may be called `confident`.
  static const double confidentAccuracyM = 20.0;

  /// Above [confidentAccuracyM] and at or below this, a reading is `marginal`:
  /// gather more consecutive readings instead of deciding.
  static const double marginalAccuracyM = 35.0;

  /// A reading older than this is not usable as evidence of "present now".
  static const Duration maxFixAge = Duration(seconds: 15);

  /// Zero expansion: an uncertainty region that can cross the boundary is
  /// `inconclusive`, never `inside`.
  static const double boundaryToleranceM = 0.0;

  /// The band that ships today for a confident "outside" verdict
  /// (`SiteMatch.maxAccuracyForOutsideRejectMeters`). Read-only here; the
  /// harness compares current behaviour against the proposal, it does not
  /// change it.
  static const double currentOutsideBandM = 50.0;
}

/// Measurement-only quality class of a single captured reading.
enum ReadingQuality {
  /// Accuracy <= 20 m and fresh.
  confident,

  /// Accuracy in (20, 35] m, or unreported; gather more readings.
  marginal,

  /// Accuracy > 35 m; ask the user to retry or wait.
  retryOrWait,

  /// The platform reported no accuracy at all. Counted separately from
  /// [retryOrWait] so a silent platform is never mistaken for a coarse fix.
  unreported,
}

/// Geometric verdict of one measured point against a zone boundary.
enum GeofenceVerdict { inside, inconclusive, outside }

/// One captured reading.
///
/// All values are measurements taken on a test device with a test account.
/// [signedDistanceM] is positive inside the zone and negative outside; it is
/// derived locally at capture time and is the only location-derived number
/// that is ever written down.
class Sample {
  const Sample({
    required this.platform,
    required this.device,
    required this.permission,
    required this.environment,
    required this.accuracyM,
    required this.fixAgeS,
    required this.timeToFixS,
    required this.signedDistanceM,
    required this.radiusM,
    this.note,
  });

  /// `android` | `ios` | `web`.
  final String platform;

  /// Device model or browser name. No serial numbers, no ad ids.
  final String device;

  /// `precise` | `approximate` | `unknown`.
  final String permission;

  /// `indoors` | `outdoors` | `urban` | `vehicle` | `unknown`.
  final String environment;

  /// Reported horizontal accuracy in metres; null when unreported.
  final double? accuracyM;

  /// Seconds between the fix timestamp and the moment the reading was used.
  final double fixAgeS;

  /// Seconds from request start to the first usable fix.
  final double timeToFixS;

  /// Signed distance to the zone boundary, in metres, positive inside.
  final double signedDistanceM;

  /// Radius of the zone used at capture time (0 for polygon captures).
  final double radiusM;

  /// Free text, no personal data.
  final String? note;

  static const List<String> requiredColumns = <String>[
    'platform',
    'device',
    'permission',
    'environment',
    'accuracy_m',
    'fix_age_s',
    'time_to_fix_s',
    'signed_distance_m',
    'radius_m',
  ];

  static const List<String> optionalColumns = <String>['note'];

  Map<String, String> toRow() => <String, String>{
    'platform': platform,
    'device': device,
    'permission': permission,
    'environment': environment,
    'accuracy_m': accuracyM?.toString() ?? '',
    'fix_age_s': fixAgeS.toString(),
    'time_to_fix_s': timeToFixS.toString(),
    'signed_distance_m': signedDistanceM.toString(),
    'radius_m': radiusM.toString(),
    'note': ?note,
  };

  /// Parses one row, throwing a message that names the bad column so a
  /// malformed capture never silently becomes a statistic.
  factory Sample.fromRow(Map<String, String> row) {
    String req(String key) {
      final value = row[key];
      if (value == null || value.trim().isEmpty) {
        throw FormatException('missing required column "$key"');
      }
      return value.trim();
    }

    double num_(String key) {
      final raw = req(key);
      final parsed = double.tryParse(raw);
      if (parsed == null) {
        throw FormatException('column "$key" is not a number: "$raw"');
      }
      return parsed;
    }

    final accuracyRaw = row['accuracy_m']?.trim() ?? '';
    final accuracy = accuracyRaw.isEmpty ? null : double.tryParse(accuracyRaw);
    if (accuracyRaw.isNotEmpty && accuracy == null) {
      throw FormatException('column "accuracy_m" is not a number: "$accuracyRaw"');
    }

    final noteRaw = row['note']?.trim();

    return Sample(
      platform: req('platform'),
      device: req('device'),
      permission: req('permission'),
      environment: req('environment'),
      accuracyM: accuracy,
      fixAgeS: num_('fix_age_s'),
      timeToFixS: num_('time_to_fix_s'),
      signedDistanceM: num_('signed_distance_m'),
      radiusM: num_('radius_m'),
      note: (noteRaw == null || noteRaw.isEmpty) ? null : noteRaw,
    );
  }
}

// ---------------------------------------------------------------------------
// CSV
// ---------------------------------------------------------------------------

/// Minimal RFC-4180-ish line splitter: supports quoted fields and `""`.
List<String> splitCsvLine(String line) {
  final out = <String>[];
  final buffer = StringBuffer();
  var inQuotes = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (inQuotes) {
      if (c == '"') {
        if (i + 1 < line.length && line[i + 1] == '"') {
          buffer.write('"');
          i++;
        } else {
          inQuotes = false;
        }
      } else {
        buffer.write(c);
      }
    } else if (c == '"') {
      inQuotes = true;
    } else if (c == ',') {
      out.add(buffer.toString());
      buffer.clear();
    } else {
      buffer.write(c);
    }
  }
  out.add(buffer.toString());
  return out;
}

/// Parses a capture file.
///
/// `#` starts a comment line; blank lines are ignored. The first non-comment
/// line must be a header containing every [Sample.requiredColumns] entry.
/// Duplicate or unknown columns are rejected so a typo cannot skew a report.
List<Sample> parseSamples(String csv) {
  final lines = const LineSplitter().convert(csv).map(
    (l) => l.startsWith('\uFEFF') ? l.substring(1) : l,
  );

  List<String>? header;
  final samples = <Sample>[];
  var lineNumber = 0;

  for (final rawLine in lines) {
    lineNumber++;
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;

    final cells = splitCsvLine(rawLine);
    if (header == null) {
      final headerCells = cells.map((c) => c.trim()).toList();
      header = headerCells;
      final missing = Sample.requiredColumns
          .where((c) => !headerCells.contains(c))
          .toList();
      if (missing.isNotEmpty) {
        throw FormatException('header is missing columns: ${missing.join(', ')}');
      }
      final duplicates = headerCells
          .where((c) => headerCells.where((x) => x == c).length > 1)
          .toSet();
      if (duplicates.isNotEmpty) {
        throw FormatException('duplicate columns: ${duplicates.join(', ')}');
      }
      final allowed = <String>{
        ...Sample.requiredColumns,
        ...Sample.optionalColumns,
      };
      final unknown = headerCells.where((c) => !allowed.contains(c)).toList();
      if (unknown.isNotEmpty) {
        throw FormatException('unknown columns: ${unknown.join(', ')}');
      }
      continue;
    }

    if (cells.length != header.length) {
      throw FormatException(
        'line $lineNumber has ${cells.length} cells, header has ${header.length}',
      );
    }

    final row = <String, String>{
      for (var i = 0; i < header.length; i++) header[i]: cells[i],
    };
    try {
      samples.add(Sample.fromRow(row));
    } on FormatException catch (e) {
      throw FormatException('line $lineNumber: ${e.message}');
    }
  }

  if (header == null) {
    throw FormatException('capture file has no header row');
  }
  return samples;
}

// ---------------------------------------------------------------------------
// Classification
// ---------------------------------------------------------------------------

/// Quality class under the owner's provisional test settings.
ReadingQuality classifyQuality(double? accuracyM) {
  if (accuracyM == null) return ReadingQuality.unreported;
  if (accuracyM <= TestSettings.confidentAccuracyM) {
    return ReadingQuality.confident;
  }
  if (accuracyM <= TestSettings.marginalAccuracyM) {
    return ReadingQuality.marginal;
  }
  return ReadingQuality.retryOrWait;
}

/// Whether a reading is fresh enough to prove "present now".
bool isUsableForPresent(double fixAgeS) =>
    fixAgeS <= TestSettings.maxFixAge.inSeconds;

/// Geometric verdict for one point.
///
/// Equivalent to the shipped circle rule when [accuracyM] is present:
/// `distance + accuracy <= radius` is the same as
/// `signedDistance >= accuracy`. A negative [toleranceM] would tighten the
/// zone; a positive one would accept an outside point, which the owner
/// forbids, so it is refused.
GeofenceVerdict verdictFor({
  required double signedDistanceM,
  required double? accuracyM,
  double outsideBandM = TestSettings.currentOutsideBandM,
  double toleranceM = TestSettings.boundaryToleranceM,
}) {
  if (toleranceM > 0) {
    throw ArgumentError.value(
      toleranceM,
      'toleranceM',
      'positive tolerance would accept a point outside the zone',
    );
  }
  final effective = signedDistanceM + toleranceM;

  if (accuracyM == null) {
    // Legacy distance-only rule, preserved exactly.
    return effective >= 0 ? GeofenceVerdict.inside : GeofenceVerdict.outside;
  }
  if (effective >= accuracyM) return GeofenceVerdict.inside;
  if (-effective > accuracyM && accuracyM <= outsideBandM) {
    return GeofenceVerdict.outside;
  }
  return GeofenceVerdict.inconclusive;
}

// ---------------------------------------------------------------------------
// Statistics
// ---------------------------------------------------------------------------

/// Linear-interpolated percentile over an already-sorted list.
double percentileSorted(List<double> sorted, double p) {
  if (sorted.isEmpty) throw ArgumentError('percentile of empty list');
  if (p < 0 || p > 1) throw ArgumentError.value(p, 'p', 'must be 0..1');
  if (sorted.length == 1) return sorted.first;
  final position = (sorted.length - 1) * p;
  final lower = position.floor();
  final upper = position.ceil();
  if (lower == upper) return sorted[lower];
  final fraction = position - lower;
  return sorted[lower] + (sorted[upper] - sorted[lower]) * fraction;
}

/// Convenience wrapper that sorts a copy.
double percentileOf(List<double> values, double p) {
  final sorted = [...values]..sort();
  return percentileSorted(sorted, p);
}

/// Aggregate statistics for one platform/device/permission/environment cell.
class GroupStats {
  GroupStats({
    required this.platform,
    required this.device,
    required this.permission,
    required this.environment,
    required this.samples,
  });

  final String platform;
  final String device;
  final String permission;
  final String environment;
  final List<Sample> samples;

  String get key => '$platform | $device | $permission | $environment';

  int get count => samples.length;

  List<double> get _accuracies => <double>[
    for (final s in samples)
      if (s.accuracyM != null) s.accuracyM!,
  ];

  List<double> get _ages => <double>[for (final s in samples) s.fixAgeS];

  List<double> get _timesToFix => <double>[
    for (final s in samples) s.timeToFixS,
  ];

  double? _pct(List<double> values, double p) =>
      values.isEmpty ? null : percentileOf(values, p);

  double? get accuracyP50 => _pct(_accuracies, 0.50);
  double? get accuracyP90 => _pct(_accuracies, 0.90);
  double? get accuracyP95 => _pct(_accuracies, 0.95);
  double? get timeToFixP50 => _pct(_timesToFix, 0.50);
  double? get timeToFixP90 => _pct(_timesToFix, 0.90);
  double? get timeToFixP95 => _pct(_timesToFix, 0.95);
  double? get fixAgeP90 => _pct(_ages, 0.90);

  int get staleCount => samples.where((s) => !isUsableForPresent(s.fixAgeS)).length;

  Map<ReadingQuality, int> get qualityCounts {
    final counts = <ReadingQuality, int>{
      for (final q in ReadingQuality.values) q: 0,
    };
    for (final s in samples) {
      final quality = classifyQuality(s.accuracyM);
      counts[quality] = counts[quality]! + 1;
    }
    return counts;
  }

  /// Verdict distribution under the shipped geometry rule (50 m outside band,
  /// zero tolerance). Freshness is reported separately as `staleCount`
  /// because it is a separate axis, not a geometry change.
  Map<GeofenceVerdict, int> get verdicts {
    final counts = <GeofenceVerdict, int>{
      for (final v in GeofenceVerdict.values) v: 0,
    };
    for (final s in samples) {
      final verdict = verdictFor(
        signedDistanceM: s.signedDistanceM,
        accuracyM: s.accuracyM,
        outsideBandM: TestSettings.currentOutsideBandM,
      );
      counts[verdict] = counts[verdict]! + 1;
    }
    return counts;
  }

  /// True when at least one sample sits inside the zone boundary but within
  /// its own accuracy radius, i.e. the uncertainty region crosses the edge.
  int get boundaryCrossingCount => samples.where((s) {
    final a = s.accuracyM;
    if (a == null) return false;
    return s.signedDistanceM >= 0 && s.signedDistanceM < a;
  }).length;
}

/// Groups samples by the four discriminator columns, preserving first-seen
/// order so a report reads like the capture session.
List<GroupStats> groupSamples(List<Sample> samples) {
  final order = <String>[];
  final buckets = <String, List<Sample>>{};

  for (final s in samples) {
    final key = '${s.platform}|${s.device}|${s.permission}|${s.environment}';
    if (!buckets.containsKey(key)) {
      buckets[key] = <Sample>[];
      order.add(key);
    }
    buckets[key]!.add(s);
  }

  return <GroupStats>[
    for (final key in order)
      GroupStats(
        platform: buckets[key]!.first.platform,
        device: buckets[key]!.first.device,
        permission: buckets[key]!.first.permission,
        environment: buckets[key]!.first.environment,
        samples: buckets[key]!,
      ),
  ];
}

// ---------------------------------------------------------------------------
// Rendering
// ---------------------------------------------------------------------------

String _fmt(double? value, {int decimals = 1}) =>
    value == null ? 'n/a' : value.toStringAsFixed(decimals);

String _pctOf(int part, int whole) =>
    whole == 0 ? 'n/a' : '${(100 * part / whole).toStringAsFixed(0)}%';

/// Renders the aggregate report.
///
/// The output is intentionally aggregate-only: no coordinates, no device
/// identifiers beyond a model name, no account identifiers.
String renderMarkdown(List<Sample> samples) {
  final groups = groupSamples(samples);
  final buffer = StringBuffer()
    ..writeln('# Phase B location baseline — measured aggregates')
    ..writeln()
    ..writeln(
      '> Aggregates only. No coordinates are recorded or printed. '
      'Thresholds below are **Phase B test settings**, not approved '
      'production policy.',
    )
    ..writeln()
    ..writeln('Total samples: ${samples.length}')
    ..writeln();

  if (groups.isEmpty) {
    buffer
      ..writeln('_No samples captured yet._')
      ..writeln()
      ..writeln('Capture files are not committed. Run:')
      ..writeln()
      ..writeln('```')
      ..writeln(
        'dart run tool/location_baseline/bin/baseline_report.dart <capture.csv>',
      )
      ..writeln('```');
    return buffer.toString();
  }

  buffer
    ..writeln(
      '| platform | device | permission | env | n | acc P50 | acc P90 | '
      'acc P95 | ttf P50 | ttf P90 | ttf P95 | age P90 | stale | confident | '
      'marginal | retry | boundary-crossing |',
    )
    ..writeln(
      '|---|---|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|',
    );

  for (final g in groups) {
    final q = g.qualityCounts;
    buffer.writeln(
      '| ${g.platform} | ${g.device} | ${g.permission} | ${g.environment} '
      '| ${g.count} '
      '| ${_fmt(g.accuracyP50)} | ${_fmt(g.accuracyP90)} | ${_fmt(g.accuracyP95)} '
      '| ${_fmt(g.timeToFixP50)} | ${_fmt(g.timeToFixP90)} | ${_fmt(g.timeToFixP95)} '
      '| ${_fmt(g.fixAgeP90)} '
      '| ${_pctOf(g.staleCount, g.count)} '
      '| ${_pctOf(q[ReadingQuality.confident]!, g.count)} '
      '| ${_pctOf(q[ReadingQuality.marginal]!, g.count)} '
      '| ${_pctOf(q[ReadingQuality.retryOrWait]!, g.count)} '
      '| ${_pctOf(g.boundaryCrossingCount, g.count)} |',
    );
  }

  buffer
    ..writeln()
    ..writeln('## Verdict distribution (geometry only)')
    ..writeln()
    ..writeln('| group | inside | inconclusive | outside |')
    ..writeln('|---|---:|---:|---:|');

  for (final g in groups) {
    final v = g.verdicts;
    buffer.writeln(
      '| ${g.key} | ${v[GeofenceVerdict.inside]} '
      '| ${v[GeofenceVerdict.inconclusive]} '
      '| ${v[GeofenceVerdict.outside]} |',
    );
  }

  buffer
    ..writeln()
    ..writeln('## Settings used')
    ..writeln()
    ..writeln(
      '- confident accuracy: <= ${TestSettings.confidentAccuracyM} m',
    )
    ..writeln(
      '- marginal band: (${TestSettings.confidentAccuracyM}, '
      '${TestSettings.marginalAccuracyM}] m -> gather more readings',
    )
    ..writeln(
      '- retry_or_wait: > ${TestSettings.marginalAccuracyM} m, or unreported',
    )
    ..writeln(
      '- max reading age: ${TestSettings.maxFixAge.inSeconds} s',
    )
    ..writeln(
      '- boundary tolerance: ${TestSettings.boundaryToleranceM} m (no expansion)',
    )
    ..writeln(
      '- outside band: ${TestSettings.currentOutsideBandM} m (unchanged, '
      'shipped value)',
    );

  return buffer.toString();
}

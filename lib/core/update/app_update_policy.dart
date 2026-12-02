import 'dart:convert';

import 'package:attendance/core/config/constants.dart';

/// The build a device is currently running.
///
/// [buildNumber] is the monotonic `versionCode` (`+N` in pubspec). It is the
/// only value that can be compared safely across releases, so it is preferred
/// whenever the server supplies a minimum build.
class AppVersion {
  const AppVersion(this.name, this.buildNumber, {this.patch});

  final String name;
  final int buildNumber;

  /// Shorebird patch running on top of [buildNumber]: 0 on an unpatched
  /// Shorebird release, null where code push does not exist (web/PWA, debug,
  /// plain `flutter build`). Null is never held to `minimumPatch`: such a
  /// device has no way to receive a patch.
  final int? patch;

  @override
  String toString() =>
      (patch ?? 0) > 0 ? '$name ($buildNumber) patch $patch' : '$name ($buildNumber)';

  @override
  bool operator ==(Object other) =>
      other is AppVersion &&
      other.name == name &&
      other.buildNumber == buildNumber &&
      other.patch == patch;

  @override
  int get hashCode => Object.hash(name, buildNumber, patch);
}

/// Server-supplied instruction that a build must be replaced.
///
/// This is a *dumb* data holder on purpose: no Flutter, no Firebase, no
/// localisation. Everything about it can be unit-tested with plain Dart, and
/// the same object is produced from three different sources:
///
/// 1. a Firestore policy document (`system/app_version`),
/// 2. an error thrown by a future server endpoint,
/// 3. an error string raised by the existing HTTP/Firebase layers.
class AppUpdatePolicy {
  const AppUpdatePolicy({
    this.title,
    this.message,
    this.releaseNotes,
    this.minimumVersion,
    this.minimumBuild,
    this.latestVersion,
    this.latestBuild,
    this.updateUrl,
    this.forceUpdate = true,
    this.minimumPatch,
  });

  /// Optional replacement for the built-in heading.
  final String? title;

  /// Optional replacement for the built-in body text.
  final String? message;

  /// Optional "what changed" block.
  final String? releaseNotes;

  /// Lowest acceptable `versionName` (semantic, e.g. `1.2.0`).
  final String? minimumVersion;

  /// Lowest acceptable `versionCode` (monotonic integer).
  final int? minimumBuild;

  /// Newest published `versionName`, for display only.
  final String? latestVersion;

  /// Newest published `versionCode`, for display only.
  final int? latestBuild;

  /// Where to send the employee. Supplied by the server because the tester
  /// build is distributed through Firebase App Distribution, which has no
  /// stable per-app store URL.
  final String? updateUrl;

  /// Lowest acceptable Shorebird patch for the release at [minimumBuild].
  ///
  /// Only a device running exactly [minimumBuild] is compared: older builds
  /// are already blocked by [minimumBuild], and newer builds carry their own
  /// patch numbering. Publish the patch BEFORE raising this value, or the
  /// employees on that build have nothing to download.
  final int? minimumPatch;

  /// When false, a stale build is not blocked. Only an explicit `false`
  /// softens the gate; a missing field means mandatory.
  final bool forceUpdate;

  /// True when the payload carries at least one comparable version floor.
  bool get hasRequirement =>
      minimumVersion != null || (minimumBuild != null && minimumBuild! > 0);

  /// True when nothing at all was supplied (an empty/invalid payload).
  bool get isEmpty =>
      title == null &&
      message == null &&
      releaseNotes == null &&
      minimumVersion == null &&
      minimumBuild == null &&
      latestVersion == null &&
      latestBuild == null &&
      updateUrl == null &&
      minimumPatch == null;

  /// Build number to display as the requirement, falling back to
  /// [latestBuild] and then to nothing.
  int? get displayRequiredBuild => minimumBuild ?? latestBuild;

  /// Version name to display as the requirement, falling back to
  /// [latestVersion] and then to nothing.
  String? get displayRequiredVersion => minimumVersion ?? latestVersion;

  /// Whether [current] is below the floor in this payload.
  ///
  /// A build number of `0` means "unknown" and is skipped rather than treated
  /// as ancient — an unknown local version must never block a working app.
  bool requiresUpdate(AppVersion current) {
    if (requiresPatch(current)) return true;
    final floorBuild = minimumBuild;
    if (floorBuild != null && floorBuild > 0 && current.buildNumber > 0) {
      if (current.buildNumber < floorBuild) return true;
    }
    final floorVersion = minimumVersion;
    if (floorVersion != null && current.name.trim().isNotEmpty) {
      if (compareVersionNames(current.name, floorVersion) < 0) return true;
    }
    return false;
  }

  /// True when [current] is the release at [minimumBuild] but runs an older
  /// Shorebird patch than [minimumPatch].
  bool requiresPatch(AppVersion current) {
    final floorPatch = minimumPatch;
    final floorBuild = minimumBuild;
    if (floorPatch == null || floorPatch <= 0) return false;
    if (floorBuild == null || floorBuild <= 0) return false;
    final running = current.patch;
    if (running == null) return false;
    return current.buildNumber == floorBuild && running < floorPatch;
  }

  /// True when the ONLY thing missing is a patch: the employee needs to
  /// close and reopen the app, not install a new APK.
  bool requiresPatchOnly(AppVersion current) {
    if (!requiresPatch(current)) return false;
    final withoutPatch = AppUpdatePolicy(
      minimumVersion: minimumVersion,
      minimumBuild: minimumBuild,
    );
    return !withoutPatch.requiresUpdate(current);
  }

  /// Returns a copy where every `null` in this policy is filled from [other].
  ///
  /// A later, thinner payload can therefore never erase the update link that
  /// an earlier, richer one supplied.
  AppUpdatePolicy mergedWith(AppUpdatePolicy? other) {
    if (other == null) return this;
    return AppUpdatePolicy(
      title: title ?? other.title,
      message: message ?? other.message,
      releaseNotes: releaseNotes ?? other.releaseNotes,
      minimumVersion: minimumVersion ?? other.minimumVersion,
      minimumBuild: minimumBuild ?? other.minimumBuild,
      latestVersion: latestVersion ?? other.latestVersion,
      latestBuild: latestBuild ?? other.latestBuild,
      updateUrl: updateUrl ?? other.updateUrl,
      forceUpdate: forceUpdate || other.forceUpdate,
      minimumPatch: minimumPatch ?? other.minimumPatch,
    );
  }

  /// Tolerant reader for a policy-shaped map.
  ///
  /// Accepts camelCase and snake_case keys, numbers arriving as strings, and
  /// returns null when the map carries no recognisable field at all.
  static AppUpdatePolicy? fromMap(Map<dynamic, dynamic>? map) {
    if (map == null || map.isEmpty) return null;

    final policy = AppUpdatePolicy(
      title: _readString(map['title']) ??
          _readString(map['heading']) ??
          _readString(map['header']),
      message: _readString(map['message']) ??
          _readString(map['body']) ??
          _readString(map['reason']) ??
          _readString(map['text']),
      releaseNotes: _readString(map['releaseNotes']) ??
          _readString(map['release_notes']) ??
          _readString(map['whatsNew']) ??
          _readString(map['notes']),
      minimumVersion: _readString(map['minimumVersion']) ??
          _readString(map['minimum_version']) ??
          _readString(map['minVersion']) ??
          _readString(map['min_version']),
      minimumBuild: _readInt(map['minimumBuild']) ??
          _readInt(map['minimum_build']) ??
          _readInt(map['minBuild']) ??
          _readInt(map['min_build']) ??
          _readInt(map['minimumBuildNumber']) ??
          _readInt(map['minimum_build_number']),
      latestVersion: _readString(map['latestVersion']) ??
          _readString(map['latest_version']) ??
          _readString(map['newVersion']) ??
          _readString(map['new_version']),
      latestBuild: _readInt(map['latestBuild']) ??
          _readInt(map['latest_build']) ??
          _readInt(map['newBuild']) ??
          _readInt(map['new_build']),
      updateUrl: _readString(map['updateUrl']) ??
          _readString(map['update_url']) ??
          _readString(map['downloadUrl']) ??
          _readString(map['download_url']) ??
          _readString(map['url']) ??
          _readString(map['link']),
      forceUpdate: _readBool(map['forceUpdate']) ??
          _readBool(map['force_update']) ??
          _readBool(map['mandatory']) ??
          _readBool(map['required']) ??
          true,
      minimumPatch: _readInt(map['minimumPatch']) ??
          _readInt(map['minimum_patch']) ??
          _readInt(map['minPatch']),
    );

    return policy.isEmpty ? null : policy;
  }

  /// Extracts a policy from anything that might carry one: a map, a JSON
  /// string, an exception whose `details`/`message` holds nested JSON, or an
  /// object exposing a `details` getter (FirebaseException shape).
  ///
  /// Returns null when nothing policy-shaped is present. Never throws.
  static AppUpdatePolicy? parse(Object? raw) {
    if (raw == null) return null;
    if (raw is AppUpdatePolicy) return raw;
    if (raw is Map) return _deepMap(raw);
    if (raw is String) {
      final decoded = _tryDecode(raw);
      return decoded == null ? null : _deepMap(decoded);
    }
    return _fromDynamicObject(raw);
  }

  static AppUpdatePolicy? _deepMap(Map<dynamic, dynamic> map) {
    final direct = fromMap(map);

    AppUpdatePolicy? nested;
    for (final key in const [
      'details',
      'data',
      'error',
      'policy',
      'appUpdate',
      'app_update',
      'payload',
      'body',
      'response',
    ]) {
      nested = parse(map[key]);
      if (nested != null) break;
    }

    if (direct == null) return nested;
    if (nested == null) return direct;

    // A top-level "body"/"message" text can be mistaken for a nested container
    // (same key name). Prefer the nested policy when the direct parse carries no
    // actionable version/update information.
    final directHasActionable = direct.hasRequirement ||
        direct.updateUrl != null ||
        direct.latestBuild != null ||
        direct.latestVersion != null;
    if (!directHasActionable) return nested.mergedWith(direct);
    return direct.mergedWith(nested);
  }

  static AppUpdatePolicy? _fromDynamicObject(Object raw) {
    try {
      final fromDetails = parse((raw as dynamic).details);
      if (fromDetails != null) return fromDetails;
    } catch (_) {
      // No `details` getter: not this shape.
    }
    try {
      final message = (raw as dynamic).message;
      if (message is String) {
        final decoded = _tryDecode(message);
        if (decoded != null) {
          final fromMessage = _deepMap(decoded);
          if (fromMessage != null) return fromMessage;
        }
      }
    } catch (_) {
      // No `message` getter: not this shape.
    }
    return null;
  }

  static Map<dynamic, dynamic>? _tryDecode(String value) {
    final text = value.trim();
    if (text.length < 2) return null;
    final first = text.codeUnitAt(0);
    if (first != 0x7B && first != 0x5B) return null; // '{' or '['
    try {
      final decoded = jsonDecode(text);
      if (decoded is Map) return decoded;
      if (decoded is List) {
        for (final entry in decoded) {
          if (entry is Map) return entry;
        }
      }
    } catch (_) {
      // Not JSON.
    }
    return null;
  }

  static String? _readString(Object? value) {
    if (value == null) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static int? _readInt(Object? value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return int.tryParse(text) ?? double.tryParse(text)?.toInt();
  }

  static bool? _readBool(Object? value) {
    if (value == null) return null;
    if (value is bool) return value;
    final text = value.toString().trim().toLowerCase();
    if (text == 'true' || text == '1' || text == 'yes') return true;
    if (text == 'false' || text == '0' || text == 'no') return false;
    return null;
  }

  @override
  bool operator ==(Object other) =>
      other is AppUpdatePolicy &&
      other.title == title &&
      other.message == message &&
      other.releaseNotes == releaseNotes &&
      other.minimumVersion == minimumVersion &&
      other.minimumBuild == minimumBuild &&
      other.latestVersion == latestVersion &&
      other.latestBuild == latestBuild &&
      other.updateUrl == updateUrl &&
      other.forceUpdate == forceUpdate &&
      other.minimumPatch == minimumPatch;

  @override
  int get hashCode => Object.hash(
        title,
        message,
        releaseNotes,
        minimumVersion,
        minimumBuild,
        latestVersion,
        latestBuild,
        updateUrl,
        forceUpdate,
        minimumPatch,
      );

  @override
  String toString() => 'AppUpdatePolicy(minVersion: $minimumVersion, '
      'minBuild: $minimumBuild, minPatch: $minimumPatch, updateUrl: $updateUrl, '
      'forceUpdate: $forceUpdate)';
}

/// Compares two version names numerically: `1.10.0` is newer than `1.9.9`.
///
/// Non-numeric suffixes (`-beta`, `+5`) are ignored, so a pre-release label
/// can never make a build look older than itself.
int compareVersionNames(String a, String b) {
  final left = _numericSegments(a);
  final right = _numericSegments(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l < r ? -1 : 1;
  }
  return 0;
}

List<int> _numericSegments(String value) {
  final core = value.trim().split(RegExp(r'[-+]')).first;
  final segments = <int>[];
  for (final part in core.split('.')) {
    final digits = RegExp(r'^\d+').stringMatch(part);
    if (digits == null) continue;
    segments.add(int.tryParse(digits) ?? 0);
  }
  return segments;
}

/// The message shown when a build is rejected but no server text is usable.
///
/// English on purpose: this string is produced by `friendlyErrorMessage`,
/// which has no `BuildContext`. The blocking screen that follows is fully
/// localised.
const String kAppUpdateRequiredMessage =
    'This version of the app is no longer supported. '
    'Please install the latest version to continue.';

/// Resolves the link to open, refusing anything that is not a plain web URL.
///
/// The server supplies the per-release Firebase App Distribution invite link;
/// [AppConstants.updatePortalUrl] is the stable fallback when it is missing,
/// stale or malformed. A `market:`/`file:`/`intent:` scheme is rejected so a
/// bad payload can never make the app launch something arbitrary.
Uri resolveUpdateUri(String? raw) {
  final candidate = (raw ?? '').trim();
  if (candidate.isNotEmpty) {
    final uri = Uri.tryParse(candidate);
    if (uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty) {
      return uri;
    }
  }
  return Uri.parse(AppConstants.updatePortalUrl);
}

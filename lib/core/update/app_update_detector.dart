import 'package:attendance/core/update/app_update_policy.dart';

/// Recognises "your build is too old" inside arbitrary error material.
///
/// Two independent authorities can say it:
///
/// 1. a *structured* payload (`AppUpdatePolicy` with a version floor), and
/// 2. a *textual* signature — an HTTP 426/`APP_UPDATE_REQUIRED` style code, a
///    Firebase `failed-precondition` body, a gateway rejection string.
///
/// The text side is deliberately strict: the words must form a specific
/// phrase, so ordinary failures ("failed to update profile", "update failed",
/// "unsupported file") are never mistaken for a version rejection. A false
/// positive here locks the employee out of a working app, so the bar is high.
class AppUpdateDetector {
  AppUpdateDetector._();

  /// Phrases that unambiguously mean "replace this build".
  ///
  /// Compared against text normalised to lowercase with every `_`, `-` and
  /// punctuation run collapsed to a single space. Both the spaced form
  /// (`app update required`) and the glued form (`appupdaterequired`) are
  /// listed so camelCase payloads match without a camel-case splitter.
  static const List<String> _phrases = [
    'app update required',
    'appupdaterequired',
    'app must be updated',
    'app must update',
    'upgrade required',
    'client outdated',
    'clientoutdated',
    'client version outdated',
    'version unsupported',
    'versionunsupported',
    'unsupported app version',
    'unsupported client version',
    'force update required',
    'forceupdate required',
    'update required to continue',
    'minimum version not met',
  ];

  /// `HTTP 426`, `status=426`, `statusCode 426`, `code:426` — the Upgrade
  /// Required status in any spelling. A bare `426` is not enough on its own.
  static final RegExp _status426 = RegExp(
    r'\b(?:http|status|status code|statuscode|code)[^0-9]{0,4}426\b',
    caseSensitive: false,
  );

  /// True when [code]/[text] carry an update-required signature.
  static bool looksLikeUpdateRequired({String? code, String? text}) {
    final normalizedCode = _normalize(code);
    if (normalizedCode.isNotEmpty) {
      if (normalizedCode == '426' ||
          normalizedCode == 'update required' ||
          _phrases.any(normalizedCode.contains)) {
        return true;
      }
    }

    final haystack = _normalize(text);
    if (haystack.isEmpty) return false;
    if (_phrases.any(haystack.contains)) return true;
    return _status426.hasMatch(haystack);
  }

  /// True when a structured policy mandates a newer build than [current].
  ///
  /// A policy that carries no comparable floor is ignored: an operator who
  /// only fills in a message must not block anyone.
  static bool policyBlocks(AppUpdatePolicy? policy, AppVersion current) =>
      policy != null &&
      policy.forceUpdate &&
      policy.hasRequirement &&
      policy.requiresUpdate(current);

  /// Lowercase, punctuation-collapsed form used for phrase matching.
  static String _normalize(String? value) {
    if (value == null) return '';
    final lower = value.toLowerCase();
    final buffer = StringBuffer();
    var lastWasSpace = true;
    for (final rune in lower.runes) {
      final isWordChar = (rune >= 0x30 && rune <= 0x39) ||
          (rune >= 0x61 && rune <= 0x7a);
      if (isWordChar) {
        buffer.writeCharCode(rune);
        lastWasSpace = false;
      } else if (!lastWasSpace) {
        buffer.write(' ');
        lastWasSpace = true;
      }
    }
    return buffer.toString().trim();
  }
}

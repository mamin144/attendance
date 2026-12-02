import 'package:attendance/core/update/app_update_detector.dart';
import 'package:attendance/core/update/app_update_manager.dart';
import 'package:attendance/core/update/app_update_policy.dart';

/// Custom exception class for handling application errors
class AppException implements Exception {
  final String message;
  final String? code;
  final dynamic originalException;

  AppException({required this.message, this.code, this.originalException});

  @override
  String toString() => message;

  /// Factory constructor for Firebase exceptions
  factory AppException.fromFirebaseException(dynamic e) {
    String message = 'An unexpected error occurred';
    String? code;

    if (e.runtimeType.toString() == 'FirebaseAuthException') {
      code = e.code;
      message = _mapFirebaseAuthError(e.code);
    } else if (e.runtimeType.toString() == 'FirebaseException') {
      code = e.code;
      message = friendlyErrorMessage(e.message ?? e.toString(), code: e.code);
    }

    return AppException(message: message, code: code, originalException: e);
  }

  /// Maps Firebase Auth error codes to user-friendly messages
  static String _mapFirebaseAuthError(String code) {
    switch (code) {
      case 'invalid-credential':
      case 'wrong-password':
        return 'Email or password is incorrect';
      case 'user-not-found':
        return 'No account found for this email';
      case 'user-disabled':
        return 'This account has been disabled';
      case 'invalid-email':
        return 'Invalid email format';
      case 'too-many-requests':
        return 'Too many attempts. Try again later.';
      case 'email-already-in-use':
        return 'This email is already registered';
      case 'weak-password':
        return 'Password is too weak';
      case 'operation-not-allowed':
        return 'This operation is not allowed';
      default:
        return 'Authentication failed. Please try again.';
    }
  }
}

/// Translates any thrown error into a message a non-technical user can act
/// on: what happened plus what to do next.
///
/// Rules:
/// - [AppException] already carries a user-facing message (written by the
///   service that raised it), so it passes through untouched.
/// - Everything else is matched against known technical signatures
///   (Firebase codes, network failures, expired sessions) and replaced with
///   a reason plus guidance. Raw prefixes like `[plugin/code]` or
///   `SomeException:` are stripped, never shown.
String friendlyErrorMessage(Object error, {String? code}) {
  // Mandatory update first: this is the only branch that must win over every
  // other signature, because a rejection payload can easily also look like a
  // generic permission or invalid-argument failure. Nothing raw is returned —
  // the blocking screen shows its own copy — and the signal is raised so the
  // gate can take over.
  if (_looksLikeRejectedBuild(error, code)) {
    final detail = error is AppException
        ? (error.originalException == null
            ? error.message
            : '${error.message} ${error.originalException}')
        : error.toString();
    AppUpdateSignal.report(
      AppUpdatePolicy.parse(error is AppException
              ? error.originalException
              : error) ??
          AppUpdatePolicy.parse(detail),
    );
    return kAppUpdateRequiredMessage;
  }

  if (error is AppException) return error.message;

  final raw = error.toString();
  final text = (code != null ? '$code $raw' : raw).toLowerCase();

  if (_containsAny(text, const [
    'email-already-in-use',
    'account-exists-with-different-credential',
  ])) {
    return 'This email is already registered. Try logging in instead.';
  }
  if (_containsAny(text, const [
    'wrong-password',
    'invalid-credential',
    'invalid-login-credentials',
  ])) {
    return 'Email or password is incorrect. Please try again.';
  }
  if (_containsAny(text, const ['weak-password'])) {
    return 'This password is too weak. Use at least 6 characters.';
  }
  if (_containsAny(text, const ['too-many-requests', 'too many attempts'])) {
    return 'Too many attempts. Wait a few minutes and try again.';
  }
  if (_containsAny(text, const ['user-disabled', 'account disabled'])) {
    return 'This account has been disabled. Please contact your admin.';
  }
  if (_containsAny(text, const ['invalid-email', 'invalid email'])) {
    return "This email address doesn't look right. Check it and try again.";
  }
  if (_containsAny(text, const [
    'permission-denied',
    'permission denied',
    'insufficient permission',
    'missing or insufficient',
    'not authorized',
    'forbidden',
    'access denied',
  ])) {
    return "You don't have permission to do this. "
        'If you need access, ask your admin.';
  }
  if (_containsAny(text, const [
    'network',
    'socketexception',
    'host lookup',
    'connection refused',
    'connection reset',
    'connection abort',
    'no internet',
    'offline',
    'unreachable',
    'unknownhostexception',
    'network request failed',
  ])) {
    return 'No internet connection. Check your connection and try again.';
  }
  if (_containsAny(text, const [
    'deadline-exceeded',
    'deadline exceeded',
    'timed out',
    'timeout',
    'took too long',
  ])) {
    return 'The request took too long. Check your connection and try again.';
  }
  if (_containsAny(text, const [
    'unauthenticated',
    'not-authenticated',
    'session expired',
    'user-token-expired',
    'user token expired',
    'requires recent login',
    'not logged in',
  ])) {
    return 'Your session has expired. Please log in again.';
  }
  if (_containsAny(text, const [
    'not-found',
    'not found',
    'no longer exists',
    'does not exist',
  ])) {
    return 'This item no longer exists. It may have been removed.';
  }
  if (_containsAny(text, const [
    'invalid-argument',
    'invalid argument',
    'validation failed',
    'malformed',
    'bad request',
    'failed-precondition',
  ])) {
    return 'Some information looks invalid. '
        'Please review your input and try again.';
  }
  if (_containsAny(text, const ['operation-not-allowed'])) {
    return 'This action is not enabled. Please contact your admin.';
  }

  final stripped = _stripTechnicalPrefix(raw.trim());
  if (stripped.isEmpty) {
    return 'Something went wrong. Please try again. '
        'If it keeps happening, contact your admin.';
  }
  final lowerStripped = stripped.toLowerCase();
  if (lowerStripped.contains('try again') ||
      lowerStripped.contains('contact your admin') ||
      lowerStripped.contains('ask your admin')) {
    return stripped;
  }
  return '$stripped If this keeps happening, contact your admin.';
}

/// True when the authority rejected this build (HTTP 426 / `APP_UPDATE_REQUIRED`
/// style payloads), so the caller must show the blocking update screen instead
/// of an error toast.
bool _looksLikeRejectedBuild(Object error, String? code) {
  String? effectiveCode = code;
  String text;
  if (error is AppException) {
    effectiveCode ??= error.code;
    final original = error.originalException;
    text = original == null ? error.message : '${error.message} $original';
  } else {
    text = error.toString();
  }
  return AppUpdateDetector.looksLikeUpdateRequired(
    code: effectiveCode,
    text: text,
  );
}

bool _containsAny(String text, List<String> needles) {
  for (final needle in needles) {
    if (text.contains(needle)) return true;
  }
  return false;
}

/// Removes machine prefixes users should never see: `[plugin/code]` tags and
/// `SomeException:` / `Error:` heads. The human part of the message stays.
String _stripTechnicalPrefix(String text) {
  var result = text.replaceAll(RegExp(r'^(\[[^\]]*\]\s*)+'), '');
  result = result.replaceFirst(
    RegExp(r'^([A-Za-z_][\w]*Exception|Exception|Error)\s*:\s*'),
    '',
  );
  return result.trim();
}

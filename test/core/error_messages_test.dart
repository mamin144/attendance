import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';

/// Contract tests for [friendlyErrorMessage]: every error a user can see
/// must carry a reason plus guidance, and must never leak machine text
/// like `[plugin/code]` tags or `SomeException:` heads.
void main() {
  group('friendlyErrorMessage', () {
    test('passes AppException messages through untouched', () {
      final own = AppException(message: 'Already checked in today at 09:00');
      expect(friendlyErrorMessage(own), same(own.message));
      expect(
        friendlyErrorMessage(
          AppException(message: 'You are outside the allowed range.'),
        ),
        'You are outside the allowed range.',
      );
    });

    test('permission errors name the cause and point to the admin', () {
      for (final raw in [
        Exception('[firebase_firestore/permission-denied] false for create'),
        'PERMISSION_DENIED: Missing or insufficient permissions.',
        Exception('access denied for document'),
      ]) {
        final msg = friendlyErrorMessage(raw);
        expect(msg, contains("don't have permission"));
        expect(msg, contains('admin'));
        expect(msg, isNot(contains('permission-denied')));
        expect(msg, isNot(contains('[')));
      }
    });

    test('network errors ask for a connection check', () {
      for (final raw in [
        const SocketExceptionClosed(),
        Exception('Network request failed: unavailable'),
        Exception('FirebaseException [unavailable]: No internet'),
      ]) {
        final msg = friendlyErrorMessage(raw);
        expect(msg, contains('internet connection'));
        expect(msg, isNot(contains('SocketException')));
        expect(msg, isNot(contains('FirebaseException')));
      }
    });

    test('slow requests get a retry hint', () {
      final msg = friendlyErrorMessage(
        Exception('[firebase_firestore/deadline-exceeded] too slow'),
      );
      expect(msg, contains('took too long'));
      expect(msg, contains('try again'));
    });

    test('expired sessions point back to login', () {
      final msg = friendlyErrorMessage(
        Exception('FirebaseException [unauthenticated]: bad token'),
      );
      expect(msg, contains('log in again'));
    });

    test('missing items are explained, not dumped', () {
      final msg = friendlyErrorMessage(Exception('Site not found'));
      expect(msg, contains('no longer exists'));
      expect(msg, isNot(startsWith('Exception:')));
    });

    test('invalid input asks for a review', () {
      final msg = friendlyErrorMessage(
        Exception('[cloud_firestore/invalid-argument] bad field'),
      );
      expect(msg, contains('invalid'));
      expect(msg, contains('review your input'));
    });

    test('auth codes map to their human meaning', () {
      expect(
        friendlyErrorMessage(Exception('x'), code: 'wrong-password'),
        contains('incorrect'),
      );
      expect(
        friendlyErrorMessage(Exception('x'), code: 'email-already-in-use'),
        contains('already registered'),
      );
      expect(
        friendlyErrorMessage(Exception('x'), code: 'too-many-requests'),
        contains('Wait a few minutes'),
      );
    });

    test('unknown errors keep their text, stripped, plus guidance', () {
      final msg = friendlyErrorMessage(
        Exception('You are outside the allowed range. Nearest site: Site A'),
      );
      expect(msg, contains('outside the allowed range'));
      expect(msg, contains('contact your admin'));
      expect(msg, isNot(startsWith('Exception:')));
    });

    test('messages that already guide are not double-suffixed', () {
      const text = 'Site is full. Please try again later.';
      expect(friendlyErrorMessage(Exception(text)), text);
    });

    test('empty technical noise falls back to a generic message', () {
      final msg = friendlyErrorMessage(Exception(''));
      expect(msg, contains('Something went wrong'));
      expect(msg, contains('contact your admin'));
    });
  });

  group('AppException.fromFirebaseException', () {
    test('maps a Firestore denial to guidance, not raw text', () {
      final app = AppException.fromFirebaseException(
        FirebaseException(
          plugin: 'cloud_firestore',
          code: 'permission-denied',
          message: 'Missing or insufficient permissions.',
        ),
      );
      expect(app.code, 'permission-denied');
      expect(app.message, contains("don't have permission"));
      expect(app.message, isNot(contains('permission-denied')));
    });
  });
}

/// Stand-in for a network failure without importing dart:io in tests.
class SocketExceptionClosed implements Exception {
  const SocketExceptionClosed();

  @override
  String toString() => 'SocketException: Connection reset by peer';
}

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/service/device_identity.dart';
import 'package:attendance/features/auth/service/web_installation_identity.dart';

/// Deterministic in-memory fake mirroring browser origin storage.
class _FakeStore implements WebInstallationStore {
  _FakeStore({Map<String, String>? initialValues, this.readError, this.writeError})
      : values = initialValues ?? {};

  final Map<String, String> values;
  final Object? readError;
  final Object? writeError;
  int writeCount = 0;

  @override
  Future<String?> read() async {
    if (readError != null) throw readError!;
    return values[WebInstallationIdentity.storageKey];
  }

  @override
  Future<void> write(String value) async {
    if (writeError != null) throw writeError!;
    writeCount++;
    values[WebInstallationIdentity.storageKey] = value;
  }
}

class _ThrowingPrefs extends WebInstallationStore {
  _ThrowingPrefs();
  @override
  Future<String?> read() => throw StateError('not instantiated');

  @override
  Future<void> write(String value) => throw StateError('not instantiated');
}

void main() {
  final storageNotAvailable = const [
    'Browser storage is not available in this context',
  ];

  group('WebInstallationIdentity.generate', () {
    test('produces web:<40 lowercase hex> with injected randomness', () {
      final id = WebInstallationIdentity.generate(random: Random(1));
      expect(id.startsWith('web:'), isTrue, reason: id);
      expect(id.length, 44, reason: id);
      expect(
        RegExp(r'^web:[0-9a-f]{40}$').hasMatch(id),
        isTrue,
        reason: id,
      );
    });

    test('two generations differ (fresh device after genuine clear)', () {
      final a = WebInstallationIdentity.generate(random: Random(1));
      final b = WebInstallationIdentity.generate(random: Random(2));
      expect(a, isNot(b));
    });

    test('isWellFormed accepts only its own shape', () {
      expect(
        WebInstallationIdentity.isWellFormed(
          WebInstallationIdentity.generate(random: Random(3)),
        ),
        isTrue,
      );
      expect(WebInstallationIdentity.isWellFormed('web:'), isFalse);
      expect(WebInstallationIdentity.isWellFormed('web:${'a' * 39}'), isFalse);
      expect(WebInstallationIdentity.isWellFormed('web:${'A' * 40}'), isFalse);
      expect(WebInstallationIdentity.isWellFormed('android:abc'), isFalse);
      // 20 bytes of entropy means a fingerprint/UA string can never be
      // confused with a valid installation id.
      expect(
        WebInstallationIdentity.isWellFormed(
          'web:Mozilla/5.0-User-Agent-String',
        ),
        isFalse,
      );
    });
  });

  group('WebInstallationIdentity.loadOrInit', () {
    test('empty storage mints and persists a new installation id', () async {
      final store = _FakeStore();
      final id1 = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(1),
      );
      expect(id1.id, store.values[WebInstallationIdentity.storageKey]);
      expect(store.writeCount, 1);
      expect(id1.id.startsWith('web:'), isTrue);
    });

    test('id survives a restart (second load reads the stored id)', () async {
      // Same store == same browser storage after refresh/reopen.
      final store = _FakeStore();
      final first = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(1),
      );
      final second = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(999), // different randomness must be ignored
      );
      expect(second.id, first.id, reason: 'identity must persist');
      expect(second.label, InstallationIdLabel.web);
      expect(store.writeCount, 1, reason: 'no overwrite on read path');
    });

    test('genuinely cleared storage yields a new identity', () async {
      final store = _FakeStore();
      final before = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(1),
      );
      // User clears site data.
      store.values.clear();
      final after = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(2),
      );
      expect(after.id, isNot(before.id));
      expect(store.values[WebInstallationIdentity.storageKey], after.id);
    });

    test('corrupted stored value is replaced by a fresh identity',
        () async {
      final store = _FakeStore(
        initialValues: {WebInstallationIdentity.storageKey: 'not-a-valid-id'},
      );
      final id = await WebInstallationIdentity.loadOrInit(
        store: store,
        random: Random(5),
      );
      expect(store.values[WebInstallationIdentity.storageKey], id.id);
      expect(id.id.startsWith('web:'), isTrue);
    });

    test('storage read failure fails closed with actionable message',
        () async {
      final store = _FakeStore(readError: StateError('storage blocked'));
      await expectLater(
        WebInstallationIdentity.loadOrInit(store: store, random: Random(1)),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('Browser storage is not available'),
          ),
        ),
      );
    });

    test('storage write failure fails closed (never uses unpersisted id)',
        () async {
      final store = _FakeStore(writeError: StateError('quota exceeded'));
      await expectLater(
        WebInstallationIdentity.loadOrInit(store: store, random: Random(1)),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('Browser storage is not available'),
          ),
        ),
      );
      expect(store.writeCount, 0);
      expect(store.values, isEmpty);
    });

    test('AppException from read is forwarded unchanged', () async {
      final store = _FakeStore(
        readError: AppException(message: storageNotAvailable.first),
      );
      await expectLater(
        WebInstallationIdentity.loadOrInit(store: store),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            storageNotAvailable.first,
          ),
        ),
      );
    });
  });

  group('DeviceIdentityProvider (web contract)', () {
    test('provider accepts an injected web store without touching plugins',
        () async {
      // The kIsWeb branch itself needs a browser runtime; in VM tests the
      // provider seam is validated by construction: an injected store is a
      // first-class constructor parameter, and loadOrInit is covered above.
      final provider = DeviceIdentityProvider(
        webStore: _ThrowingPrefs(),
      );
      expect(provider.webStore, isA<_ThrowingPrefs>());
    });
  });

  group('WebInstallationIdentity.loadOrInitOnce (single-flight)', () {
    setUp(() => WebInstallationIdentity.resetOnceInit());

    test('concurrent first callers share ONE init and ONE identity',
        () async {
      final store = _FakeStore();
      // Three concurrent first-time callers (login, startup check, sync
      // engine) with different injected randomness: only the FIRST one
      // may generate; the others must join its in-flight future.
      final futures = await Future.wait([
        WebInstallationIdentity.loadOrInitOnce(
          store: store,
          random: Random(1),
        ),
        WebInstallationIdentity.loadOrInitOnce(
          store: store,
          random: Random(2),
        ),
        WebInstallationIdentity.loadOrInitOnce(
          store: store,
          random: Random(3),
        ),
      ]);
      expect(futures[0].id, futures[1].id);
      expect(futures[1].id, futures[2].id);
      // Exactly one generation and exactly one persistence write: the
      // identity is stable for the whole browser session.
      expect(store.writeCount, 1);
      expect(
        store.values[WebInstallationIdentity.storageKey],
        futures[0].id,
      );
    });

    test('sequential callers after a successful init reuse the identity',
        () async {
      final store = _FakeStore();
      final first = await WebInstallationIdentity.loadOrInitOnce(
        store: store,
        random: Random(1),
      );
      final second = await WebInstallationIdentity.loadOrInitOnce(
        store: store,
        random: Random(999), // must be ignored: init already done
      );
      expect(second.id, first.id, reason: 'once-init memoizes the identity');
      expect(second.label, InstallationIdLabel.web);
      expect(store.writeCount, 1, reason: 'no second write after memoization');
    });

    test('a FAILED init is not memoized (next caller retries)', () async {
      final failing = _FakeStore(writeError: StateError('quota exceeded'));
      await expectLater(
        WebInstallationIdentity.loadOrInitOnce(
          store: failing,
          random: Random(1),
        ),
        throwsA(
          isA<AppException>().having(
            (e) => e.message,
            'message',
            contains('Browser storage is not available'),
          ),
        ),
      );
      // Storage recovered: the next call must retry from scratch and
      // succeed, not re-observe the failed generation.
      final working = _FakeStore();
      final id = await WebInstallationIdentity.loadOrInitOnce(
        store: working,
        random: Random(7),
      );
      expect(id.id, startsWith('web:'));
      expect(working.writeCount, 1);
    });
  });
}

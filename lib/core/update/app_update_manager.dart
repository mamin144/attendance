import 'package:flutter/foundation.dart';
import 'package:attendance/core/update/app_update_policy.dart';

/// Global, dependency-free delivery of "this build is rejected".
///
/// Why a static sink instead of a global `ChangeNotifier`:
///
/// * the error that carries the signal is produced by
///   `friendlyErrorMessage()`, a plain function with 95 call sites and no
///   `BuildContext` and no access to any provider;
/// * a `ChangeNotifier` created at library scope would never be disposed and
///   the global leak tracker (enabled for every test) flags exactly that.
///
/// So the sink is a single nullable callback owned by [AppUpdateGate], which
/// attaches in `initState` and detaches in `dispose`. Reporting while no gate
/// is attached stores the payload and replays it on attach, so an error raised
/// during the very first frame is not lost.
class AppUpdateSignal {
  AppUpdateSignal._();

  static void Function(AppUpdatePolicy? policy)? _sink;
  static AppUpdatePolicy? _pending;

  /// True when a rejection arrived while no gate was attached. Tracked
  /// separately from [_pending] because a rejection often carries no parseable
  /// policy at all, and that block must still survive until the gate exists.
  static bool _pendingBlock = false;

  /// Re-check sink, owned by the gate like [_sink]. Separate from [_sink]
  /// because a re-check request is NOT a rejection: it only asks the gate to
  /// re-read `system/app_version`, and the gate blocks only when that policy
  /// says this build is below the floor.
  static void Function()? _recheckSink;

  /// A re-check was requested while no gate was attached. Replayed once on
  /// attach (collapsed: many requests mean one re-read).
  static bool _pendingRecheck = false;

  /// Reports that the current build was rejected by the server/authority.
  ///
  /// [policy] is whatever could be parsed out of the rejection (often
  /// nothing). Repeated reports are merged, never queued: the employee needs
  /// one blocking screen, not a stack of them.
  static void report([AppUpdatePolicy? policy]) {
    final sink = _sink;
    if (sink == null) {
      _pendingBlock = true;
      if (policy != null) {
        _pending = _pending?.mergedWith(policy) ?? policy;
      }
      return;
    }
    sink(policy);
  }

  /// Asks the gate to re-read the update policy now.
  ///
  /// Used when the server refused a write with `permission-denied`: since
  /// Firestore rules cannot return a custom "update required" code, the
  /// refusal might be the build floor (`clientBuildOk` in firestore.rules)
  /// or something unrelated (clock skew, inactive account). The gate decides
  /// from the policy document alone, so an unrelated refusal never blocks a
  /// valid build. Cheap and idempotent: overlapping requests coalesce.
  static void requestRecheck() {
    final sink = _recheckSink;
    if (sink == null) {
      _pendingRecheck = true;
      return;
    }
    sink();
  }

  /// Called by the gate in `initState`. Replays a pending re-check request.
  static void attachRecheck(void Function() sink) {
    _recheckSink = sink;
    if (_pendingRecheck) {
      _pendingRecheck = false;
      sink();
    }
  }

  /// Called by the gate in `dispose`. Only detaches its own sink.
  static void detachRecheck(void Function() sink) {
    // `==`, not `identical`: the gate passes a method tear-off, and two
    // tear-offs of the same method are equal but not guaranteed identical.
    if (_recheckSink == sink) _recheckSink = null;
  }

  /// Called by the gate in `initState`. Replays any payload reported earlier.
  static void attach(void Function(AppUpdatePolicy? policy) sink) {
    _sink = sink;
    final pending = _pending;
    final hadPendingBlock = _pendingBlock;
    _pending = null;
    _pendingBlock = false;
    if (hadPendingBlock) sink(pending);
  }

  /// Called by the gate in `dispose`. Only detaches its own sink, so a
  /// late-created gate can never steal another gate's subscription.
  static void detach(void Function(AppUpdatePolicy? policy) sink) {
    if (identical(_sink, sink)) _sink = null;
  }

  /// Test-only reset. Production code never calls this.
  @visibleForTesting
  static void reset() {
    _sink = null;
    _pending = null;
    _pendingBlock = false;
    _recheckSink = null;
    _pendingRecheck = false;
  }
}

/// Gate-owned state: the merged rejection payload and the blocked flag.
///
/// Deliberately tiny. It knows nothing about navigation, widgets, Firebase or
/// localisation — the gate translates [isBlocked] into one blocking screen.
class AppUpdateManager extends ChangeNotifier {
  AppUpdatePolicy? _policy;
  bool _blocked = false;

  /// Best-known rejection payload. Null when nothing could be parsed.
  AppUpdatePolicy? get policy => _policy;

  /// True while the current build must not be used.
  bool get isBlocked => _blocked;

  /// Records a rejection. Idempotent: an identical repeat does not notify.
  void report(AppUpdatePolicy? policy) {
    final nextPolicy = policy == null
        ? _policy
        : (_policy?.mergedWith(policy) ?? policy);
    final changed = !_blocked || nextPolicy != _policy;
    _policy = nextPolicy;
    _blocked = true;
    if (changed) notifyListeners();
  }

  /// Releases the block (the employee updated, or a manual re-check says the
  /// build is acceptable again). Never called automatically while blocked.
  void clear() {
    if (!_blocked && _policy == null) return;
    _blocked = false;
    _policy = null;
    notifyListeners();
  }
}

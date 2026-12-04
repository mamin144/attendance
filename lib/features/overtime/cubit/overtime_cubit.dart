import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:geolocator/geolocator.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/overtime/model/overtime_session.dart';
import 'package:attendance/features/overtime/service/overtime_service.dart';
import 'package:attendance/features/attendance/location/location_trust.dart';
import 'package:attendance/features/attendance/security/model/mock_alert_model.dart';
import 'package:attendance/features/attendance/security/service/mock_alert_service.dart';
import 'package:attendance/features/attendance/sites/model/site_match.dart';
import 'package:attendance/features/overtime/cubit/overtime_state.dart';

class OvertimeCubit extends Cubit<OvertimeState> {
  final OvertimeService _service;
  final UserModel user;
  final Future<Position> Function() positionProvider;

  /// Same mock-location policy as attendance (WP-01 / item 3).
  final LocationTrustEvaluator _locationTrust;
  final MockAlertService _mockAlertService;

  OvertimeCubit({
    OvertimeService? service,
    required this.user,
    Future<Position> Function()? positionProvider,
    LocationTrustEvaluator? locationTrust,
    MockAlertService? mockAlertService,
  })  : _service = service ?? OvertimeService(),
        positionProvider = positionProvider ?? _defaultPosition,
        _locationTrust = locationTrust ?? const LocationTrustEvaluator(),
        _mockAlertService = mockAlertService ?? MockAlertService(),
        super(const OvertimeState());

  /// Captures a fix and applies the attendance trust policy to it.
  ///
  /// A positively mocked fix is handled exactly like attendance (item 3,
  /// owner decision 2026-11-15): nothing is written, the employee sees no
  /// error, and one fire-and-forget alert goes to `mockLocationAlerts`
  /// (start -> isCheckIn true, end -> false). Returns null in that case.
  /// An unusable fix throws so the caller shows the normal error.
  Future<Position?> _trustedPosition({required bool isStart}) async {
    final pos = await positionProvider();
    final trust = _locationTrust.evaluate(pos);
    if (trust.isPositivelyMocked) {
      unawaited(_mockAlertService.submit(MockAlertModel(
        id: '',
        uid: user.uid,
        name: user.name,
        email: user.email,
        department: user.department,
        jobTitle: user.title,
        latitude: pos.latitude,
        longitude: pos.longitude,
        accuracy: pos.accuracy,
        isCheckIn: isStart,
      )));
      if (!isClosed) {
        emit(state.copyWith(
          status: OvertimeUiStatus.loaded,
          clearError: true,
          clearSuccess: true,
        ));
      }
      return null;
    }
    if (!trust.isAccepted) {
      throw Exception('Could not get a reliable location fix. '
          'Move to an open area and try again.');
    }
    return pos;
  }

  static Future<Position> _defaultPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw LocationServiceDisabledException();
    }
    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      // Bounded: on the web this is a position read with no limit.
      perm = await Geolocator.requestPermission().timeout(
        const Duration(seconds: 15),
      );
    }
    if (perm == LocationPermission.denied ||
        perm == LocationPermission.deniedForever) {
      throw PermissionDeniedException('Location permission denied');
    }
    return Geolocator.getCurrentPosition(
      desiredAccuracy: LocationAccuracy.high,
    ).timeout(const Duration(seconds: 15));
  }

  bool get canReview => user.isAdmin || user.isManager;

  /// Mirrors `overtimeReviewOk` in firestore.rules so the UI only offers
  /// decisions the server will accept: admins (incl. CEO) may decide any
  /// pending session, their own included; a manager only pending sessions
  /// of their own department that are not their own.
  bool canReviewSession(OvertimeSession s) {
    if (s.status != OvertimeStatus.pending) return false;
    if (user.isAdmin) return true;
    return user.isManager &&
        user.department.isNotEmpty &&
        user.department == s.department &&
        s.userId != user.uid;
  }

  /// The currently active (in-progress) session for this user, if any.
  OvertimeSession? get activeSession {
    for (final s in state.items) {
      if (s.userId == user.uid && s.isActive) return s;
    }
    return null;
  }

  StreamSubscription<List<OvertimeSession>>? _sub;

  /// Sessions other people are working right now, for a reviewer: every
  /// one for an admin, the reviewer's own department for a manager.
  /// Without this a reviewer only ever saw sessions once they had ended.
  List<OvertimeSession> get othersInProgress {
    if (!canReview) return const [];
    return [
      for (final s in state.items)
        if (s.isActive &&
            s.userId != user.uid &&
            (user.isAdmin ||
                (user.department.isNotEmpty &&
                    s.department == user.department)))
          s,
    ];
  }

  /// Watches the sessions live (a reviewer sees a session start, end or
  /// get decided without reopening the page).
  Future<void> load() async {
    emit(state.copyWith(status: OvertimeUiStatus.loading, clearError: true));
    await _sub?.cancel();
    final stream = canReview
        ? _service.watchAll()
        : _service.watchForUser(user.uid);
    _sub = stream.listen(
      (items) {
        if (!isClosed) {
          emit(state.copyWith(status: OvertimeUiStatus.loaded, items: items));
        }
      },
      onError: (Object e) {
        if (!isClosed) {
          emit(state.copyWith(
            status: OvertimeUiStatus.error,
            errorMessage: e.toString(),
          ));
        }
      },
    );
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }

  /// Punch in: capture GPS, validate nearest site, create in_progress session.
  Future<void> startOvertime({required String reason}) async {
    emit(state.copyWith(status: OvertimeUiStatus.submitting, clearError: true, clearSuccess: true));
    try {
      final pos = await _trustedPosition(isStart: true);
      if (pos == null) return;
      final site = await _service.resolveSite(pos);
      if (site.rangeVerdict != SiteRangeVerdict.inside) {
        throw Exception('You are outside the allowed range for ${site.site.name}');
      }
      final s = await _service.start(
        user: user,
        position: pos,
        site: site,
        reason: reason,
      );
      emit(state.copyWith(
        status: OvertimeUiStatus.submitted,
        items: [s, ...state.items],
        successMessage: 'Overtime started',
      ));
    } catch (e) {
      emit(state.copyWith(status: OvertimeUiStatus.error, errorMessage: e.toString()));
    }
  }

  /// Punch out: capture GPS, validate site, finalize session (pending approval).
  Future<void> endOvertime(OvertimeSession session) async {
    emit(state.copyWith(status: OvertimeUiStatus.submitting, clearError: true, clearSuccess: true));
    try {
      final pos = await _trustedPosition(isStart: false);
      if (pos == null) return;
      final site = await _service.resolveSite(pos);
      if (site.rangeVerdict != SiteRangeVerdict.inside) {
        throw Exception('You are outside the allowed range for ${site.site.name}');
      }
      final updated = await _service.end(session: session, position: pos, site: site);
      final items = state.items.map((s) => s.id == updated.id ? updated : s).toList();
      emit(state.copyWith(
        status: OvertimeUiStatus.submitted,
        items: items,
        successMessage: 'Overtime ended — pending approval',
      ));
    } catch (e) {
      emit(state.copyWith(status: OvertimeUiStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> approve(String id, {String? note}) async {
    emit(state.copyWith(status: OvertimeUiStatus.reviewing, clearError: true));
    try {
      await _service.review(id: id, reviewerUid: user.uid, status: OvertimeStatus.approved, note: note);
      final updated = state.items
          .map((s) => s.id == id ? s.copyWith(status: OvertimeStatus.approved, reviewedBy: user.uid, reviewedAt: DateTime.now(), reviewNote: note) : s)
          .toList();
      emit(state.copyWith(status: OvertimeUiStatus.reviewed, items: updated, successMessage: 'Approved'));
    } catch (e) {
      emit(state.copyWith(status: OvertimeUiStatus.error, errorMessage: e.toString()));
    }
  }

  Future<void> reject(String id, {String? note}) async {
    emit(state.copyWith(status: OvertimeUiStatus.reviewing, clearError: true));
    try {
      await _service.review(id: id, reviewerUid: user.uid, status: OvertimeStatus.rejected, note: note);
      final updated = state.items
          .map((s) => s.id == id ? s.copyWith(status: OvertimeStatus.rejected, reviewedBy: user.uid, reviewedAt: DateTime.now(), reviewNote: note) : s)
          .toList();
      emit(state.copyWith(status: OvertimeUiStatus.reviewed, items: updated, successMessage: 'Rejected'));
    } catch (e) {
      emit(state.copyWith(status: OvertimeUiStatus.error, errorMessage: e.toString()));
    }
  }
}
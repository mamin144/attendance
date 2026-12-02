import 'dart:async';
import 'package:bloc/bloc.dart';
import 'package:equatable/equatable.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/attendance/sites/model/site_model.dart';
import 'package:attendance/features/attendance/sites/service/site_service.dart';
import 'package:latlong2/latlong.dart';

part 'sites_state.dart';

/// Cubit for managing attendance sites (admin management).
///
/// Follows the existing cubit conventions: service owns Firebase/streams,
/// the cubit owns subscriptions and emits loading/success/error states,
/// subscriptions are cancelled in [close]. No UI dependencies.
class SitesCubit extends Cubit<SitesState> {
  final SiteService siteService;
  final UserModel currentUser;

  StreamSubscription<List<SiteModel>>? _sitesSubscription;
  Timer? _messageTimer;

  SitesCubit({required this.siteService, required this.currentUser})
    : super(const SitesState()) {
    _startWatchingSites();
  }

  /// Watch all sites (admin needs inactive ones too for management).
  void _startWatchingSites() {
    _sitesSubscription?.cancel();
    _sitesSubscription = siteService.watchAllSites().listen(
      (sites) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: SitesStatus.initial,
              sites: sites,
              errorMessage: null,
            ),
          );
        }
      },
      onError: (e) {
        if (!isClosed) {
          emit(
            state.copyWith(
              status: SitesStatus.error,
              errorMessage: friendlyErrorMessage(e),
            ),
          );
        }
      },
    );
  }

  /// Client-side admin gate. Firestore rules are the real enforcement;
  /// this only produces an early, friendly error in the UI.
  bool get _isAdmin {
    if (!currentUser.isAdmin) {
      emit(
        state.copyWith(
          status: SitesStatus.error,
          errorMessage: 'Only admins can manage sites.',
        ),
      );
      return false;
    }
    return true;
  }

  /// Create a site (admin only).
  Future<void> createSite({
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    String zoneType = SiteModel.zoneTypeCircle,
    List<LatLng> polygon = const [],
  }) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: SitesStatus.loading, errorMessage: null));
      await siteService.createSite(
        name: name,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters,
        createdBy: currentUser.uid,
        zoneType: zoneType,
        polygon: polygon,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.success,
            successMessage: 'Site created successfully! ✓',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Update a site's editable fields (admin only).
  Future<void> updateSite({
    required String siteId,
    required String name,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    String? zoneType,
    List<LatLng>? polygon,
  }) async {
    if (!_isAdmin) return;
    try {
      emit(state.copyWith(status: SitesStatus.loading, errorMessage: null));
      await siteService.updateSite(
        siteId: siteId,
        name: name,
        latitude: latitude,
        longitude: longitude,
        radiusMeters: radiusMeters,
        zoneType: zoneType,
        polygon: polygon,
      );
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.success,
            successMessage: 'Site updated successfully! ✓',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Activate/deactivate a site (admin only). Deactivation is the only
  /// removal path; hard delete is forbidden by Firestore rules.
  Future<void> setSiteActive({
    required String siteId,
    required bool isActive,
  }) async {
    if (!_isAdmin) return;
    try {
      await siteService.setSiteActive(siteId: siteId, isActive: isActive);
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.success,
            successMessage: isActive
                ? 'Site activated ✓'
                : 'Site deactivated ✓',
          ),
        );
        _clearMessagesAfterDelay(const Duration(seconds: 2));
      }
    } catch (e) {
      if (!isClosed) {
        emit(
          state.copyWith(
            status: SitesStatus.error,
            errorMessage: friendlyErrorMessage(e),
          ),
        );
      }
    }
  }

  /// Clear error and success messages.
  void clearMessages() {
    _messageTimer?.cancel();
    if (!isClosed) {
      emit(
        state.copyWith(
          status: SitesStatus.initial,
          errorMessage: null,
          successMessage: null,
        ),
      );
    }
  }

  /// Clear messages after a delay (auto-dismiss).
  void _clearMessagesAfterDelay(Duration delay) {
    _messageTimer?.cancel();
    _messageTimer = Timer(delay, clearMessages);
  }

  /// Refresh the sites stream.
  void refreshSites() {
    _startWatchingSites();
  }

  /// Cleanup resources. Idempotent: safe to call more than once
  /// (e.g. test teardown plus provider disposal).
  @override
  Future<void> close() async {
    if (isClosed) return;
    _messageTimer?.cancel();
    _messageTimer = null;

    await _sitesSubscription?.cancel();
    _sitesSubscription = null;

    return super.close();
  }
}

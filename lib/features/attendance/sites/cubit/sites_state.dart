part of 'sites_cubit.dart';

/// Status enum for site management operations.
enum SitesStatus {
  initial, // Initial state
  loading, // Saving/loading operation
  success, // Operation successful
  error, // Error occurred
}

/// State for attendance site management.
class SitesState extends Equatable {
  final SitesStatus status;
  final List<SiteModel> sites; // All sites (active + inactive, admin view)
  final String? errorMessage; // Error message to display
  final String? successMessage; // Success message to display

  const SitesState({
    this.status = SitesStatus.initial,
    this.sites = const [],
    this.errorMessage,
    this.successMessage,
  });

  /// Create a copy with optional field updates.
  SitesState copyWith({
    SitesStatus? status,
    List<SiteModel>? sites,
    String? errorMessage,
    String? successMessage,
  }) {
    return SitesState(
      status: status ?? this.status,
      sites: sites ?? this.sites,
      errorMessage: errorMessage,
      successMessage: successMessage,
      // Note: messages are intentionally NOT preserved with ?? so that
      // passing null clears them (same convention as AttendanceState).
    );
  }

  /// Whether the site list is loading.
  bool get isLoading => status == SitesStatus.loading && sites.isEmpty;

  /// Active sites only.
  List<SiteModel> get activeSites =>
      sites.where((site) => site.isActive).toList();

  /// Inactive sites only.
  List<SiteModel> get inactiveSites =>
      sites.where((site) => !site.isActive).toList();

  @override
  List<Object?> get props => [status, sites, errorMessage, successMessage];
}

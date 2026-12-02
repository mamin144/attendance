import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// A single live location request for one employee.
///
/// Stored at `location_requests/{userId}` — exactly one live document per
/// employee, overwritten (never a history collection). The name stored
/// nowhere here; identity is the document id itself.
class LocationRequest extends Equatable {
  static const String pending = 'pending';
  static const String responded = 'responded';
  static const String expired = 'expired';

  /// Display-only TTL. No background job enforces it (free-tier rule);
  /// stale pendings are computed client-side via [isStale] and can be
  /// explicitly expired by staff. Named constant, not a magic number.
  static const Duration requestTtl = Duration(minutes: 15);

  /// Employee uid == document id.
  final String userId;
  final String requestedBy;
  final DateTime? requestedAt;
  final String status;
  final GeoPoint? lastKnownLocation;
  final DateTime? respondedAt;

  const LocationRequest({
    required this.userId,
    required this.requestedBy,
    this.requestedAt,
    this.status = pending,
    this.lastKnownLocation,
    this.respondedAt,
  });

  /// Create from Firestore document. Missing keys default safely so
  /// partially-written or legacy documents never crash readers.
  factory LocationRequest.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return LocationRequest(
      userId: doc.id,
      requestedBy: data['requestedBy'] as String? ?? '',
      requestedAt: (data['requestedAt'] as Timestamp?)?.toDate(),
      status: data['status'] as String? ?? pending,
      lastKnownLocation: data['lastKnownLocation'] as GeoPoint?,
      respondedAt: (data['respondedAt'] as Timestamp?)?.toDate(),
    );
  }

  bool get isPending => status == pending;
  bool get isResponded => status == responded;
  bool get isExpired => status == expired;

  /// A usable answer exists (status + coordinates).
  bool get hasResponse => isResponded && lastKnownLocation != null;

  /// Client-side staleness (display only): a pending request older than
  /// [requestTtl]. Never triggers writes by itself.
  bool isStale(DateTime now) {
    if (!isPending || requestedAt == null) return false;
    return now.difference(requestedAt!) > requestTtl;
  }

  /// Identity key of this request incarnation. The auto-responder uses it
  /// (not bare `status`) so reconnects/restarts never double-respond.
  /// Null while the server timestamp is unresolved → never actionable.
  int? get requestKey => requestedAt?.millisecondsSinceEpoch;

  @override
  List<Object?> get props => [
    userId,
    requestedBy,
    requestedAt,
    status,
    lastKnownLocation,
    respondedAt,
  ];
}

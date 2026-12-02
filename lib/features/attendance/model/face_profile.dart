import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Azure Face Profile for a user
/// Stores face detection data for verification during attendance check-in
class FaceProfile extends Equatable {
  final String id; // Same as userId
  final String personGroupId; // Azure Face API Person Group ID
  final String? initialFaceId; // First face ID from Azure
  final List<String>
  persistedFaceIds; // Multiple face IDs for verification training
  final String? facePhotoUrl; // URL to stored profile face photo
  final DateTime createdAt; // When profile was created
  final DateTime? lastUpdatedAt; // Last time face data was updated

  const FaceProfile({
    required this.id,
    required this.personGroupId,
    this.initialFaceId,
    this.persistedFaceIds = const [],
    this.facePhotoUrl,
    required this.createdAt,
    this.lastUpdatedAt,
  });

  /// Create from Firestore document
  factory FaceProfile.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;

    return FaceProfile(
      id: doc.id,
      personGroupId: data['personGroupId'] as String? ?? '',
      initialFaceId: data['initialFaceId'] as String?,
      persistedFaceIds: List<String>.from(
        data['persistedFaceIds'] as List<dynamic>? ?? [],
      ),
      facePhotoUrl: data['facePhotoUrl'] as String?,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      lastUpdatedAt: (data['lastUpdatedAt'] as Timestamp?)?.toDate(),
    );
  }

  /// Convert to Firestore document
  Map<String, dynamic> toFirestore() {
    return {
      'personGroupId': personGroupId,
      'initialFaceId': initialFaceId,
      'persistedFaceIds': persistedFaceIds,
      'facePhotoUrl': facePhotoUrl,
      'createdAt': Timestamp.fromDate(createdAt),
      'lastUpdatedAt': lastUpdatedAt != null
          ? Timestamp.fromDate(lastUpdatedAt!)
          : null,
    };
  }

  /// Create a copy with optional field updates
  FaceProfile copyWith({
    String? id,
    String? personGroupId,
    String? initialFaceId,
    List<String>? persistedFaceIds,
    String? facePhotoUrl,
    DateTime? createdAt,
    DateTime? lastUpdatedAt,
  }) {
    return FaceProfile(
      id: id ?? this.id,
      personGroupId: personGroupId ?? this.personGroupId,
      initialFaceId: initialFaceId ?? this.initialFaceId,
      persistedFaceIds: persistedFaceIds ?? this.persistedFaceIds,
      facePhotoUrl: facePhotoUrl ?? this.facePhotoUrl,
      createdAt: createdAt ?? this.createdAt,
      lastUpdatedAt: lastUpdatedAt ?? this.lastUpdatedAt,
    );
  }

  /// Whether profile has been initialized with Azure
  bool get isInitialized =>
      initialFaceId != null && persistedFaceIds.isNotEmpty;

  /// Number of training faces available for verification
  int get trainingFaceCount => persistedFaceIds.length;

  @override
  List<Object?> get props => [
    id,
    personGroupId,
    initialFaceId,
    persistedFaceIds,
    createdAt,
    lastUpdatedAt,
  ];
}

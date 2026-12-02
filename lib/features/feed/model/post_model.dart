import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Post model for social feed
class PostModel extends Equatable {
  final String id;
  final String authorId;
  final String authorName;
  final String text;
  final Timestamp createdAt;
  final List<String> likeUserIds;
  final int commentCount;

  const PostModel({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.text,
    required this.createdAt,
    required this.likeUserIds,
    required this.commentCount,
  });

  /// Check if post is liked by user
  bool isLikedBy(String uid) => likeUserIds.contains(uid);

  /// Get like count
  int get likeCount => likeUserIds.length;

  /// Creates PostModel from Firestore document
  factory PostModel.fromDoc(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?);
    if (data == null) {
      return PostModel(
        id: doc.id,
        authorId: '',
        authorName: '',
        text: '',
        createdAt: Timestamp.now(),
        likeUserIds: const [],
        commentCount: 0,
      );
    }

    return PostModel(
      id: doc.id,
      authorId: (data['authorId'] ?? '') as String,
      authorName: (data['authorName'] ?? '') as String,
      text: (data['text'] ?? '') as String,
      createdAt: (data['createdAt'] ?? Timestamp.now()) as Timestamp,
      likeUserIds: ((data['likeUserIds'] ?? const []) as List).cast<String>(),
      commentCount: (data['commentCount'] ?? 0) as int,
    );
  }

  /// Converts PostModel to Firestore document
  Map<String, dynamic> toMap() {
    return {
      'authorId': authorId,
      'authorName': authorName,
      'text': text,
      'createdAt': createdAt,
      'likeUserIds': likeUserIds,
      'commentCount': commentCount,
    };
  }

  /// Copy with for creating modified copies
  PostModel copyWith({
    String? id,
    String? authorId,
    String? authorName,
    String? text,
    Timestamp? createdAt,
    List<String>? likeUserIds,
    int? commentCount,
  }) {
    return PostModel(
      id: id ?? this.id,
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      text: text ?? this.text,
      createdAt: createdAt ?? this.createdAt,
      likeUserIds: likeUserIds ?? this.likeUserIds,
      commentCount: commentCount ?? this.commentCount,
    );
  }

  @override
  List<Object?> get props => [
    id,
    authorId,
    authorName,
    text,
    createdAt,
    likeUserIds,
    commentCount,
  ];
}

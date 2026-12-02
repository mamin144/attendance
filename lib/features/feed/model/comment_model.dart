import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:equatable/equatable.dart';

/// Comment model for post comments
class CommentModel extends Equatable {
  final String id;
  final String authorId;
  final String authorName;
  final String text;
  final Timestamp createdAt;

  const CommentModel({
    required this.id,
    required this.authorId,
    required this.authorName,
    required this.text,
    required this.createdAt,
  });

  /// Creates CommentModel from Firestore document
  factory CommentModel.fromDoc(DocumentSnapshot doc) {
    final data = (doc.data() as Map<String, dynamic>?);
    if (data == null) {
      return CommentModel(
        id: doc.id,
        authorId: '',
        authorName: '',
        text: '',
        createdAt: Timestamp.now(),
      );
    }
    return CommentModel(
      id: doc.id,
      authorId: (data['authorId'] ?? '') as String,
      authorName: (data['authorName'] ?? '') as String,
      text: (data['text'] ?? '') as String,
      createdAt: (data['createdAt'] ?? Timestamp.now()) as Timestamp,
    );
  }

  /// Converts CommentModel to Firestore document
  Map<String, dynamic> toMap() {
    return {
      'authorId': authorId,
      'authorName': authorName,
      'text': text,
      'createdAt': createdAt,
    };
  }

  @override
  List<Object?> get props => [id, authorId, authorName, text, createdAt];
}

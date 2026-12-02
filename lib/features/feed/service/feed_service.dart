import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/feed/model/comment_model.dart';
import 'package:attendance/features/feed/model/post_model.dart';

/// Feed service handling all feed-related operations
///
/// Responsibilities:
/// - Create posts
/// - Toggle likes
/// - Add comments
/// - Watch posts and comments from Firestore
class FeedService {
  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;

  FeedService({FirebaseFirestore? firestore, FirebaseAuth? auth})
    : _firestore = firestore ?? FirebaseFirestore.instance,
      _auth = auth ?? FirebaseAuth.instance;

  /// Get current user UID
  String get _uid => _auth.currentUser?.uid ?? '';

  /// Watch all posts in real-time
  Stream<List<PostModel>> watchPosts({
    int limit = AppConstants.defaultPageLimit,
  }) {
    return _firestore
        .collection(AppConstants.postsCollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => PostModel.fromDoc(d)).toList())
        .handleError((e) {
          throw AppException(
            message: 'Failed to load posts. ${friendlyErrorMessage(e)}',
            originalException: e,
          );
        });
  }

  /// Create a new post
  Future<void> createPost({
    required UserModel user,
    required String text,
  }) async {
    try {
      final cleanText = text.trim();
      if (cleanText.isEmpty) {
        throw AppException(message: 'Post cannot be empty');
      }

      await _firestore.collection(AppConstants.postsCollection).add({
        'authorId': user.uid,
        'authorName': user.name,
        'text': cleanText,
        'createdAt': FieldValue.serverTimestamp(),
        'likeUserIds': <String>[],
        'commentCount': 0,
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to create post. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Toggle like on a post
  Future<void> toggleLike(PostModel post) async {
    try {
      final uid = _uid;
      if (uid.isEmpty) {
        throw AppException(
          message: 'You are not logged in. Please log in again.',
        );
      }

      final ref = _firestore
          .collection(AppConstants.postsCollection)
          .doc(post.id);
      final liked = post.isLikedBy(uid);

      await ref.update({
        'likeUserIds': liked
            ? FieldValue.arrayRemove([uid])
            : FieldValue.arrayUnion([uid]),
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to toggle like. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Watch comments for a specific post in real-time
  Stream<List<CommentModel>> watchComments(
    String postId, {
    int limit = AppConstants.commentsLimit,
  }) {
    return _firestore
        .collection(AppConstants.postsCollection)
        .doc(postId)
        .collection(AppConstants.commentsSubcollection)
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .snapshots()
        .map((snap) => snap.docs.map((d) => CommentModel.fromDoc(d)).toList())
        .handleError((e) {
          throw AppException(
            message: 'Failed to load comments. ${friendlyErrorMessage(e)}',
            originalException: e,
          );
        });
  }

  /// Add a comment to a post
  Future<void> addComment({
    required String postId,
    required UserModel user,
    required String text,
  }) async {
    try {
      final cleanText = text.trim();
      if (cleanText.isEmpty) {
        throw AppException(message: 'Comment cannot be empty');
      }

      final postRef = _firestore
          .collection(AppConstants.postsCollection)
          .doc(postId);
      final commentRef = postRef
          .collection(AppConstants.commentsSubcollection)
          .doc();

      await _firestore.runTransaction((tx) async {
        tx.set(commentRef, {
          'authorId': user.uid,
          'authorName': user.name,
          'text': cleanText,
          'createdAt': FieldValue.serverTimestamp(),
        });

        tx.update(postRef, {'commentCount': FieldValue.increment(1)});
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to add comment. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }

  /// Delete a comment (only author or admin)
  Future<void> deleteComment({
    required String postId,
    required String commentId,
    required String authorId,
    required String currentUserId,
  }) async {
    try {
      if (currentUserId != authorId) {
        throw AppException(message: 'You can only delete your own comments');
      }

      final postRef = _firestore
          .collection(AppConstants.postsCollection)
          .doc(postId);
      final commentRef = postRef
          .collection(AppConstants.commentsSubcollection)
          .doc(commentId);

      await _firestore.runTransaction((tx) async {
        tx.delete(commentRef);
        tx.update(postRef, {'commentCount': FieldValue.increment(-1)});
      });
    } catch (e) {
      if (e is AppException) rethrow;
      throw AppException(
        message: 'Failed to delete comment. ${friendlyErrorMessage(e)}',
        originalException: e,
      );
    }
  }
}


import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:firebase_auth_mocks/firebase_auth_mocks.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance/core/config/constants.dart';
import 'package:attendance/core/utils/app_exceptions.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/feed/model/post_model.dart';
import 'package:attendance/features/feed/service/feed_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Realistic feed scenarios (same real-in-memory Firestore approach as the
// tickets suite): a company post goes out, colleagues like it, someone
// comments, and the comment count must never drift from the truth.
// ─────────────────────────────────────────────────────────────────────────────

UserModel _user(String uid, {String name = '', String role = 'employee'}) {
  return UserModel(
    uid: uid,
    name: name.isEmpty ? uid : name,
    email: '$uid@company.test',
    phoneNumber: '0100000000',
    title: 'Staff',
    department: 'Accounting',
    role: role,
    createdAt: Timestamp.now(),
  );
}

FeedService _service(FakeFirebaseFirestore fs, {bool signedOut = false}) {
  final auth = signedOut
      ? MockFirebaseAuth()
      : MockFirebaseAuth(
          mockUser: MockUser(
            uid: 'omar',
            email: 'omar@company.test',
            displayName: 'Omar',
          ),
        );
  return FeedService(firestore: fs, auth: auth);
}

Future<Future<void>> _seedPost(FakeFirebaseFirestore fs) async {
  await fs.collection(AppConstants.postsCollection).doc('post1').set({
    'authorId': 'hr1',
    'authorName': 'HR',
    'text': 'Ask HR anything today.',
    'createdAt': Timestamp.now(),
    'likeUserIds': <String>[],
    'commentCount': 0,
  });
  return Future.wait(const []);
}

void main() {
  late FakeFirebaseFirestore fs;
  late FeedService service;

  setUp(() {
    fs = FakeFirebaseFirestore();
    service = _service(fs);
  });

  group('scenario: HR posts an important announcement', () {
    test('post is stored with empty likes and a zero comment count', () async {
      await service.createPost(
        user: _user('hr1', name: 'HR Announcement', role: 'hr'),
        text: '  Salary day moved to next Thursday.  ',
      );

      final snap = await fs.collection(AppConstants.postsCollection).get();
      expect(snap.docs, hasLength(1));
      final post = PostModel.fromDoc(snap.docs.single);
      expect(post.text, 'Salary day moved to next Thursday.'); // trimmed
      expect(post.likeUserIds, isEmpty);
      expect(post.commentCount, 0);
    });

    test('an empty announcement is rejected before anything is written', () async {
      await expectLater(
        service.createPost(user: _user('hr1'), text: '   '),
        throwsA(isA<AppException>()),
      );
      final snap = await fs.collection(AppConstants.postsCollection).get();
      expect(snap.docs, isEmpty);
    });
  });

  group('scenario: colleagues like the post', () {
    test('like toggles on, then off, without duplicates', () async {
      await _seedPost(fs);

      // The service decides add vs remove from the COPY it is handed, so
      // the first toggle (not liked yet → add) and the second toggle on the
      // same stale copy (remove) must both be idempotent-friendly.
      var post = PostModel.fromDoc(
        await fs.collection(AppConstants.postsCollection).doc('post1').get(),
      );
      expect(post.isLikedBy('omar'), isFalse);

      await service.toggleLike(post);
      var doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect((doc.data()!['likeUserIds'] as List), ['omar']);

      await service.toggleLike(post);
      doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect(doc.data()!['likeUserIds'], isEmpty);
    });

    test('a signed-out session cannot like anything', () async {
      await _seedPost(fs);
      final loggedOut = _service(fs, signedOut: true);

      final post = PostModel.fromDoc(
        await fs.collection(AppConstants.postsCollection).doc('post1').get(),
      );
      await expectLater(
        loggedOut.toggleLike(post),
        throwsA(isA<AppException>()),
      );
    });
  });

  group('scenario: a question in the comments', () {
    test('commenting increments the post counter inside the transaction',
        () async {
      await _seedPost(fs);

      await service.addComment(
        postId: 'post1',
        user: _user('omar', name: 'Omar'),
        text: 'Which floor do we collect the cards from?',
      );
      await service.addComment(
        postId: 'post1',
        user: _user('sara', name: 'Sara'),
        text: 'Mine still shows the old details.',
      );

      final doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect(doc.data()!['commentCount'], 2);

      final comments = await fs
          .collection(AppConstants.postsCollection)
          .doc('post1')
          .collection(AppConstants.commentsSubcollection)
          .get();
      expect(comments.docs, hasLength(2));
    });

    test('blank comments are rejected and the counter stays untouched',
        () async {
      await _seedPost(fs);

      await expectLater(
        service.addComment(postId: 'post1', user: _user('omar'), text: '  '),
        throwsA(isA<AppException>()),
      );

      final doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect(doc.data()!['commentCount'], 0);
    });

    test('you can only delete your own comment and the counter follows',
        () async {
      await _seedPost(fs);
      await fs
          .collection(AppConstants.postsCollection)
          .doc('post1')
          .collection(AppConstants.commentsSubcollection)
          .doc('c1')
          .set({
            'authorId': 'omar',
            'authorName': 'Omar',
            'text': 'Mine.',
            'createdAt': Timestamp.now(),
          });
      await fs
          .collection(AppConstants.postsCollection)
          .doc('post1')
          .collection(AppConstants.commentsSubcollection)
          .doc('c2')
          .set({
            'authorId': 'sara',
            'authorName': 'Sara',
            'text': 'Not mine.',
            'createdAt': Timestamp.now(),
          });
      // Counter pre-set to 2 (in sync with c1 + c2).
      await fs.collection(AppConstants.postsCollection).doc('post1').update({
        'commentCount': 2,
      });

      // Deleting Sara's comment as Omar is refused…
      await expectLater(
        service.deleteComment(
          postId: 'post1',
          commentId: 'c2',
          authorId: 'sara',
          currentUserId: 'omar',
        ),
        throwsA(isA<AppException>()),
      );
      // …and the counter must not have changed.
      var doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect(doc.data()!['commentCount'], 2);

      // Deleting his own comment succeeds and decrements.
      await service.deleteComment(
        postId: 'post1',
        commentId: 'c1',
        authorId: 'omar',
        currentUserId: 'omar',
      );
      doc = await fs.collection(AppConstants.postsCollection).doc('post1').get();
      expect(doc.data()!['commentCount'], 1);
      final remaining = await fs
          .collection(AppConstants.postsCollection)
          .doc('post1')
          .collection(AppConstants.commentsSubcollection)
          .get();
      expect(remaining.docs.map((d) => d.id), ['c2']);
    });
  });

  group('real-time streams', () {
    test('watchPosts returns newest first and honours the limit', () async {
      for (var i = 0; i < 3; i++) {
        await fs.collection(AppConstants.postsCollection).doc('p$i').set({
          'authorId': 'u$i',
          'authorName': 'Author $i',
          'text': 'Post number $i',
          'createdAt': Timestamp.fromMillisecondsSinceEpoch(
            1730000000000 + i * 60000,
          ),
          'likeUserIds': <String>[],
          'commentCount': 0,
        });
      }

      final posts = await service.watchPosts(limit: 2).first;
      expect(posts.map((p) => p.id), ['p2', 'p1']);
    });
  });
}

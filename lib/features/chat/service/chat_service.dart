import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/model/message_model.dart';

class ChatService {
  /// Injectable for testability — defaults to the global instance so all
  /// existing call sites keep their behaviour unchanged.
  final FirebaseFirestore _db;
  ChatService({FirebaseFirestore? firestore})
    : _db = firestore ?? FirebaseFirestore.instance;

  Stream<List<ChannelModel>> watchUserChannels(String userId) {
    return _db
        .collection('channels')
        .where('memberIds', arrayContains: userId)
        .snapshots()
        .map((snap) {
          final list = snap.docs.map(ChannelModel.fromFirestore).toList();
          list.sort((a, b) {
            final at = a.lastMessageAt ?? a.createdAt;
            final bt = b.lastMessageAt ?? b.createdAt;
            return bt.compareTo(at);
          });
          return list;
        });
  }

  Stream<ChannelModel?> watchChannel(String channelId) {
    return _db
        .collection('channels')
        .doc(channelId)
        .snapshots()
        .map((s) => s.exists ? ChannelModel.fromFirestore(s) : null);
  }

  Stream<int> watchUnreadCount(String channelId, String userId) {
    return _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(ChannelMessageModel.fromFirestore)
              .where(
                (message) =>
                    message.senderId != userId &&
                    !message.seenBy.contains(userId),
              )
              .length,
        );
  }

  Stream<List<UserModel>> watchUsersByIds(List<String> userIds) {
    if (userIds.isEmpty) return Stream.value(const []);
    final sanitized = userIds.toSet().toList();
    final chunks = <List<String>>[];
    for (var i = 0; i < sanitized.length; i += 30) {
      final end = (i + 30 > sanitized.length) ? sanitized.length : i + 30;
      chunks.add(sanitized.sublist(i, end));
    }

    if (chunks.length == 1) {
      return _db
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunks.first)
          .snapshots()
          .map((snap) {
            final users = snap.docs.map(UserModel.fromFirestore).toList();
            users.sort(
              (a, b) =>
                  sanitized.indexOf(a.uid).compareTo(sanitized.indexOf(b.uid)),
            );
            return users;
          });
    }

    final controller = StreamController<List<UserModel>>();
    final latest = <String, UserModel>{};
    final subs = <StreamSubscription>[];

    void emitCombined() {
      final users = sanitized
          .where(latest.containsKey)
          .map((id) => latest[id]!)
          .toList();
      controller.add(users);
    }

    for (final chunk in chunks) {
      final sub = _db
          .collection('users')
          .where(FieldPath.documentId, whereIn: chunk)
          .snapshots()
          .listen((snap) {
            for (final doc in snap.docs) {
              latest[doc.id] = UserModel.fromFirestore(doc);
            }
            emitCombined();
          });
      subs.add(sub);
    }

    controller.onCancel = () async {
      for (final sub in subs) {
        await sub.cancel();
      }
    };
    return controller.stream;
  }

  Future<void> setUserPresence({
    required String userId,
    required bool isOnline,
  }) async {
    await _db.collection('users').doc(userId).set({
      'isOnline': isOnline,
      'lastSeenAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> createChannel({
    required String name,
    required String description,
    required String creatorId,
    List<String> initialMembers = const [],
  }) async {
    final doc = _db.collection('channels').doc();
    final channel = ChannelModel(
      id: doc.id,
      name: name,
      description: description,
      createdBy: creatorId,
      createdAt: DateTime.now(),
      memberIds: [creatorId, ...initialMembers],
    );
    await doc.set(channel.toFirestore());
  }

  Future<void> addMembers(String channelId, List<String> userIds) async {
    if (userIds.isEmpty) return;
    await _db.collection('channels').doc(channelId).update({
      'memberIds': FieldValue.arrayUnion(userIds),
    });
  }

  Future<void> removeMember(String channelId, String userId) async {
    await _db.collection('channels').doc(channelId).update({
      'memberIds': FieldValue.arrayRemove([userId]),
    });
  }

  Future<void> updateChannel(
    String channelId, {
    String? name,
    String? description,
  }) async {
    final updates = <String, dynamic>{};
    if (name != null) updates['name'] = name;
    if (description != null) updates['description'] = description;
    if (updates.isNotEmpty) {
      await _db.collection('channels').doc(channelId).update(updates);
    }
  }

  Future<void> deleteChannel(String channelId) async {
    await _db.collection('channels').doc(channelId).delete();
  }

  Stream<List<ChannelMessageModel>> watchMessages(String channelId) {
    return _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((s) => s.docs.map(ChannelMessageModel.fromFirestore).toList());
  }

  Future<void> sendMessage({
    required String channelId,
    required UserModel sender,
    required String text,
    MessageType type = MessageType.text,
    String? attachmentUrl,
    String? attachmentName,
    String? replyToId,
    String? replyToText,
    String? replyToSenderName,
  }) async {
    final msg = ChannelMessageModel(
      id: '',
      senderId: sender.uid,
      senderName: sender.name,
      text: text,
      type: type,
      attachmentUrl: attachmentUrl,
      attachmentName: attachmentName,
      createdAt: DateTime.now(),
      replyToId: replyToId,
      replyToText: replyToText,
      replyToSenderName: replyToSenderName,
      seenBy: [sender.uid],
    );

    final batch = _db.batch();
    final msgRef = _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .doc();
    batch.set(msgRef, msg.toFirestore());

    final preview = text.length > 60 ? '${text.substring(0, 60)}...' : text;
    batch.update(_db.collection('channels').doc(channelId), {
      'lastMessage': preview,
      'lastMessageAt': FieldValue.serverTimestamp(),
    });

    await batch.commit();
  }

  Future<void> editMessage({
    required String channelId,
    required String messageId,
    required String newText,
  }) async {
    await _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .doc(messageId)
        .update({'text': newText, 'edited': true});
  }

  Future<void> deleteMessage(String channelId, String messageId) async {
    await _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .doc(messageId)
        .delete();
  }

  Future<void> toggleReaction({
    required String channelId,
    required String messageId,
    required String emoji,
    required String userId,
  }) async {
    final ref = _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .doc(messageId);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(ref);
      final data = snap.data() as Map<String, dynamic>;
      final reactions = Map<String, dynamic>.from(
        data['reactions'] as Map? ?? {},
      );
      final users = List<String>.from(reactions[emoji] ?? []);

      if (users.contains(userId)) {
        users.remove(userId);
      } else {
        users.add(userId);
      }

      if (users.isEmpty) {
        reactions.remove(emoji);
      } else {
        reactions[emoji] = users;
      }

      tx.update(ref, {'reactions': reactions});
    });
  }

  Future<void> markSeen(
    String channelId,
    String messageId,
    String userId,
  ) async {
    await _db
        .collection('channels')
        .doc(channelId)
        .collection('messages')
        .doc(messageId)
        .update({
          'seenBy': FieldValue.arrayUnion([userId]),
        });
  }

  Future<void> markMessagesSeen(
    String channelId,
    String userId,
    List<ChannelMessageModel> messages,
  ) async {
    final unseen = messages
        .where((m) => m.senderId != userId && !m.seenBy.contains(userId))
        .toList();
    if (unseen.isEmpty) return;

    final batch = _db.batch();
    for (final message in unseen) {
      final ref = _db
          .collection('channels')
          .doc(channelId)
          .collection('messages')
          .doc(message.id);
      batch.update(ref, {
        'seenBy': FieldValue.arrayUnion([userId]),
      });
    }
    await batch.commit();
  }

  Future<void> setTyping({
    required String channelId,
    required String userId,
    required String userName,
    required bool isTyping,
  }) async {
    final ref = _db
        .collection('channels')
        .doc(channelId)
        .collection('typing')
        .doc(userId);

    if (isTyping) {
      await ref.set({
        'name': userName,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    } else {
      await ref.delete();
    }
  }

  Stream<List<String>> watchTyping(String channelId, String currentUserId) {
    return _db
        .collection('channels')
        .doc(channelId)
        .collection('typing')
        .snapshots()
        .map(
          (snap) => snap.docs
              .where((d) => d.id != currentUserId)
              .map((d) => d['name'] as String)
              .toList(),
        );
  }
}

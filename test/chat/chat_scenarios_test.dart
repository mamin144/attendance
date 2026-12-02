
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:attendance/features/auth/model/user_model.dart';
import 'package:attendance/features/chat/model/channel_model.dart';
import 'package:attendance/features/chat/model/message_model.dart';
import 'package:attendance/features/chat/service/chat_service.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Realistic team-chat scenarios (real in-memory Firestore): a project group
// is created, a message goes out, someone replies, opens, reads, and reacts.
// ─────────────────────────────────────────────────────────────────────────────

UserModel _user(String uid, {String name = '', String department = 'IT'}) {
  return UserModel(
    uid: uid,
    name: name.isEmpty ? uid : name,
    email: '$uid@company.test',
    phoneNumber: '0100000000',
    title: 'Staff',
    department: department,
    role: 'employee',
    createdAt: Timestamp.now(),
  );
}

void main() {
  late FakeFirebaseFirestore db;
  late ChatService chat;

  setUp(() {
    db = FakeFirebaseFirestore();
    chat = ChatService(firestore: db);
  });

  group('scenario: Nada opens a project group', () {
    test('the creator is automatically a member of the channel', () async {
      await chat.createChannel(
        name: 'QSD Tower – Handover',
        description: 'Site coordination for the handover week.',
        creatorId: 'nada',
        initialMembers: ['sara', 'omar'],
      );

      final snap = await db.collection('channels').get();
      expect(snap.docs, hasLength(1));
      expect(snap.docs.single.data()['memberIds'], ['nada', 'sara', 'omar']);
    });

    test('members can be added later and empty adds are a no-op', () async {
      await chat.createChannel(
        name: 'QSD Tower – Handover',
        description: 'Site coordination.',
        creatorId: 'nada',
      );
      final channelId = (await db.collection('channels').get()).docs.single.id;

      await chat.addMembers(channelId, const []);
      expect((await db.collection('channels').get()).docs.single.data()['memberIds'],
          ['nada']);

      await chat.addMembers(channelId, ['omar', 'omar']);
      var members = (await db.collection('channels').get()).docs.single.data()['memberIds'];
      expect(members, ['nada', 'omar']);

      // Rename proves updateChannel touches only what is asked.
      await chat.updateChannel(channelId, name: 'QSD Tower – Closed', description: null);
      final channel = (await db.collection('channels').get()).docs.single.data();
      expect(channel['name'], 'QSD Tower – Closed');
      expect(channel['description'], 'Site coordination.');
    });

    test('deleted channel disappears from the watch stream, missing reads give null',
        () async {
      await chat.createChannel(
        name: 'Temporary venting room',
        description: 'Delete after the project ships',
        creatorId: 'nada',
      );
      final channelId = (await db.collection('channels').get()).docs.single.id;

      var channel = await chat.watchChannel(channelId).first;
      expect(channel, isNotNull);

      await chat.deleteChannel(channelId);
      channel = await chat.watchChannel(channelId).first;
      expect(channel, isNull);
    });
  });

  group('scenario: Nahla sends a long site-update message', () {
    late String channelId;

    setUp(() async {
      await chat.createChannel(
        name: 'QSD Tower – Handover',
        description: 'Site coordination.',
        creatorId: 'nada',
        initialMembers: ['nahla'],
      );
      channelId = (await db.collection('channels').get()).docs.single.id;
    });

    test('message is stored and the channel preview is trimmed at 60 chars',
        () async {
      final longText =
          'The concrete pour on floor 12 is done and the scaffolding '
          'move starts first thing tomorrow morning, please clear the path.';

      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nahla', name: 'Nahla', department: 'Sales'),
        text: longText,
      );

      final messages = await chat.watchMessages(channelId).first;
      expect(messages, hasLength(1));
      final msg = messages.single;
      expect(msg.senderId, 'nahla');
      expect(msg.seenBy, contains('nahla')); // sender counts as seen
      expect(msg.type, MessageType.text);

      final channel = (await db.collection('channels').get()).docs.single.data();
      expect(channel['lastMessage'], '${longText.substring(0, 60)}...');

      // Messenger's own sending must NOT show up as unread for herself.
      final unread = await chat.watchUnreadCount(channelId, 'nahla').first;
      expect(unread, 0);
      // …but Nada has a new unread message.
      final nadaUnread = await chat.watchUnreadCount(channelId, 'nada').first;
      expect(nadaUnread, 1);
    });

    test('short messages are never truncated', () async {
      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nahla', name: 'Nahla'),
        text: 'Floor 12 done.',
      );
      final channel = (await db.collection('channels').get()).docs.single.data();
      expect(channel['lastMessage'], 'Floor 12 done.'); // no trailing ellipsis
    });

    test('with-file attachment keeps both url and name, typed as a file message', () async {
      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nahla', name: 'Nahla'),
        text: 'Site photos of this morning',
        type: MessageType.file,
        attachmentUrl: 'https://storage/chat/c/file-1.pdf',
        attachmentName: 'handover-checklist.pdf',
      );

      final messages = await chat.watchMessages(channelId).first;
      final msg = messages.single;
      expect(msg.type, MessageType.file);
      expect(msg.attachmentName, 'handover-checklist.pdf');
      expect(msg.attachmentUrl, contains('file-1.pdf'));
    });
  });

  group('scenario: read receipts, replies and edits', () {
    late String channelId;
    late String messageId;

    setUp(() async {
      await chat.createChannel(
        name: 'QSD Tower – Handover',
        description: 'x',
        creatorId: 'nada',
        initialMembers: ['nahla'],
      );
      channelId = (await db.collection('channels').get()).docs.single.id;
      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nahla', name: 'Nahla'),
        text: 'Floor 12 pour is finished.',
      );
      messageId = (await chat.watchMessages(channelId).first).single.id;
    });

    test('marking seen leaves your send receipts intact but nobody sees yours',
        () async {
      final messages = await chat.watchMessages(channelId).first;

      await chat.markMessagesSeen(channelId, 'nada', messages);

      final unread = await chat.watchUnreadCount(channelId, 'nada').first;
      expect(unread, 0);

      // Nothing should be written for messages already marked as seen by nadla.
      await chat.markMessagesSeen(channelId, 'nahla', messages); // sender sees own → no-op
      final stored = await chat.watchMessages(channelId).first;
      expect(stored.single.seenBy, containsAll(['nahla', 'nada']));
    });

    test('markSeen adds the reader exactly once', () async {
      await chat.markSeen(channelId, messageId, 'nada');
      await chat.markSeen(channelId, messageId, 'nada'); // duplicate open

      final stored = await chat.watchMessages(channelId).first;
      final seen = stored.single.seenBy.where((u) => u == 'nada').toList();
      expect(seen, hasLength(1)); // arrayUnion dedupes real Open events
    });

    test('editing rewrites the text and flags the message as edited', () async {
      await chat.editMessage(
        channelId: channelId,
        messageId: messageId,
        newText: 'Floor 12 pour pushed to Friday.',
      );

      final stored = await chat.watchMessages(channelId).first;
      final msg = stored.single;
      expect(msg.text, 'Floor 12 pour pushed to Friday.');
      expect(msg.edited, isTrue);
    });

    test('a reply keeps the quoted context for the reader', () async {
      final context = (await chat.watchMessages(channelId).first).single;

      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nada', name: 'Nada'),
        text: 'Understood — thanks for the update.',
        replyToId: context.id,
        replyToText: context.text,
        replyToSenderName: context.senderName,
      );

      final messages = await chat.watchMessages(channelId).first;
      final reply = messages.firstWhere((m) => m.replyToId == context.id);
      expect(reply.replyToText, 'Floor 12 pour is finished.');
      expect(reply.replyToSenderName, 'nahla');
      // deserialization spot-check: the round-trip keeps the reply keys.
      expect(reply.replyToId, isNotNull);
      expect(reply.replyToSenderName, isNotNull);
      expect(reply.replyToText, isNotNull);
      expect(reply.edited, anyOf(isTrue, isFalse));
    });

    test('deleted messages disappear from the stream', () async {
      await chat.deleteMessage(channelId, messageId);
      final stored = await chat.watchMessages(channelId).first;
      expect(stored, isEmpty);
    });
  });

  group('scenario: emoji reactions inside the group', () {
    late String channelId;
    late String messageId;

    setUp(() async {
      await chat.createChannel(name: 'G', description: 'x', creatorId: 'nada');
      channelId = (await db.collection('channels').get()).docs.single.id;
      await chat.sendMessage(
        channelId: channelId,
        sender: _user('nada', name: 'Nada'),
        text: 'It shipped!',
      );
      messageId = (await chat.watchMessages(channelId).first).single.id;
    });

    test('react toggles on, off, and cleans up the map when empty', () async {
      await chat.toggleReaction(
        channelId: channelId,
        messageId: messageId,
        emoji: '🎉',
        userId: 'nahla',
      );
      var msg = (await chat.watchMessages(channelId).first).single;
      expect(msg.reactions['🎉'], ['nahla']);

      // Same user → removal; empty group is cleaned out entirely.
      await chat.toggleReaction(
        channelId: channelId,
        messageId: messageId,
        emoji: '🎉',
        userId: 'nahla',
      );
      msg = (await chat.watchMessages(channelId).first).single;
      expect(msg.reactions, isNot(contains('🎉')));

      /// Two different users, then one of them withdraws.
      await chat.toggleReaction(
        channelId: channelId,
        messageId: messageId,
        emoji: '🎉',
        userId: 'nahla',
      );
      await chat.toggleReaction(
        channelId: channelId,
        messageId: messageId,
        emoji: '🎉',
        userId: 'omar',
      );
      await chat.toggleReaction(
        channelId: channelId,
        messageId: messageId,
        emoji: '🎉',
        userId: 'nahla',
      );
      msg = (await chat.watchMessages(channelId).first).single;
      expect(msg.reactions['🎉'], ['omar']);
    });
  });

  group('scenario: typing indicator in an open chat', () {
    late String channelId;

    setUp(() async {
      await chat.createChannel(name: 'G', description: 'x', creatorId: 'nada');
      channelId = (await db.collection('channels').get()).docs.single.id;
    });

    test('typing list excludes the typer himself and stops when he stops', () async {
      await chat.setTyping(
        channelId: channelId,
        userId: 'nahla',
        userName: 'Nahla',
        isTyping: true,
      );

      // Nada reads: someone (Nahla) is typing.
      var typing = await chat.watchTyping(channelId, 'nada').first;
      expect(typing, ['Nahla']);
      // Nahla does not see herself.
      typing = await chat.watchTyping(channelId, 'nahla').first;
      expect(typing, isEmpty);

      await chat.setTyping(
        channelId: channelId,
        userId: 'nahla',
        userName: 'Nahla',
        isTyping: false,
      );
      typing = await chat.watchTyping(channelId, 'nada').first;
      expect(typing, isEmpty);
    });
  });

  group('model round-trips without Firestore', () {
    test('ChannelModel tolerates missing optional fields', () async {
      await db.collection('channels').doc('ch1').set({
        'name': 'Only required keys',
        'description': '',
        'createdBy': 'u1',
        'createdAt': Timestamp.now(),
        'memberIds': <String>['u1'],
      });
      final channel = ChannelModel.fromFirestore(
        await db.collection('channels').doc('ch1').get(),
      );
      expect(channel.lastMessage, isNull);
      expect(channel.lastMessageAt, isNull);
      expect(channel.memberIds, ['u1']);
    });

    test('MessageModel falls back to text and now() for unknown values', () async {
      await db.collection('channels').doc('ch1').collection('messages').doc('m1').set({
        'type': 'carrier-pigeon', // unknown enum name
        'senderId': '',
        'senderName': '',
        'text': '',
      });
      final msg = ChannelMessageModel.fromFirestore(
        await db
            .collection('channels')
            .doc('ch1')
            .collection('messages')
            .doc('m1')
            .get(),
      );
      expect(msg.type, MessageType.text);
      expect(msg.edited, isFalse);
      expect(msg.seenBy, isEmpty);
      expect(msg.reactions, isEmpty);
      expect(msg.createdAt, isA<DateTime>());
    });
  });

  group('channel ordering in the chat list', () {
    test('most recent activity (message or creation) floats to the top',
        () async {
      // older channel created first…
      await db.collection('channels').doc('old').set({
        'name': 'Old group',
        'description': 'x',
        'createdBy': 'u1',
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1730000000000),
        'memberIds': <String>['u1'],
      });
      // …newer channel…
      await db.collection('channels').doc('new').set({
        'name': 'New group',
        'description': 'x',
        'createdBy': 'u1',
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1730100000000),
        'memberIds': <String>['u1'],
      });
      // …and then the OLD group receives a fresh message → it should surf top.
      await db.collection('channels').doc('old').update({
        'lastMessage': 'ping',
        'lastMessageAt': Timestamp.fromMillisecondsSinceEpoch(1730200000000),
      });

      final channels = await chat.watchUserChannels('u1').first;
      expect(channels.map((c) => c.id), ['old', 'new']);
    });
  });
}

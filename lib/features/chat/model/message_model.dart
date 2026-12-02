import 'package:cloud_firestore/cloud_firestore.dart';

enum MessageType { text, image, file }

class ChannelMessageModel {
  final String id;
  final String senderId;
  final String senderName;
  final String text;
  final MessageType type;
  final String? attachmentUrl;
  final String? attachmentName;
  final DateTime createdAt;
  final bool edited;
  final String? replyToId;
  final String? replyToText;
  final String? replyToSenderName;
  final Map<String, List<String>> reactions; // emoji -> [uids]
  final List<String> seenBy;

  const ChannelMessageModel({
    required this.id,
    required this.senderId,
    required this.senderName,
    required this.text,
    required this.type,
    this.attachmentUrl,
    this.attachmentName,
    required this.createdAt,
    this.edited = false,
    this.replyToId,
    this.replyToText,
    this.replyToSenderName,
    this.reactions = const {},
    this.seenBy = const [],
  });

  factory ChannelMessageModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    final rawReactions = (data['reactions'] as Map<String, dynamic>?) ?? {};
    return ChannelMessageModel(
      id: doc.id,
      senderId: data['senderId'] ?? '',
      senderName: data['senderName'] ?? '',
      text: data['text'] ?? '',
      type: MessageType.values.firstWhere(
        (e) => e.name == (data['type'] ?? 'text'),
        orElse: () => MessageType.text,
      ),
      attachmentUrl: data['attachmentUrl'],
      attachmentName: data['attachmentName'],
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      edited: data['edited'] ?? false,
      replyToId: data['replyToId'],
      replyToText: data['replyToText'],
      replyToSenderName: data['replyToSenderName'],
      reactions: rawReactions.map(
        (k, v) => MapEntry(k, List<String>.from(v as List)),
      ),
      seenBy: List<String>.from(data['seenBy'] ?? []),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'senderId': senderId,
    'senderName': senderName,
    'text': text,
    'type': type.name,
    if (attachmentUrl != null) 'attachmentUrl': attachmentUrl,
    if (attachmentName != null) 'attachmentName': attachmentName,
    'createdAt': FieldValue.serverTimestamp(),
    'edited': edited,
    if (replyToId != null) 'replyToId': replyToId,
    if (replyToText != null) 'replyToText': replyToText,
    if (replyToSenderName != null) 'replyToSenderName': replyToSenderName,
    'reactions': reactions,
    'seenBy': seenBy,
  };
}

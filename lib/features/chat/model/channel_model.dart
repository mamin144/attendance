import 'package:cloud_firestore/cloud_firestore.dart';

class ChannelModel {
  final String id;
  final String name;
  final String description;
  final String createdBy;
  final DateTime createdAt;
  final List<String> memberIds;
  final String? lastMessage;
  final DateTime? lastMessageAt;

  const ChannelModel({
    required this.id,
    required this.name,
    required this.description,
    required this.createdBy,
    required this.createdAt,
    required this.memberIds,
    this.lastMessage,
    this.lastMessageAt,
  });

  factory ChannelModel.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>;
    return ChannelModel(
      id: doc.id,
      name: data['name'] ?? '',
      description: data['description'] ?? '',
      createdBy: data['createdBy'] ?? '',
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      memberIds: List<String>.from(data['memberIds'] ?? []),
      lastMessage: data['lastMessage'],
      lastMessageAt: (data['lastMessageAt'] as Timestamp?)?.toDate(),
    );
  }

  Map<String, dynamic> toFirestore() => {
    'name': name,
    'description': description,
    'createdBy': createdBy,
    'createdAt': Timestamp.fromDate(createdAt),
    'memberIds': memberIds,
  };

  ChannelModel copyWith({
    List<String>? memberIds,
    String? lastMessage,
    DateTime? lastMessageAt,
  }) => ChannelModel(
    id: id,
    name: name,
    description: description,
    createdBy: createdBy,
    createdAt: createdAt,
    memberIds: memberIds ?? this.memberIds,
    lastMessage: lastMessage ?? this.lastMessage,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
  );
}

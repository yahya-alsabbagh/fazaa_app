import 'package:cloud_firestore/cloud_firestore.dart';

class InboxMessage {
  final String id;
  final String title;
  final String body;
  final bool isRead;
  final DateTime createdAt;
  final String type;

  InboxMessage({
    required this.id,
    required this.title,
    required this.body,
    required this.isRead,
    required this.createdAt,
    this.type = 'system',
  });

  factory InboxMessage.fromFirestore(DocumentSnapshot doc) {
    final data = doc.data() as Map<String, dynamic>? ?? {};
    return InboxMessage(
      id: doc.id,
      title: data['title'] ?? 'بدون عنوان',
      body: data['body'] ?? '',
      isRead: data['isRead'] ?? false,
      createdAt: (data['createdAt'] as Timestamp?)?.toDate() ?? DateTime.now(),
      type: data['type'] ?? 'system',
    );
  }
}

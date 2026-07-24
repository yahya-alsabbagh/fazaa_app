import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/inbox_message.dart';

class InboxService extends ChangeNotifier {
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final FirebaseAuth _auth = FirebaseAuth.instance;

  List<InboxMessage> _messages = [];
  bool _isLoading = false;

  List<InboxMessage> get messages => _messages;
  bool get isLoading => _isLoading;

  int get unreadCount => _messages.where((m) => !m.isRead).length;

  InboxService() {
    _auth.authStateChanges().listen((user) {
      if (user != null) {
        _listenToInbox(user.uid);
      } else {
        _messages = [];
        notifyListeners();
      }
    });
  }

  void _listenToInbox(String uid) {
    _firestore
        .collection('users')
        .doc(uid)
        .collection('inbox')
        .orderBy('createdAt', descending: true)
        .snapshots()
        .listen((snapshot) {
      _messages = snapshot.docs.map((doc) => InboxMessage.fromFirestore(doc)).toList();
      notifyListeners();
    }, onError: (e) {
      debugPrint('[InboxService] Error listening to inbox: $e');
    });
  }

  Future<void> markAsRead(String messageId) async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('inbox')
          .doc(messageId)
          .update({'isRead': true});
    } catch (e) {
      debugPrint('[InboxService] Error marking message as read: $e');
    }
  }

  Future<void> markAllAsRead() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      final unreadDocs = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('inbox')
          .where('isRead', isEqualTo: false)
          .get();

      final batch = _firestore.batch();
      for (var doc in unreadDocs.docs) {
        batch.update(doc.reference, {'isRead': true});
      }
      await batch.commit();
    } catch (e) {
      debugPrint('[InboxService] Error marking all as read: $e');
    }
  }

  Future<void> deleteMessage(String messageId) async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('inbox')
          .doc(messageId)
          .delete();
    } catch (e) {
      debugPrint('[InboxService] Error deleting message: $e');
    }
  }

  Future<void> deleteAllMessages() async {
    final user = _auth.currentUser;
    if (user == null) return;

    try {
      final allDocs = await _firestore
          .collection('users')
          .doc(user.uid)
          .collection('inbox')
          .get();

      final batch = _firestore.batch();
      for (var doc in allDocs.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      debugPrint('[InboxService] Error deleting all messages: $e');
    }
  }
}

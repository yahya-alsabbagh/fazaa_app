import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';

class ClanService extends ChangeNotifier {

  Color _clanColor = AppTheme.cyberRed;
  String _clanName = '';
  String? _clanId;
  bool _hasClan = false;
  
  // Real-time User Data
  int _userGold = 0;
  int _userLevel = 1;
  
  bool _isInit = false;

  Color get clanColor => _clanColor;
  String get clanName => _clanName;
  String? get clanId => _clanId;
  bool get hasClan => _hasClan;
  int get userGold => _userGold;
  int get userLevel => _userLevel;
  bool get isInit => _isInit;

  Future<void> init() async {
    // 1. Listen to Auth State
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      if (user != null) {
        _listenToUserDoc(user.uid);
      } else {
        _resetLocalState();
        notifyListeners();
      }
    }, onError: (e) {
      debugPrint('[ClanService] Auth state error: $e');
    });

    _isInit = true;
    notifyListeners();
  }

  void _listenToUserDoc(String uid) {
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        _userGold = data['gold'] ?? 450;
        _userLevel = data['level'] ?? 10;
        
        final String? newClanId = data['clanId'];
        
        if (newClanId != _clanId) {
          _clanId = newClanId;
          _hasClan = newClanId != null;
          
          if (_hasClan) {
            _listenToClanDoc(newClanId!);
          } else {
             _clanName = '';
             _clanColor = AppTheme.cyberRed;
             notifyListeners();
          }
        }
        notifyListeners();
      } else {
        // Create initial user doc if missing
        FirebaseFirestore.instance.collection('users').doc(uid).set({
          'gold': 450,
          'level': 10,
          'clanId': null,
        }, SetOptions(merge: true));
      }
    }, onError: (e) {
      debugPrint('[ClanService] Error listening to user doc: $e');
    });
  }

  void _listenToClanDoc(String clanDocId) {
    FirebaseFirestore.instance
        .collection('clans')
        .doc(clanDocId)
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        _clanName = data['name'] ?? '';
        final int colorValue = data['color'] ?? AppTheme.cyberRed.toARGB32();
        _clanColor = Color(colorValue);
        
        // Members list listening can be done here or in UI
        notifyListeners();
      }
    }, onError: (e) {
      debugPrint('[ClanService] Error listening to clan doc: $e');
    });
  }

  void _resetLocalState() {
     _clanId = null;
     _hasClan = false;
     _clanName = '';
     _clanColor = AppTheme.cyberRed;
     _userGold = 0;
     _userLevel = 1;
  }

  Future<void> updateClanColor(Color newColor) async {
    if (_clanId == null) return;
    
    try {
      await FirebaseFirestore.instance
          .collection('clans')
          .doc(_clanId)
          .update({'color': newColor.toARGB32()});
      
      _clanColor = newColor;
      notifyListeners();
    } catch (e) {
      debugPrint('[ClanService] Update Color Error: $e');
    }
  }

  // ── Database Operations (Phase 3, 4, 5) ──────────────────────────────────

  Future<void> joinClan(String clanId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    try {
      final batch = FirebaseFirestore.instance.batch();
      
      final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
      final clanRef = FirebaseFirestore.instance.collection('clans').doc(clanId);

      batch.update(userRef, {'clanId': clanId});
      batch.update(clanRef, {
        'memberIds': FieldValue.arrayUnion([user.uid])
      });

      await batch.commit();
    } catch (e) {
      debugPrint('[ClanService] Join Clan Error: $e');
    }
  }

  Future<bool> createClan(String name, Color color) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;

    if (_userGold >= 100) {
      try {
        final batch = FirebaseFirestore.instance.batch();
        
        final newClanRef = FirebaseFirestore.instance.collection('clans').doc();
        final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);

        // 1. Create Clan Document
        batch.set(newClanRef, {
          'name': name,
          'color': color.toARGB32(),
          'leaderId': user.uid,
          'memberIds': [user.uid],
          'territories': 0, // Default start
          'createdAt': FieldValue.serverTimestamp(),
        });

        // 2. Update User Document (Deduct gold & set clanId)
        batch.update(userRef, {
          'clanId': newClanRef.id,
          'gold': FieldValue.increment(-100),
        });

        await batch.commit();
        return true;
      } catch (e) {
        debugPrint('[ClanService] Create Clan Error: $e');
        return false;
      }
    }
    return false; // Not enough gold
  }

  Future<void> leaveClan() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || _clanId == null) return;

    try {
      final batch = FirebaseFirestore.instance.batch();
      
      final userRef = FirebaseFirestore.instance.collection('users').doc(user.uid);
      final clanRef = FirebaseFirestore.instance.collection('clans').doc(_clanId);

      batch.update(userRef, {'clanId': null});
      batch.update(clanRef, {
        'memberIds': FieldValue.arrayRemove([user.uid])
      });
      // (Optional future Logic: If no members left or leader leaves, dissolve clan or transfer leadership).

      await batch.commit();
      _resetLocalState();
      notifyListeners();
    } catch (e) {
      debugPrint('[ClanService] Leave Clan Error: $e');
    }
  }
}

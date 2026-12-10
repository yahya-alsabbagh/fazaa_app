import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/game_rules.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';

class ClanService extends ChangeNotifier with WidgetsBindingObserver {

  Color _clanColor = AppTheme.cyberRed;
  String _clanName = '';
  String? _clanId;
  bool _hasClan = false;
  
  // Real-time User Data
  int _userGold = 0;
  int _userLevel = 1;
  int _energy = 100;
  int _captureCount = 0;
  int _power = 0;
  Map<String, int> _resources = const {};
  int _gems = 0;
  BuildersState _builders = BuildersState.empty;
  int _extraConvoySlots = 0;

  bool _isInit = false;
  String _playerName = 'لاعب';
  Timer? _energyTimer;

  Color get clanColor => _clanColor;
  String get clanName => _clanName;
  String? get clanId => _clanId;
  bool get hasClan => _hasClan;
  int get userGold => _userGold;
  int get userLevel => _userLevel;
  int get energy => _energy;
  int get captureCount => _captureCount;
  int get power => _power;
  bool get isInit => _isInit;
  String get playerName => _playerName;
  // موارد نظام الحصاد (حديد/نفط/خردة تقنية) — الذهب عملة موحّدة، يبقى بـ[userGold].
  Map<String, int> get resources => _resources;

  /// الجواهر وحالة العمّال (المواصفات 17.1) — يكتبها السيرفر وحده.
  int get gems => _gems;
  BuildersState get builders => _builders;

  /// العربات الإضافية المفتوحة من العرض الخاص (`users/{uid}.extraConvoySlots`، د25).
  int get extraConvoySlots => _extraConvoySlots;

  @override
  void dispose() {
    _energyTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> init() async {
    WidgetsBinding.instance.addObserver(this);
    
    // 1. Listen to Auth State
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      if (user != null) {
        _listenToUserDoc(user.uid);
        _startEnergyTimer();
        _setOnlineStatus(true, uid: user.uid);
      } else {
        _setOnlineStatus(false);
        _resetLocalState();
        _energyTimer?.cancel();
        notifyListeners();
      }
    }, onError: (e) {
      debugPrint('[ClanService] Auth state error: $e');
    });

    _isInit = true;
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_currentUid == null) return;
    
    if (state == AppLifecycleState.resumed) {
      _setOnlineStatus(true);
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.detached || state == AppLifecycleState.inactive) {
      _setOnlineStatus(false);
    }
  }

  void _setOnlineStatus(bool isOnline, {String? uid}) {
    final targetUid = uid ?? _currentUid;
    if (targetUid == null) return;
    
    FirebaseFirestore.instance.collection('users').doc(targetUid).set({
      'isOnline': isOnline,
      'lastSeen': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true)).catchError((e) => debugPrint('[ClanService] Error setting online status: $e'));
  }

  void _startEnergyTimer() {
    _energyTimer?.cancel();
    _energyTimer = Timer.periodic(const Duration(seconds: 60), (timer) {
      if (_currentUid != null && _energy < 100) {
        int newEnergy = _energy + 5;
        if (newEnergy > 100) newEnergy = 100;
        FirebaseFirestore.instance.collection('users').doc(_currentUid).update({
          'energy': newEnergy,
        });
      }
    });
  }

  String? _currentUid;

  void _listenToUserDoc(String uid) {
    _currentUid = uid;
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .snapshots()
        .listen((DocumentSnapshot snapshot) {
      if (snapshot.exists) {
        final data = snapshot.data() as Map<String, dynamic>;
        _userGold = data['gold'] ?? 450;
        _userLevel = data['level'] ?? 10;
        _energy = data['energy'] ?? 100;
        _captureCount = data['captureCount'] ?? 0;
        _power = data['power'] ?? 0;
        final rawResources = data['resources'];
        _resources = rawResources is Map
            ? rawResources.map((k, v) => MapEntry(k.toString(), (v as num?)?.toInt() ?? 0))
            : const {};
        _gems = (data['gems'] as num?)?.toInt() ?? 0;
        _builders = BuildersState.fromMap(data['builders']);
        _extraConvoySlots = (data['extraConvoySlots'] as num?)?.toInt() ?? 0;
        if (data.containsKey('playerName')) {
          _playerName = data['playerName'];
        } else if (_playerName == 'لاعب') {
          _playerName = 'لاعب_${1000 + (uid.hashCode.abs() % 9000)}';
        }
        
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
        // Create initial user doc with sequential ID
        _createInitialUser(uid);
      }
    }, onError: (e) async {
      debugPrint('[ClanService] Error listening to user doc: $e');
      if (e is FirebaseException && (e.code == 'permission-denied' || e.code == 'unauthenticated')) {
        debugPrint('[ClanService] Auth invalid or deleted. Signing out to recover...');
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInAnonymously();
      }
    });
  }

  Future<void> _createInitialUser(String uid) async {
    final counterRef = FirebaseFirestore.instance.collection('system').doc('counters');
    
    try {
      final int newId = await FirebaseFirestore.instance.runTransaction((transaction) async {
        final counterSnap = await transaction.get(counterRef);
        int currentCount = 1000;
        if (counterSnap.exists) {
          final data = counterSnap.data();
          currentCount = data?['userCount'] ?? 1000;
        }
        transaction.set(counterRef, {'userCount': currentCount + 1}, SetOptions(merge: true));
        return currentCount;
      });

      _playerName = 'لاعب_$newId';
      notifyListeners(); // Update UI immediately

      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'playerId': newId.toString(),
        'playerName': _playerName,
        'gold': 450,
        'level': 10,
        'energy': 100,
        'power': 0,
        'captureCount': 0,
        'clanId': null,
        'clanName': '',
      }, SetOptions(merge: true));
      
    } catch (e) {
      debugPrint('[ClanService] Error creating initial user: $e');
      await FirebaseFirestore.instance.collection('users').doc(uid).set({
        'playerId': uid.length > 8 ? uid.substring(0, 8) : uid, // Fallback if transaction fails
        'playerName': _playerName,
        'gold': 450,
        'level': 10,
        'energy': 100,
        'captureCount': 0,
        'clanId': null,
        'clanName': '',
      }, SetOptions(merge: true));
    }
  }

  Future<String?> updatePlayerName(String newName) async {
    if (_currentUid == null) return 'No active user';
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUid).set({
        'playerName': newName,
      }, SetOptions(merge: true));
      _playerName = newName;
      notifyListeners();
      return null; // Success
    } catch (e) {
      debugPrint('[ClanService] Error updating player name: $e');
      return e.toString();
    }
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
        // Update clan name in user document to sync with Firestore
        if (_currentUid != null && _clanName.isNotEmpty) {
          FirebaseFirestore.instance.collection('users').doc(_currentUid).set({
            'clanName': _clanName,
          }, SetOptions(merge: true));
        }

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
     _gems = 0;
     _builders = BuildersState.empty;
     _extraConvoySlots = 0;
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

  Future<void> deductEnergyAndIncrementCapture() async {
    if (_currentUid == null) return;
    int newEnergy = _energy - 5;
    if (newEnergy < 0) newEnergy = 0;
    int newCount = _captureCount + 1;
    
    // Update local immediately for responsive UI
    _energy = newEnergy;
    _captureCount = newCount;
    notifyListeners();

    await FirebaseFirestore.instance.collection('users').doc(_currentUid).update({
      'energy': newEnergy,
      'captureCount': newCount,
    });
  }

  Future<bool> deductGold(int amount) async {
    if (_currentUid == null || _userGold < amount) return false;
    
    // Optimistic update
    _userGold -= amount;
    notifyListeners();
    
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUid).update({
        'gold': _userGold,
      });
      return true;
    } catch (e) {
      debugPrint('[ClanService] Error deducting gold: $e');
      // Revert optimistic update
      _userGold += amount;
      notifyListeners();
      return false;
    }
  }

  Future<void> addPower(int amount) async {
    if (_currentUid == null) return;
    
    _power += amount;
    notifyListeners();
    
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUid).update({
        'power': _power,
      });
    } catch (e) {
      debugPrint('[ClanService] Error updating power: $e');
      _power -= amount;
      notifyListeners();
    }
  }

  Future<void> setPower(int newPower) async {
    if (_currentUid == null || _power == newPower) return;
    
    _power = newPower;
    notifyListeners();
    
    try {
      await FirebaseFirestore.instance.collection('users').doc(_currentUid).update({
        'power': _power,
      });
    } catch (e) {
      debugPrint('[ClanService] Error setting power: $e');
    }
  }
}

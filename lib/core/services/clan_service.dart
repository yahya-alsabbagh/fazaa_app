import 'dart:async';
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/game_rules.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../theme/app_theme.dart';

/// سقف أعضاء العشيرة عند التأسيس (المواصفات 14.1). يكبر لاحقاً بشجرة التحديثات.
const int kClanMemberCapStart = 20;

/// كلفة تأسيس عشيرة بالذهب.
const int kClanCreateGoldCost = 100;

/// سقف نواب القائد (المواصفات 14.2).
const int kClanMaxDeputies = 3;

class ClanService extends ChangeNotifier {

  Color _clanColor = AppTheme.clanColors.first;
  String _clanName = '';
  String? _clanId;
  bool _hasClan = false;
  String _description = '';
  String? _leaderId;
  List<String> _memberIds = const [];
  List<String> _deputyIds = const [];
  int _memberCap = kClanMemberCapStart;
  StreamSubscription<DocumentSnapshot>? _clanSub;
  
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
  String get description => _description;
  String? get leaderId => _leaderId;

  /// الأعضاء بترتيب الانضمام (الأقدم أولاً).
  List<String> get memberIds => _memberIds;
  int get memberCap => _memberCap;
  bool get isLeader => _currentUid != null && _currentUid == _leaderId;

  /// النواب بترتيب التعيين: الأول يرث القيادة إذا طلع القائد.
  List<String> get deputyIds => _deputyIds;
  bool isDeputy(String uid) => _deputyIds.contains(uid);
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
    _clanSub?.cancel();
    _energyTimer?.cancel();
    super.dispose();
  }

  Future<void> init() async {
    // 1. Listen to Auth State
    FirebaseAuth.instance.authStateChanges().listen((User? user) {
      if (user != null) {
        _listenToUserDoc(user.uid);
        _startEnergyTimer();
      } else {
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
            _clearClan();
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
    _clanSub?.cancel();
    _clanSub = FirebaseFirestore.instance.collection('clans').doc(clanDocId).snapshots().listen((snapshot) {
      final data = snapshot.data();
      final members = ((data?['memberIds'] as List?) ?? const []).whereType<String>().toList();
      // العشيرة انحلّت أو اللاعب ما بقى بقائمتها: نرجعه بلا عشيرة.
      if (data == null || !members.contains(_currentUid)) {
        _hasClan = false;
        _clanId = null;
        _clearClan();
        if (_currentUid != null) {
          FirebaseFirestore.instance
              .collection('users')
              .doc(_currentUid)
              .set({'clanId': null, 'clanName': ''}, SetOptions(merge: true))
              .catchError((e) => debugPrint('[ClanService] clear clan: $e'));
        }
        return;
      }
      _clanName = data['name'] ?? '';
      _clanColor = Color((data['color'] as num?)?.toInt() ?? AppTheme.clanColors.first.toARGB32());
      _description = (data['description'] as String?) ?? '';
      _leaderId = data['leaderId'] as String?;
      _memberIds = members;
      _deputyIds = ((data['deputyIds'] as List?) ?? const []).whereType<String>().where(members.contains).toList();
      _memberCap = (data['memberCap'] as num?)?.toInt() ?? kClanMemberCapStart;
      // اسم العشيرة بوثيقة اللاعب (يبين بجنب اسمه بالدردشة).
      if (_currentUid != null && _clanName.isNotEmpty) {
        FirebaseFirestore.instance.collection('users').doc(_currentUid).set({
          'clanName': _clanName,
        }, SetOptions(merge: true));
      }
      notifyListeners();
    }, onError: (e) {
      debugPrint('[ClanService] Error listening to clan doc: $e');
    });
  }

  void _clearClan() {
    _clanSub?.cancel();
    _clanSub = null;
    _clanName = '';
    _clanColor = AppTheme.clanColors.first;
    _description = '';
    _leaderId = null;
    _memberIds = const [];
    _deputyIds = const [];
    _memberCap = kClanMemberCapStart;
    notifyListeners();
  }

  void _resetLocalState() {
     _clanId = null;
     _hasClan = false;
     _clearClan();
     _userGold = 0;
     _gems = 0;
     _builders = BuildersState.empty;
     _extraConvoySlots = 0;
     _userLevel = 1;
  }

  /// القائد يغيّر لون الراية والوصف (القواعد تمنع غيره).
  Future<String?> updateClanProfile({required Color color, required String description}) async {
    if (_clanId == null || !isLeader) return 'بس القائد يگدر يعدّل العشيرة';
    try {
      await FirebaseFirestore.instance.collection('clans').doc(_clanId).update({
        'color': color.toARGB32(),
        'description': description.trim(),
      });
      return null;
    } catch (e) {
      debugPrint('[ClanService] Update profile error: $e');
      return 'ما انحفظ التعديل، جرّب مرة ثانية';
    }
  }

  /// القائد يعيّن عضواً نائباً أو يعزله. النائب الجديد ينضاف آخر القائمة.
  Future<String?> setDeputy(String uid, bool deputy) async {
    if (_clanId == null || !isLeader) return 'بس القائد يعيّن النواب';
    if (deputy && _deputyIds.length >= kClanMaxDeputies) return 'الحد $kClanMaxDeputies نواب';
    try {
      await FirebaseFirestore.instance.collection('clans').doc(_clanId).update({
        'deputyIds': deputy ? FieldValue.arrayUnion([uid]) : FieldValue.arrayRemove([uid]),
      });
      return null;
    } catch (e) {
      debugPrint('[ClanService] setDeputy error: $e');
      return 'ما انحفظ التغيير، جرّب مرة ثانية';
    }
  }

  // ── الانضمام والتأسيس والمغادرة ─────────────────────────────

  Future<String?> joinClan(String clanId) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'سجّل دخولك أولاً';
    if (_hasClan) return 'انت بعشيرة. اطلع منها أول';
    try {
      final batch = FirebaseFirestore.instance.batch();
      batch.set(FirebaseFirestore.instance.collection('users').doc(user.uid), {'clanId': clanId}, SetOptions(merge: true));
      batch.update(FirebaseFirestore.instance.collection('clans').doc(clanId), {
        'memberIds': FieldValue.arrayUnion([user.uid])
      });
      await batch.commit();
      return null;
    } on FirebaseException catch (e) {
      debugPrint('[ClanService] Join Clan Error: $e');
      return e.code == 'permission-denied' ? 'العشيرة ممتلئة أو ما تگدر تنضم هسه' : 'ما صار الانضمام، جرّب مرة ثانية';
    }
  }

  Future<String?> createClan(String name, Color color, {String description = ''}) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return 'سجّل دخولك أولاً';
    final clean = name.trim();
    if (clean.length < 2 || clean.length > 24) return 'اسم العشيرة من 2 إلى 24 حرف';
    if (_userGold < kClanCreateGoldCost) return 'ما عندك ذهب كافي (تحتاج $kClanCreateGoldCost)';
    try {
      final batch = FirebaseFirestore.instance.batch();
      final newClanRef = FirebaseFirestore.instance.collection('clans').doc();
      batch.set(newClanRef, {
        'name': clean,
        'color': color.toARGB32(),
        'description': description.trim(),
        'leaderId': user.uid,
        'memberIds': [user.uid],
        'createdAt': FieldValue.serverTimestamp(),
      });
      batch.update(FirebaseFirestore.instance.collection('users').doc(user.uid), {
        'clanId': newClanRef.id,
        'gold': FieldValue.increment(-kClanCreateGoldCost),
      });
      await batch.commit();
      return null;
    } catch (e) {
      debugPrint('[ClanService] Create Clan Error: $e');
      return 'ما تأسست العشيرة، جرّب مرة ثانية';
    }
  }

  /// المغادرة. القائد يطلع إذا عنده نائب، والقيادة تنتقل لأول نائب. إذا بقى
  /// وحده تنحل العشيرة.
  Future<String?> leaveClan() async {
    final user = FirebaseAuth.instance.currentUser;
    final clanId = _clanId;
    if (user == null || clanId == null) return null;
    final alone = _memberIds.length <= 1;
    if (isLeader && !alone && _deputyIds.isEmpty) return 'عيّن نائب أول، حتى تنتقل له القيادة';
    final db = FirebaseFirestore.instance;
    final clanRef = db.collection('clans').doc(clanId);
    final userRef = db.collection('users').doc(user.uid);
    try {
      await db.runTransaction((tx) async {
        final snap = await tx.get(clanRef);
        final data = snap.data();
        tx.set(userRef, {'clanId': null, 'clanName': ''}, SetOptions(merge: true));
        if (data == null) return;
        final members = ((data['memberIds'] as List?) ?? const []).whereType<String>().toList();
        final deputies = ((data['deputyIds'] as List?) ?? const []).whereType<String>().toList();
        if (!members.contains(user.uid)) return;
        if (members.length == 1) {
          tx.delete(clanRef);
          return;
        }
        final update = <String, dynamic>{
          'memberIds': members.where((m) => m != user.uid).toList(),
        };
        if (data['leaderId'] == user.uid) {
          if (deputies.isEmpty) throw StateError('no-deputy');
          update['leaderId'] = deputies.first;
          update['deputyIds'] = deputies.skip(1).toList();
        } else if (data.containsKey('deputyIds')) {
          update['deputyIds'] = deputies.where((d) => d != user.uid).toList();
        }
        tx.update(clanRef, update);
      });
      _resetClanOnly();
      return null;
    } on StateError {
      return 'عيّن نائب أول، حتى تنتقل له القيادة';
    } catch (e) {
      debugPrint('[ClanService] Leave Clan Error: $e');
      return 'ما صارت المغادرة، جرّب مرة ثانية';
    }
  }

  void _resetClanOnly() {
    _clanId = null;
    _hasClan = false;
    _clearClan();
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

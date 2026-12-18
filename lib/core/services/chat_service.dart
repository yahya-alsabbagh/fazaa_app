import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter/widgets.dart';
import 'package:latlong2/latlong.dart';

import '../models/chat_models.dart';
import 'clan_service.dart';
import 'h3_service_interface.dart';
import 'location_service.dart';
import 'player_base_service.dart';
import 'resource_service.dart';

/// رابط القاعدة الحية (Realtime Database ببلجيكا). نفس `RTDB_URL` بـfunctions/chat.js.
const kChatDatabaseUrl = 'https://fazaa-sspiq-433f2-default-rtdb.europe-west1.firebasedatabase.app';

/// بطاقة لاعب للعرض بالدردشة: الاسم ومستوى مركز القيادة والعشيرة، تُقرأ من
/// بيانات اللاعب نفسها (مو من الرسالة) وتنحفظ بالذاكرة طول الجلسة.
class ChatPlayer {
  final String uid;
  final String name;
  final int level;
  final String clanName;
  const ChatPlayer({required this.uid, required this.name, required this.level, this.clanName = ''});
}

/// الدردشة والحضور (المواصفات د28، التفاصيل في docs/chat.md).
///
/// - **متصل**: `presence/{uid}` موجود وقت ما اللعبة ظاهرة، وتمسحه القاعدة
///   الحية بنفسها لما ينقطع الاتصال. اللاعب اللي مخفي حالته ما يكتبه.
/// - **متصلين بمنطقتك**: `zones/{cell}/{uid}`، والخلية H3 بدقة 6 (عرضها نحو
///   7 كم) من موقع اللاعب الحي. ما تنعرض مسافة ولا ترتيب حسب القرب، والخلية
///   تتحدث بس لما يطلع منها.
/// - **الغرف**: `clan_<id>` لأعضاء العشيرة، و`city_<id>` لمجلس المدينة (أقرب
///   مدينة لقاعدة اللاعب)، و`dm_<a>_<b>` للخاص.
/// - الضيف يقرأ بس، والكتابة تحتاج حساب موثّق برقم الهاتف (قواعد القاعدة الحية).
class ChatService extends ChangeNotifier {
  ChatService({
    required this.location,
    required this.bases,
    required this.resources,
    required this.clans,
  }) {
    _db = FirebaseDatabase.instanceFor(app: Firebase.app(), databaseURL: kChatDatabaseUrl);
    _authSub = FirebaseAuth.instance.authStateChanges().listen(_onAuth);
    _lifecycle = AppLifecycleListener(onShow: _onShow, onHide: _onHide, onResume: _onShow, onPause: _onHide);
    location.addListener(_onLocation);
    bases.addListener(_onBase);
    resources.addListener(_onBase);
    clans.addListener(_onClan);
  }

  final LocationService location;
  final PlayerBaseService bases;
  final ResourceService resources;
  final ClanService clans;

  late final FirebaseDatabase _db;
  StreamSubscription<User?>? _authSub;
  AppLifecycleListener? _lifecycle;
  final List<StreamSubscription> _userSubs = [];
  StreamSubscription? _clanLastSub;
  StreamSubscription? _clanReadSub;

  String? _uid;
  bool _connected = false;
  bool _visible = true;

  bool _hideOnline = false;
  DmPolicy _dmPolicy = DmPolicy.all;
  Set<String> _blocked = const {};
  List<DmThread> _threads = const [];
  String? _zone;
  String? _writtenZone;
  ChatCity? _city;
  String? _clanRoom;
  DateTime? _clanLastAt;
  String? _clanLastFrom;
  DateTime? _clanReadAt;
  DateTime _lastSent = DateTime.fromMillisecondsSinceEpoch(0);

  final Map<String, ChatPlayer> _players = {};
  final Map<String, Future<ChatPlayer>> _loading = {};
  H3ServiceBase? _h3;

  String? get uid => _uid;
  bool get hideOnline => _hideOnline;
  DmPolicy get dmPolicy => _dmPolicy;
  Set<String> get blocked => _blocked;
  List<DmThread> get threads => _threads;
  String? get zone => _zone;
  ChatCity? get city => _city;
  String? get clanRoom => _clanRoom;
  ChatConfig? get config => resources.config?.chat;

  int get unreadDms => _uid == null ? 0 : _threads.where((t) => t.unreadFor(_uid!) && !_blocked.contains(t.otherUid)).length;
  bool get clanUnread =>
      _clanLastAt != null && _clanLastFrom != _uid && (_clanReadAt == null || _clanLastAt!.isAfter(_clanReadAt!));
  int get unreadTotal => unreadDms + (clanUnread ? 1 : 0);

  DatabaseReference _ref(String path) => _db.ref(path);

  // ── الحساب والاتصال ─────────────────────────────────────

  void _onAuth(User? user) {
    for (final s in _userSubs) {
      s.cancel();
    }
    _userSubs.clear();
    if (_uid != null && user?.uid != _uid) _goOffline();
    _uid = user?.uid;
    _hideOnline = false;
    _dmPolicy = DmPolicy.all;
    _blocked = const {};
    _threads = const [];
    _writtenZone = null;
    _onClan();
    if (user == null) {
      notifyListeners();
      return;
    }
    final me = user.uid;
    _userSubs.add(_ref('.info/connected').onValue.listen((e) {
      _connected = e.snapshot.value == true;
      if (_connected) {
        _writtenZone = null;
        _syncPresence();
      }
    }));
    _userSubs.add(_ref('settings/$me').onValue.listen((e) {
      final v = e.snapshot.value;
      final m = v is Map ? v : const {};
      _hideOnline = m['hideOnline'] == true;
      _dmPolicy = switch (m['dm']) { 'clan' => DmPolicy.clan, 'none' => DmPolicy.none, _ => DmPolicy.all };
      _syncPresence();
      notifyListeners();
    }, onError: _log));
    _userSubs.add(_ref('blocks/$me').onValue.listen((e) {
      final v = e.snapshot.value;
      _blocked = v is Map ? v.keys.map((k) => k.toString()).toSet() : const {};
      notifyListeners();
    }, onError: _log));
    _userSubs.add(_ref('dms/$me').orderByChild('at').limitToLast(60).onValue.listen((e) {
      final list = <DmThread>[];
      for (final c in e.snapshot.children) {
        final t = DmThread.fromMap(c.key!, c.value);
        if (t != null) list.add(t);
      }
      list.sort((a, b) => b.at.compareTo(a.at));
      _threads = list;
      notifyListeners();
    }, onError: _log));
    _onBase();
    _onLocation();
    notifyListeners();
  }

  void _onShow() {
    if (_visible) return;
    _visible = true;
    _writtenZone = null;
    _syncPresence();
  }

  void _onHide() {
    if (!_visible) return;
    _visible = false;
    _goOffline();
  }

  bool get _shouldBeOnline => _uid != null && _connected && _visible && !_hideOnline;

  /// يكتب "متصل" وخلية المنطقة أو يمسحهن حسب الحالة.
  void _syncPresence() {
    final me = _uid;
    if (me == null || !_connected) return;
    if (!_shouldBeOnline) {
      _goOffline();
      return;
    }
    final p = _ref('presence/$me');
    p.onDisconnect().remove();
    p.set(ServerValue.timestamp).catchError(_log);
    _writeZone();
  }

  void _goOffline() {
    final me = _uid;
    if (me == null) return;
    _ref('presence/$me').remove().catchError(_log);
    final z = _writtenZone;
    if (z != null) {
      final r = _ref('zones/$z/$me');
      r.onDisconnect().cancel();
      r.remove().catchError(_log);
    }
    _writtenZone = null;
  }

  // ── المنطقة والمدينة ────────────────────────────────────

  void _onLocation() {
    final pos = location.lastPosition;
    final cfg = config;
    if (pos == null || cfg == null) return;
    try {
      _h3 ??= H3ServiceBase();
      final cell = _h3!.getH3Index(LatLng(pos.latitude, pos.longitude), resolution: cfg.zoneResolution).toRadixString(16);
      if (cell == _zone) return;
      _zone = cell;
      _writeZone();
      notifyListeners();
    } catch (e) {
      // h3-js ما تحمّل بعد بالمتصفح: نعيد المحاولة مع تحديث الموقع الجاي.
      debugPrint('[ChatService] zone: $e');
    }
  }

  void _writeZone() {
    final me = _uid;
    final z = _zone;
    if (me == null || z == null || !_shouldBeOnline || z == _writtenZone) return;
    final old = _writtenZone;
    if (old != null) {
      final r = _ref('zones/$old/$me');
      r.onDisconnect().cancel();
      r.remove().catchError(_log);
    }
    final r = _ref('zones/$z/$me');
    r.onDisconnect().remove();
    r.set(ServerValue.timestamp).catchError(_log);
    _writtenZone = z;
  }

  void _onBase() {
    final base = bases.myBase;
    final cfg = config;
    final city = (base == null || cfg == null) ? null : cfg.nearestCity(base.latitude, base.longitude);
    if (city?.id != _city?.id) {
      _city = city;
      notifyListeners();
    }
    if (_zone == null) _onLocation();
  }

  void _onClan() {
    final me = _uid;
    final room = (me != null && clans.clanId != null) ? 'clan_${clans.clanId}' : null;
    if (room == _clanRoom) return;
    _clanRoom = room;
    _clanLastSub?.cancel();
    _clanReadSub?.cancel();
    _clanLastAt = null;
    _clanReadAt = null;
    if (room != null && me != null) {
      _clanLastSub = _ref('rooms/$room/msgs').orderByKey().limitToLast(1).onValue.listen((e) {
        for (final c in e.snapshot.children) {
          final m = ChatMessage.fromMap(c.key!, c.value);
          _clanLastAt = m?.at;
          _clanLastFrom = m?.uid;
        }
        notifyListeners();
      }, onError: _log);
      _clanReadSub = _ref('reads/$me/$room').onValue.listen((e) {
        final v = e.snapshot.value;
        _clanReadAt = v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
        notifyListeners();
      }, onError: _log);
    }
    notifyListeners();
  }

  // ── القراءة ─────────────────────────────────────────────

  /// آخر [limit] رسالة بالغرفة، الأقدم أولاً.
  Stream<List<ChatMessage>> messages(String room, {int limit = 60}) =>
      _ref('rooms/$room/msgs').orderByKey().limitToLast(limit).onValue.map((e) {
        final list = <ChatMessage>[];
        for (final c in e.snapshot.children) {
          final m = ChatMessage.fromMap(c.key!, c.value);
          if (m != null && !_blocked.contains(m.uid)) list.add(m);
        }
        return list;
      });

  /// رسائل أقدم من [beforeKey] (للسحب لفوق).
  Future<List<ChatMessage>> olderMessages(String room, String beforeKey, {int limit = 40}) async {
    final snap = await _ref('rooms/$room/msgs').orderByKey().endBefore(beforeKey).limitToLast(limit).get();
    final list = <ChatMessage>[];
    for (final c in snap.children) {
      final m = ChatMessage.fromMap(c.key!, c.value);
      if (m != null && !_blocked.contains(m.uid)) list.add(m);
    }
    return list;
  }

  /// منو دا يكتب بالغرفة هسه (غيري).
  Stream<List<String>> typing(String room) => _ref('rooms/$room/typing').onValue.map((e) {
        final now = DateTime.now().millisecondsSinceEpoch;
        return [
          for (final c in e.snapshot.children)
            if (c.key != _uid && c.value is num && now - (c.value as num).toInt() < 8000) c.key!,
        ];
      });

  /// آخر مرة الطرف الثاني شاف المحادثة الخاصة.
  Stream<DateTime?> seenBy(String room, String other) => _ref('rooms/$room/seen/$other').onValue.map((e) {
        final v = e.snapshot.value;
        return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
      });

  /// هل اللاعب متصل هسه.
  Stream<bool> isOnline(String uid) => _ref('presence/$uid').onValue.map((e) => e.snapshot.exists);

  /// المتصلين بمنطقتي (بلا مسافة ولا ترتيب حسب القرب)، بدوني وبدون المحظورين.
  Stream<List<String>> zonePlayers() {
    final z = _zone;
    if (z == null) return Stream.value(const []);
    return _ref('zones/$z').limitToFirst(150).onValue.map((e) => [
          for (final c in e.snapshot.children)
            if (c.key != _uid && !_blocked.contains(c.key)) c.key!,
        ]);
  }

  /// بطاقة اللاعب (من الذاكرة، أو تُقرأ مرة وحدة من Firestore).
  ChatPlayer? cachedPlayer(String uid) => _players[uid];

  Future<ChatPlayer> player(String uid) {
    final hit = _players[uid];
    if (hit != null) return Future.value(hit);
    return _loading[uid] ??= _loadPlayer(uid);
  }

  Future<ChatPlayer> _loadPlayer(String uid) async {
    final fs = FirebaseFirestore.instance;
    try {
      final results = await Future.wait([
        fs.collection('users').doc(uid).get(),
        fs.collection('playerBases').doc(uid).get(),
      ]);
      final u = results[0].data() ?? const {};
      final b = results[1].data() ?? const {};
      final p = ChatPlayer(
        uid: uid,
        name: (u['playerName'] as String?)?.trim().isNotEmpty == true ? u['playerName'] as String : 'لاعب',
        level: (b['hqLevel'] as num?)?.toInt() ?? 1,
        clanName: u['clanId'] != null ? (u['clanName'] as String?) ?? '' : '',
      );
      _players[uid] = p;
      return p;
    } catch (e) {
      _log(e);
      return ChatPlayer(uid: uid, name: 'لاعب', level: 1);
    } finally {
      _loading.remove(uid);
    }
  }

  // ── الكتابة ─────────────────────────────────────────────

  /// يرسل رسالة. يرجع نص خطأ للعرض أو null عند النجاح.
  Future<String?> send(String room, {ChatKind kind = ChatKind.text, String text = '', String? ref}) async {
    final me = _uid;
    if (me == null) return 'سجّل دخولك أولاً';
    final body = text.trim();
    if (kind == ChatKind.text && body.isEmpty) return null;
    if (body.length > 500) return 'الرسالة أطول من 500 حرف';
    final now = DateTime.now();
    if (now.difference(_lastSent).inMilliseconds < 1100) return 'على كيفك، رسالة كل ثانية';
    _lastSent = now;

    final kindName = switch (kind) { ChatKind.sticker => 'sticker', ChatKind.report => 'report', ChatKind.text => 'text' };
    final key = _ref('rooms/$room/msgs').push().key!;
    final msg = <String, Object?>{'uid': me, 'kind': kindName, 'at': ServerValue.timestamp};
    if (body.isNotEmpty) msg['text'] = body;
    if (ref != null) msg['ref'] = ref;
    final patch = <String, Object?>{
      'rooms/$room/msgs/$key': msg,
      'rate/$me': ServerValue.timestamp,
      // مجلس المدينة ما بيه "دا يكتب"، والقواعد ترفض أي كتابة على typing هناك.
      if (!room.startsWith('city_')) 'rooms/$room/typing/$me': null,
    };
    if (room.startsWith('dm_')) {
      final other = room.substring(3).replaceFirst(me, '').replaceAll('_', '');
      final preview = kind == ChatKind.sticker ? 'ملصق' : (kind == ChatKind.report ? 'تقرير معركة' : body);
      final short = preview.length > 80 ? '${preview.substring(0, 77)}...' : preview;
      for (final owner in [me, other]) {
        final peer = owner == me ? other : me;
        patch['dms/$owner/$peer/at'] = ServerValue.timestamp;
        patch['dms/$owner/$peer/from'] = me;
        patch['dms/$owner/$peer/last'] = short;
      }
      patch['dms/$me/$other/read'] = ServerValue.timestamp;
    }
    try {
      await _db.ref().update(patch);
      return null;
    } on FirebaseException catch (e) {
      _log(e);
      if (e.code == 'permission-denied') {
        if (room.startsWith('dm_')) return 'هذا اللاعب ما يستقبل رسائل منك';
        return 'ما تگدر تكتب هنا';
      }
      return 'ما وصلت الرسالة، جرّب مرة ثانية';
    }
  }

  /// "دا يكتب": يُكتب مرة كل كم ثانية والطرف الثاني يشوفه 8 ثواني.
  DateTime _lastTyping = DateTime.fromMillisecondsSinceEpoch(0);
  void markTyping(String room) {
    final me = _uid;
    if (me == null || room.startsWith('city_')) return;
    final now = DateTime.now();
    if (now.difference(_lastTyping).inSeconds < 4) return;
    _lastTyping = now;
    final r = _ref('rooms/$room/typing/$me');
    r.onDisconnect().remove();
    r.set(ServerValue.timestamp).catchError(_log);
  }

  /// يسجّل إن اللاعب قرأ الغرفة لحد هسه.
  void markRead(String room) {
    final me = _uid;
    if (me == null) return;
    final patch = <String, Object?>{'reads/$me/$room': ServerValue.timestamp};
    if (room.startsWith('dm_')) {
      final other = room.substring(3).replaceFirst(me, '').replaceAll('_', '');
      patch['rooms/$room/seen/$me'] = ServerValue.timestamp;
      if (_threads.any((t) => t.otherUid == other)) patch['dms/$me/$other/read'] = ServerValue.timestamp;
    }
    _db.ref().update(patch).catchError(_log);
  }

  Future<void> setHideOnline(bool hide) => _ref('settings/${_uid!}/hideOnline').set(hide);

  Future<void> setDmPolicy(DmPolicy policy) => _ref('settings/${_uid!}/dm').set(policy.name);

  Future<void> setBlocked(String other, bool block) =>
      _ref('blocks/${_uid!}/$other').set(block ? true : null);

  /// إبلاغ عن رسالة أو لاعب. يوصل للوحة التحكم.
  Future<void> report({required String target, required String room, ChatMessage? message}) async {
    final me = _uid;
    if (me == null) return;
    final data = <String, Object?>{'by': me, 'target': target, 'room': room, 'at': ServerValue.timestamp};
    if (message != null) {
      data['msg'] = message.id;
      if (message.text.isNotEmpty) data['text'] = message.text;
    }
    await _ref('reports').push().set(data);
  }

  void _log(Object e) => debugPrint('[ChatService] $e');

  @override
  void dispose() {
    _goOffline();
    _authSub?.cancel();
    for (final s in _userSubs) {
      s.cancel();
    }
    _clanLastSub?.cancel();
    _clanReadSub?.cancel();
    _lifecycle?.dispose();
    location.removeListener(_onLocation);
    bases.removeListener(_onBase);
    resources.removeListener(_onBase);
    clans.removeListener(_onClan);
    super.dispose();
  }
}

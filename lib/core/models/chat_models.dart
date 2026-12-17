import 'dart:math' as math;

/// مدينة من قائمة مجالس المدن (`chat.cities` بالإعدادات). كل لاعب يدخل مجلس
/// أقرب مدينة لقاعدته، فالقائمة تغطي كل العراق بلا فراغات.
class ChatCity {
  final String id;
  final String name;
  final double lat;
  final double lng;
  const ChatCity({required this.id, required this.name, required this.lat, required this.lng});
}

/// إعدادات الدردشة (`chat` في game_core_config). حدود الإرسال الفعلية
/// (طول الرسالة وسرعة الإرسال) بقواعد القاعدة الحية database.rules.json.
class ChatConfig {
  final List<ChatCity> cities;

  /// كلمات تُخفى عند العرض (تُستبدل بنجوم).
  final List<String> bannedWords;

  /// دقة خلية "متصلين بمنطقتك" (H3). 6 = خلية عرضها نحو 7 كم.
  final int zoneResolution;

  const ChatConfig({required this.cities, this.bannedWords = const [], this.zoneResolution = 6});

  static ChatConfig? fromConfig(Map<String, dynamic> data) {
    final raw = data['chat'];
    if (raw is! Map) return null;
    final cities = <ChatCity>[];
    final rawCities = raw['cities'];
    if (rawCities is Map) {
      rawCities.forEach((id, v) {
        if (v is! Map) return;
        final lat = (v['lat'] as num?)?.toDouble();
        final lng = (v['lng'] as num?)?.toDouble();
        if (lat == null || lng == null) return;
        cities.add(ChatCity(id: id.toString(), name: (v['name'] ?? id).toString(), lat: lat, lng: lng));
      });
    }
    return ChatConfig(
      cities: cities,
      bannedWords: ((raw['bannedWords'] as List?) ?? const []).map((w) => w.toString()).where((w) => w.isNotEmpty).toList(),
      zoneResolution: (raw['zoneResolution'] as num?)?.toInt() ?? 6,
    );
  }

  /// أقرب مدينة للنقطة (مسافة تقريبية تكفي للمقارنة).
  ChatCity? nearestCity(double lat, double lng) {
    ChatCity? best;
    var bestD = double.infinity;
    final k = math.cos(lat * math.pi / 180);
    for (final c in cities) {
      final dx = (c.lng - lng) * k;
      final dy = c.lat - lat;
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = c;
      }
    }
    return best;
  }

  /// يخفي الكلمات الممنوعة بالنص المعروض. المقارنة بالكلمة الكاملة (بعد شيل
  /// التشكيل والتطويل و"و" و"ال" بأولها)، حتى ما تنخفي كلمة بريئة تحتوي حروفها.
  String clean(String text) {
    if (bannedWords.isEmpty) return text;
    final banned = bannedWords.map(_normalize).toSet();
    return text.replaceAllMapped(RegExp(r'[^\s.,!?؟،:;()"]+'), (m) {
      final word = m[0]!;
      final n = _normalize(word);
      final hit = banned.contains(n) ||
          (n.startsWith('و') && banned.contains(n.substring(1))) ||
          (n.startsWith('ال') && banned.contains(n.substring(2))) ||
          (n.startsWith('وال') && banned.contains(n.substring(3)));
      return hit ? '*' * word.length : word;
    });
  }

  static String _normalize(String w) => w.replaceAll(RegExp('[\u064B-\u0652\u0640]'), '').replaceAll('أ', 'ا').replaceAll('إ', 'ا').replaceAll('آ', 'ا');
}

/// نوع الرسالة.
enum ChatKind { text, sticker, report }

/// رسالة بغرفة دردشة. الاسم والمستوى ما ينحفظون بالرسالة: يُقرآن من
/// بيانات اللاعب نفسها، حتى ما أحد يگدر يزوّر اسمه.
class ChatMessage {
  final String id;
  final String uid;
  final ChatKind kind;
  final String text;
  final String? ref;
  final DateTime at;

  const ChatMessage({required this.id, required this.uid, required this.kind, required this.text, this.ref, required this.at});

  static ChatMessage? fromMap(String id, Object? raw) {
    if (raw is! Map) return null;
    final uid = raw['uid'];
    final at = raw['at'];
    if (uid is! String || at is! num) return null;
    final kind = switch (raw['kind']) {
      'sticker' => ChatKind.sticker,
      'report' => ChatKind.report,
      _ => ChatKind.text,
    };
    return ChatMessage(
      id: id,
      uid: uid,
      kind: kind,
      text: (raw['text'] ?? '').toString(),
      ref: raw['ref']?.toString(),
      at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
    );
  }
}

/// محادثة خاصة بقائمة "الخاص".
class DmThread {
  final String otherUid;
  final String last;
  final String from;
  final DateTime at;
  final DateTime? read;

  const DmThread({required this.otherUid, required this.last, required this.from, required this.at, this.read});

  /// بيها رسالة جديدة ما انقرت (من الطرف الثاني وبعد آخر قراءة).
  bool unreadFor(String me) => from != me && (read == null || at.isAfter(read!));

  static DmThread? fromMap(String otherUid, Object? raw) {
    if (raw is! Map) return null;
    final at = raw['at'];
    if (at is! num) return null;
    final read = raw['read'];
    return DmThread(
      otherUid: otherUid,
      last: (raw['last'] ?? '').toString(),
      from: (raw['from'] ?? '').toString(),
      at: DateTime.fromMillisecondsSinceEpoch(at.toInt()),
      read: read is num ? DateTime.fromMillisecondsSinceEpoch(read.toInt()) : null,
    );
  }
}

/// سياسة الرسائل الخاصة: منو يگدر يراسلني.
enum DmPolicy { all, clan, none }

/// معرّف غرفة المحادثة الخاصة بين لاعبين (مرتب حتى يطلع نفسه من الطرفين).
String dmRoomId(String a, String b) => a.compareTo(b) < 0 ? 'dm_${a}_$b' : 'dm_${b}_$a';

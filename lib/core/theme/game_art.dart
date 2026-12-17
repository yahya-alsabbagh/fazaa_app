import 'package:flutter/services.dart';

/// رسومات اللعبة: مسار الصورة لكل مورد ووحدة ومبنى وبرج.
///
/// الصورة تُؤخذ من مجلدها إن وُجدت، فإضافة رسمة جديدة لا تحتاج تعديل كود:
/// - `assets/images/rss/<المورد>.png`
/// - `assets/images/units/<الوحدة>.png`
/// - `assets/images/buildings/<icon>.png` (و`<icon>_l<n>.png` لشكل يبدأ من المستوى n)
/// - `assets/images/towers/<البرج>.png`
///
/// ما لا رسمة له يُعرض بشعار مرسوم بالكود ([GameEmblem]).
class GameArt {
  GameArt._();

  static Set<String> _assets = const {};
  static bool _loaded = false;

  /// يُستدعى مرة عند بدء اللعبة. قبل اكتماله تُستعمل الرسومات المعروفة فقط.
  static Future<void> load() async {
    if (_loaded) return;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      _assets = manifest.listAssets().where((a) => a.startsWith('assets/images/')).toSet();
    } catch (_) {}
    _loaded = true;
  }

  /// رسومات موجودة بأسماء قديمة أو مشتركة.
  static const Map<String, String> _known = {
    'rss/electronicScrap': 'assets/images/rss/scrap.png',
    'towers/gatling': 'assets/images/towers/tower_1.png',
    'towers/inferno': 'assets/images/towers/tower_2.png',
    'towers/prism': 'assets/images/towers/tower_3.png',
    'towers/missile': 'assets/images/towers/tower_4.png',
    'towers/emp': 'assets/images/towers/tower_5.png',
    'buildings/hq': 'assets/images/base/base_256.png',
  };

  static String? _find(String folder, String id) {
    final direct = 'assets/images/$folder/$id.png';
    if (_assets.contains(direct)) return direct;
    final known = _known['$folder/$id'];
    if (known != null && (!_loaded || _assets.contains(known))) return known;
    // قبل تحميل الفهرس: الرسومات المضمّنة مع اللعبة دائماً.
    if (!_loaded && _bundled.contains(direct)) return direct;
    return null;
  }

  static const Set<String> _bundled = {
    'assets/images/rss/iron.png',
    'assets/images/rss/oil.png',
    'assets/images/rss/gold.png',
    'assets/images/rss/energy.png',
    'assets/images/rss/steel.png',
    'assets/images/rss/microchips.png',
  };

  static String? resource(String id) => _find('rss', id);
  static String? unit(String id) => _find('units', id);
  static String? tower(String id) => _find('towers', id);

  /// رسمة المبنى بمستواه: `<icon>_l<n>.png` لأعلى n ≤ المستوى، وإلا `<icon>.png`.
  static String? building(String icon, {int level = 1}) {
    String? best;
    var bestLevel = 0;
    final prefix = 'assets/images/buildings/${icon}_l';
    for (final a in _assets) {
      if (!a.startsWith(prefix) || !a.endsWith('.png')) continue;
      final from = int.tryParse(a.substring(prefix.length, a.length - 4));
      if (from != null && from <= level && from > bestLevel) {
        best = a;
        bestLevel = from;
      }
    }
    return best ?? _find('buildings', icon);
  }

  static const String gem = 'assets/images/ui/gem.png';
}

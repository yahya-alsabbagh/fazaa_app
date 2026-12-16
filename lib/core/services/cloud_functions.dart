import 'dart:async';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// منطقة الدوال: الدوحة، جنب قاعدة البيانات (الدمام). نفس `REGION` بـfunctions/region.js.
const kFunctionsRegion = 'me-central1';

/// كل نداءات الدوال تمر من هنا حتى تروح للمنطقة الصحيحة.
FirebaseFunctions get gameFunctions => FirebaseFunctions.instanceFor(region: kFunctionsRegion);

/// رابط دالة HTTP عادية (مو callable) بنفس المنطقة.
Uri functionUrl(String name) => Uri.parse('https://$kFunctionsRegion-fazaa-sspiq-433f2.cloudfunctions.net/$name');

/// يسخّن دوال اللعب: لما تنفتح اللعبة، وكل 7 دقائق وهي ظاهرة، يرسل لكل دالة
/// `{warmup: true}` فترد فوراً بدون أي قراءة (functions/region.js gameCall).
/// هيج الدالة تبقى شغالة، وأول ضغطة ما تنتظر تشغيلها من الصفر. يوقف لما
/// اللعبة تختفي (تبويب مخفي أو تطبيق بالخلفية).
class FunctionsWarmer {
  static const _hot = [
    'startHqUpgrade',
    'completeHqUpgrade',
    'startBuildingUpgrade',
    'trainUnits',
    'sendConvoy',
    'collectConvoy',
    'recallConvoy',
    'harvestResource',
    'collectProduction',
    'buildTower',
    'startTowerTech',
    'sendAttack',
    'advanceMarch',
  ];
  static const _interval = Duration(minutes: 7);

  Timer? _timer;
  AppLifecycleListener? _lifecycle;

  void start() {
    _lifecycle ??= AppLifecycleListener(
      onResume: _resume,
      onShow: _resume,
      onHide: _pause,
      onPause: _pause,
    );
    _resume();
  }

  void _resume() {
    if (_timer != null) return;
    _warm();
    _timer = Timer.periodic(_interval, (_) => _warm());
  }

  void _pause() {
    _timer?.cancel();
    _timer = null;
  }

  void _warm() {
    for (final name in _hot) {
      unawaited(gameFunctions.httpsCallable(name).call({'warmup': true}).then(
            (_) {},
            onError: (Object e) => debugPrint('[FunctionsWarmer] $name: $e'),
          ));
    }
  }
}

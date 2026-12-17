import 'package:fazaa_app/core/models/chat_models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cfg = ChatConfig(
    cities: [
      ChatCity(id: 'baghdad', name: 'بغداد', lat: 33.3152, lng: 44.3661),
      ChatCity(id: 'basra', name: 'البصرة', lat: 30.5085, lng: 47.7804),
    ],
    bannedWords: ['عرص'],
  );

  test('أقرب مدينة للقاعدة', () {
    expect(cfg.nearestCity(33.29, 44.42)?.id, 'baghdad');
    expect(cfg.nearestCity(30.9, 47.2)?.id, 'basra');
  });

  test('الفلتر يخفي الكلمة الكاملة بس', () {
    expect(cfg.clean('انت عرص!'), 'انت ***!');
    expect(cfg.clean('والعرص'), '******');
    expect(cfg.clean('عرصات'), 'عرصات');
    expect(cfg.clean('هلا بيك'), 'هلا بيك');
  });

  test('معرّف غرفة الخاص نفسه من الطرفين', () {
    expect(dmRoomId('b', 'a'), 'dm_a_b');
    expect(dmRoomId('a', 'b'), 'dm_a_b');
  });

  test('غير مقروء = من الطرف الثاني وبعد آخر قراءة', () {
    final t = DmThread.fromMap('x', {'at': 2000, 'from': 'x', 'last': 'هلا', 'read': 1000})!;
    expect(t.unreadFor('me'), isTrue);
    final mine = DmThread.fromMap('x', {'at': 2000, 'from': 'me', 'last': 'هلا'})!;
    expect(mine.unreadFor('me'), isFalse);
  });
}

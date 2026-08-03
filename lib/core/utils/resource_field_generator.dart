/// توليد حقول الموارد بشكل **حتمي** من فهرس خلية H3 وحده — بلا أي بذر
/// سيرفري ولا مستندات Firestore ولا طلب شبكة إطلاقاً.
///
/// نفس المدخل يعطي نفس المخرج دائماً على كل جهاز وعلى السيرفر، فيرى كل
/// اللاعبين نفس الحقول تماماً بلا أي مزامنة. النظير السيرفري لهذا الملف
/// موجود بـ`functions/resources.js` ويجب أن يبقى **مطابقاً حرفياً**.
///
/// ⚠️ الحساب مقيَّد عمداً بأعداد صغيرة (`% 2147483647` والمعامل 131) كي
/// تبقى القيم الوسيطة تحت 2^38 — فتعمل بدقة تامة على dart2js (حيث `int`
/// هو double بدقة 53 بت) وعلى Node بنفس النتيجة بالضبط. أي دالة تجزئة
/// 64-بت هنا كانت ستنتج نتائج مختلفة بين المنصتين بصمت.
library;

const int _kHashModulus = 2147483647; // 2^31 - 1 (عدد أولي)
const int _kHashMultiplier = 131;

/// تجزئة نصية حتمية متطابقة بين Dart وNode.
/// [salt] يسمح باشتقاق تجزئات مستقلة من نفس الفهرس (وجود الحقل vs نوعه).
int _hash(String input, int salt) {
  int h = salt % _kHashModulus;
  for (int i = 0; i < input.length; i++) {
    h = (h * _kHashMultiplier + input.codeUnitAt(i)) % _kHashModulus;
  }
  return h;
}

/// هل تحتوي خلية H3 هذه على حقل مورد؟
///
/// [densityPercent] احتمال وجود حقل بكل خلية (0-100). عند دقة H3 = 9 تكون
/// مراكز الخلايا متباعدة ~300م، فقيمة 100 تعني حقلاً بكل خلية أي تباعد
/// ~300م (أكثف توزيع ممكن بهذه الدقة).
bool hasResourceField(String h3IndexHex, double densityPercent) {
  if (densityPercent >= 100) return true;
  if (densityPercent <= 0) return false;
  return _hash(h3IndexHex, 7) % 10000 < densityPercent * 100;
}

/// إزاحة تجميلية (شمال/شرق بالأمتار) عن مركز الخلية الهندسي — تكسر النمط
/// الشبكي الواضح الذي يظهر إن رُسم كل حقل تماماً على مركز خليته (خصوصاً
/// عند كثافة قريبة من 100%، حيث تصبح شبكة H3 السداسية الأساسية بادية
/// بصرياً بمجرد رسم أيقونة بكل خلية، رغم أنها "مخفية" من ناحية عدم رسم
/// حدودها). **بصري بحت**: معرّف الحقل (فهرس H3) لا يتغيّر إطلاقاً ولا أي
/// حساب سيرفري يتأثر — فقط أين تُرسم الأيقونة على شاشة العميل.
({double northMeters, double eastMeters}) jitterOffsetMeters(
  String h3IndexHex,
  double maxOffsetMeters,
) {
  double signedFraction(int salt) => (_hash(h3IndexHex, salt) % 2001 - 1000) / 1000;
  return (
    northMeters: signedFraction(911) * maxOffsetMeters,
    eastMeters: signedFraction(1013) * maxOffsetMeters,
  );
}

/// نوع المورد بهذه الخلية — سحب موزون حتمي حسب `resourceSpawnRatio`.
/// يُستدعى فقط بعد التأكد من [hasResourceField].
String resourceTypeFor(String h3IndexHex, Map<String, double> spawnRatio) {
  if (spawnRatio.isEmpty) return 'iron';

  // ترتيب المفاتيح إلزامي: Map بـDart وObject بـJS قد يختلف ترتيبهما،
  // والترتيب يغيّر نتيجة السحب الموزون — فيرى لاعبان نوعين مختلفين
  // لنفس الحقل. الفرز أبجدياً يجعل الترتيب واحداً على الطرفين دائماً.
  final types = spawnRatio.keys.toList()..sort();
  final total = types.fold<double>(0, (sum, t) => sum + (spawnRatio[t] ?? 0));
  if (total <= 0) return types.first;

  // نقطة السحب ضمن [0, total) بدقة عشرة آلاف جزء.
  double cursor = (_hash(h3IndexHex, 4099) % 10000) / 10000 * total;
  for (final type in types) {
    cursor -= spawnRatio[type] ?? 0;
    if (cursor < 0) return type;
  }
  return types.last;
}

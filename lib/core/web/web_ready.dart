/// جاهزية سكربتات الصفحة (خرائط Google وh3) قبل فتح الخريطة.
///
/// السكربتان يُحمَّلان في index.html بلا حجب للصفحة (defer)، فتظهر شاشة
/// التحميل فوراً. لذلك ينتظر التطبيق جاهزيتهما قبل بناء الخريطة.
library;

export 'web_ready_stub.dart' if (dart.library.js_interop) 'web_ready_web.dart';

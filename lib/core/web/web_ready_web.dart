import 'dart:js_interop';
import 'dart:js_interop_unsafe';

bool _ready() {
  if (!globalContext.has('google') || !globalContext.has('h3')) return false;
  return (globalContext['google'] as JSObject).has('maps');
}

/// ينتظر حتى تتحمّل خرائط Google وh3. يعيد false إن انتهت المهلة.
Future<bool> waitForPageScripts({Duration timeout = const Duration(seconds: 20)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!_ready()) {
    if (DateTime.now().isAfter(deadline)) return false;
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
  return true;
}

/// يعيد تحميل الصفحة.
void reloadPage() {
  (globalContext['location'] as JSObject).callMethod('reload'.toJS);
}

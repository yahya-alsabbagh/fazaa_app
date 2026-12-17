/// خارج المتصفح لا سكربتات للانتظار.
Future<bool> waitForPageScripts({Duration timeout = const Duration(seconds: 20)}) async => true;

/// إعادة تحميل الصفحة (للمتصفح فقط).
void reloadPage() {}

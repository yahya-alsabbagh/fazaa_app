import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// يتذكر من دخل الخريطة من هذا الجهاز، ليفتح اللعبة مباشرة في المرة التالية
/// بلا شاشة الدخول.
class ReturningPlayer {
  static const _key = 'fazaa_entered_uid';

  static Future<void> remember(String uid) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, uid);
    } catch (_) {}
  }

  /// صاحب حساب مسجّل، أو ضيف دخل الخريطة سابقاً بالحساب نفسه.
  static Future<bool> check(User? user) async {
    if (user == null) return false;
    if (!user.isAnonymous) return true;
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_key) == user.uid;
    } catch (_) {
      return false;
    }
  }
}

import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';

/// حالة الحساب للواجهة: هل اللاعب ضيف؟
///
/// الضيف = أي حساب بلا claim `phoneVerified` (يضعها السيرفر وحده بعد التحقق
/// من رقم الهاتف). هذه القيمة للعرض فقط — السيرفر وقواعد Firestore يفرضان
/// حدود الضيف بأنفسهم. راجع docs/guest_mode.md.
class AccountService extends ChangeNotifier {
  AccountService() {
    _subscription = FirebaseAuth.instance.idTokenChanges().listen(_onToken);
  }

  StreamSubscription<User?>? _subscription;
  bool _isGuest = true;

  bool get isGuest => _isGuest;

  Future<void> _onToken(User? user) async {
    var guest = true;
    if (user != null) {
      try {
        final token = await user.getIdTokenResult();
        guest = token.claims?['phoneVerified'] != true;
      } catch (e) {
        debugPrint('[AccountService] token read failed: $e');
      }
    }
    if (guest != _isGuest) {
      _isGuest = guest;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

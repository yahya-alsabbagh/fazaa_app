import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/services/account_service.dart';
import '../core/theme/app_theme.dart';
import '../features/auth/phone_auth_dialog.dart';

/// يفتح نافذة التسجيل برقم الهاتف. الضيف المسجَّل يحتفظ بنفس حسابه وتقدمه
/// (السيرفر يرقّي حساب الضيف نفسه).
Future<bool> showGuestRegistration(BuildContext context) async {
  final verified = await showDialog<bool>(
    context: context,
    builder: (_) => const PhoneAuthDialog(
      title: 'سجّل حسابك',
      message: 'سجّل برقم هاتفك حتى تفتح العشائر وكامل اللعبة. تقدمك الحالي يبقى محفوظ.',
    ),
  );
  return verified == true;
}

/// شريط ثابت صغير يظهر للضيف فقط — بلا حركة ولا إشعارات إلحاح (المواصفات 19.2).
class GuestBanner extends StatelessWidget {
  const GuestBanner({super.key});

  @override
  Widget build(BuildContext context) {
    if (!context.watch<AccountService>().isGuest) return const SizedBox.shrink();

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => showGuestRegistration(context),
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: AppTheme.surfaceDark.withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6)),
            ),
            child: const Row(
              children: [
                Icon(Icons.person_outline, color: Colors.orangeAccent, size: 18),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'تلعب كضيف — سجّل برقمك حتى تفتح العشائر وكامل اللعبة',
                    style: TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                ),
                SizedBox(width: 8),
                Text(
                  'تسجيل',
                  style: TextStyle(color: Colors.orangeAccent, fontWeight: FontWeight.bold, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

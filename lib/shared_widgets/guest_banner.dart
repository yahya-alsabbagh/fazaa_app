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
            padding: const EdgeInsets.fromLTRB(10, 5, 6, 5),
            decoration: BoxDecoration(
              color: AppTheme.surfaceRaised.withValues(alpha: 0.94),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppTheme.warning.withValues(alpha: 0.55)),
            ),
            child: Row(
              children: [
                const Icon(Icons.person_outline, color: AppTheme.warning, size: 17),
                const SizedBox(width: 6),
                const Expanded(
                  child: Text(
                    'تلعب كضيف: سجّل برقمك لتفتح العشائر وكامل اللعبة',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: AppTheme.textPrimary, fontSize: 12),
                  ),
                ),
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppTheme.warning,
                    borderRadius: BorderRadius.circular(7),
                    border: Border.all(color: AppTheme.frameDark),
                  ),
                  child: Text('تسجيل', style: AppTheme.heading(fontSize: 12.5, color: AppTheme.frameDark)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/theme/app_theme.dart';
import '../auth/login_screen.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _soundEnabled = true;
  bool _vibrationEnabled = true;
  bool _batterySaver = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        centerTitle: true,
        title: Text(
          'الإعدادات ⚙️',
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: AppTheme.neonCyan,
                fontWeight: FontWeight.bold,
              ),
        ),
        iconTheme: const IconThemeData(color: AppTheme.neonCyan),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1.0),
          child: Container(
            color: AppTheme.neonCyan.withValues(alpha: 0.5),
            height: 1.0,
          ),
        ),
      ),
      body: Directionality(
        textDirection: TextDirection.rtl,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _buildSwitchTile(
              title: 'الصوت',
              icon: Icons.volume_up,
              value: _soundEnabled,
              onChanged: (val) => setState(() => _soundEnabled = val),
            ),
            const SizedBox(height: 12),
            _buildSwitchTile(
              title: 'الاهتزاز',
              icon: Icons.vibration,
              value: _vibrationEnabled,
              onChanged: (val) => setState(() => _vibrationEnabled = val),
            ),
            const SizedBox(height: 12),
            _buildSwitchTile(
              title: 'توفير الطاقة',
              icon: Icons.battery_saver,
              value: _batterySaver,
              onChanged: (val) => setState(() => _batterySaver = val),
            ),
            const SizedBox(height: 24),
            _buildLinkAccountButton(),
            if (_signedInPhone != null) ...[
              const SizedBox(height: 24),
              _buildSignOutButton(_signedInPhone!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSwitchTile({
    required String title,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.neonCyan.withValues(alpha: 0.3)),
      ),
      child: SwitchListTile(
        title: Row(
          children: [
            Icon(icon, color: AppTheme.neonCyan, size: 24),
            const SizedBox(width: 12),
            Text(
              title,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: Colors.white,
                  ),
            ),
          ],
        ),
        value: value,
        onChanged: onChanged,
        activeColor: AppTheme.neonCyan,
        activeTrackColor: AppTheme.neonCyan.withValues(alpha: 0.3),
        inactiveThumbColor: Colors.grey,
        inactiveTrackColor: Colors.grey.withValues(alpha: 0.3),
      ),
    );
  }

  /// رقم الحساب المسجَّل بصيغة 07XXXXXXXXX، أو null للضيف.
  String? get _signedInPhone {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return null;
    final match = RegExp(r'^964(7\d{9})@').firstMatch(user.email ?? '');
    return match != null ? '0${match.group(1)}' : (user.email ?? '');
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          backgroundColor: AppTheme.surfaceDark,
          title: const Text('تسجيل الخروج', style: TextStyle(color: Colors.white)),
          content: const Text(
            'راح تطلع من حسابك وترجع لشاشة الدخول. بياناتك محفوظة بالحساب وترجعلك لما تدخل بنفس الرقم.',
            style: TextStyle(color: Colors.white70),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('خروج', style: TextStyle(color: AppTheme.cyberRed)),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) return;

    await FirebaseAuth.instance.signOut();
    // الجهاز يرجع لوضع الضيف مثل أول تشغيل
    await FirebaseAuth.instance.signInAnonymously();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
      (_) => false,
    );
  }

  Widget _buildSignOutButton(String phone) {
    return InkWell(
      onTap: _confirmSignOut,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.logout, color: Colors.white70),
                const SizedBox(width: 12),
                Text(
                  'تسجيل الخروج',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              phone,
              textDirection: TextDirection.ltr,
              style: const TextStyle(color: Colors.white54, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLinkAccountButton() {
    return InkWell(
      onTap: () {
        // Link Account Action
      },
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 16),
        decoration: BoxDecoration(
          color: AppTheme.surfaceDark.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: AppTheme.cyberRed.withValues(alpha: 0.5)),
          boxShadow: [
            BoxShadow(
              color: AppTheme.cyberRed.withValues(alpha: 0.1),
              blurRadius: 10,
              spreadRadius: 1,
            ),
          ],
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.link, color: AppTheme.cyberRed),
            const SizedBox(width: 12),
            Text(
              'ربط الحساب: Google / Apple',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    color: AppTheme.cyberRed,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

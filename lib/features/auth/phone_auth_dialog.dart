import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../../core/theme/app_theme.dart';

/// خطوات نافذة الدخول.
enum _AuthStep { credentials, otp }

/// سبب طلب رمز واتساب: حساب جديد، أو تعيين رمز سري جديد لحساب موجود.
enum _OtpPurpose { register, reset }

/// تسجيل الدخول برقم الهاتف + رمز سري، والتحقق من الرقم عبر واتساب.
///
/// الكود يولَّد ويُتحقق منه على السيرفر حصراً (functions/auth.js —
/// requestPhoneOtp / verifyPhoneOtp، المواصفات 20.1). العميل لا يرى الكود
/// إلا عبر واتساب، ولا ينشئ الحساب بنفسه: السيرفر ينشئه ويرجّع Custom Token.
class PhoneAuthDialog extends StatefulWidget {
  final String title;
  final String message;

  const PhoneAuthDialog({
    super.key,
    this.title = 'تسجيل الدخول',
    this.message = 'أدخل رقم هاتفك ورمزك السري للدخول. (للحسابات الجديدة، سيصلك رمز للواتساب)',
  });

  @override
  State<PhoneAuthDialog> createState() => _PhoneAuthDialogState();
}

class _PhoneAuthDialogState extends State<PhoneAuthDialog> {
  static const String _internalEmailDomain = 'fazaa.game';

  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final TextEditingController _newPasswordController = TextEditingController();

  _AuthStep _step = _AuthStep.credentials;
  _OtpPurpose _purpose = _OtpPurpose.register;

  bool _isLoading = false;
  String _errorMessage = '';
  bool _obscurePassword = true;

  /// الرقم بصيغته الموحّدة (9647XXXXXXXXX) الذي أُرسل له آخر رمز.
  String? _otpPhone;
  int _resendSecondsLeft = 0;
  Timer? _resendTimer;

  @override
  void dispose() {
    _resendTimer?.cancel();
    _phoneController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    super.dispose();
  }

  /// نفس قاعدة normalizeIraqiMobile بالسيرفر: أي صيغة شائعة لموبايل عراقي
  /// تتحول لـ 9647XXXXXXXXX، وأي رقم آخر يرجع null. السيرفر يعيد الفحص دائماً.
  String? _normalizeIraqiMobile(String raw) {
    var digits = raw.replaceAll(RegExp(r'[\s\-()]'), '');
    if (digits.startsWith('+')) {
      digits = digits.substring(1);
    } else if (digits.startsWith('00')) {
      digits = digits.substring(2);
    }
    if (digits.startsWith('964')) digits = digits.substring(3);
    if (digits.startsWith('0')) digits = digits.substring(1);
    if (!RegExp(r'^7[0-9]{9}$').hasMatch(digits)) return null;
    return '964$digits';
  }

  String _internalEmailFor(String phone) => '$phone@$_internalEmailDomain';

  String? _readPhoneOrShowError() {
    final phoneText = _phoneController.text.trim();
    if (phoneText.isEmpty) {
      _showError('يرجى إدخال رقم الهاتف');
      return null;
    }
    final phone = _normalizeIraqiMobile(phoneText);
    if (phone == null) {
      _showError('رقم الهاتف غير صحيح. يُقبل رقم موبايل عراقي فقط (07xxxxxxxxx).');
      return null;
    }
    return phone;
  }

  bool _isPasswordValid(String password) {
    if (password.isEmpty) {
      _showError('يرجى إدخال الرمز السري');
      return false;
    }
    if (password.length < 6) {
      _showError('الرمز السري يجب أن يكون 6 خانات على الأقل');
      return false;
    }
    return true;
  }

  // ── الخطوة 1: دخول برقم + رمز سري ────────────────────────────────
  Future<void> _submitLogin() async {
    final phone = _readPhoneOrShowError();
    if (phone == null) return;
    final password = _passwordController.text.trim();
    if (!_isPasswordValid(password)) return;

    _setLoading();
    final email = _internalEmailFor(phone);

    try {
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: email,
        password: password,
      );
      final user = credential.user;
      if (user == null) {
        _showError('حدث خطأ غير متوقع. حاول مرة أخرى.');
        return;
      }

      // حساب بلا علامة التوثيق (أُنشئ قبل نقل التحقق للسيرفر، أو بتجاوزه):
      // يرجع الجهاز لوضع الضيف ويمر صاحب الرقم على التحقق من جديد.
      final token = await user.getIdTokenResult(true);
      if (token.claims?['phoneVerified'] != true) {
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInAnonymously();
        await _requestOtp(phone, _OtpPurpose.register);
        return;
      }

      if (mounted) Navigator.of(context).pop(true);
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'invalid-credential' || e.code == 'wrong-password') {
        await _handleInvalidCredential(phone, email);
      } else if (e.code == 'too-many-requests') {
        _showError('محاولات كثيرة! انتظر قليلاً ثم حاول مجدداً.');
      } else {
        _showError('خطأ في تسجيل الدخول: ${e.message}');
      }
    } catch (e) {
      _showError('حدث خطأ غير متوقع. حاول مرة أخرى.');
    }
  }

  /// حماية تعداد البريد بـ Firebase تدمج "غير موجود" و"رمز خاطئ" بخطأ واحد،
  /// فنسأل السيرفر هل للرقم حساب موثَّق.
  Future<void> _handleInvalidCredential(String phone, String email) async {
    try {
      final response = await http.post(
        Uri.parse('https://us-central1-fazaa-sspiq-433f2.cloudfunctions.net/checkUserExists'),
        headers: const {'Content-Type': 'application/json', 'Accept': 'application/json'},
        body: jsonEncode({'email': email}),
      );
      if (response.statusCode == 429) {
        _showError('محاولات كثيرة! انتظر قليلاً ثم حاول مجدداً.');
        return;
      }
      if (response.statusCode != 200) {
        _showError('خطأ في التحقق من الحساب، حاول مجدداً.');
        return;
      }
      final exists = jsonDecode(response.body)['exists'] == true;
      if (exists) {
        _showError('الرمز السري غير صحيح! إذا نسيته اضغط "نسيت الرمز السري؟".');
      } else {
        await _requestOtp(phone, _OtpPurpose.register);
      }
    } catch (_) {
      _showError('خطأ في الاتصال، حاول مجدداً.');
    }
  }

  // ── نسيت الرمز السري ─────────────────────────────────────────────
  Future<void> _startPasswordReset() async {
    final phone = _readPhoneOrShowError();
    if (phone == null) return;
    _setLoading();
    await _requestOtp(phone, _OtpPurpose.reset);
  }

  // ── طلب رمز واتساب من السيرفر ────────────────────────────────────
  Future<void> _requestOtp(String phone, _OtpPurpose purpose) async {
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('requestPhoneOtp')
          .call({'phone': phone});
      final data = Map<String, dynamic>.from(result.data as Map);
      if (!mounted) return;
      setState(() {
        _otpPhone = phone;
        _purpose = purpose;
        _step = _AuthStep.otp;
        _otpController.clear();
        _isLoading = false;
        _errorMessage = '';
      });
      _startResendCountdown((data['resendAfterSeconds'] as num?)?.toInt() ?? 0);
    } on FirebaseFunctionsException catch (e) {
      final details = e.details;
      if (details is Map && details['retryAfterSeconds'] is num) {
        _startResendCountdown((details['retryAfterSeconds'] as num).toInt());
      }
      _showError(_messageFor(e, fallback: 'فشل في إرسال الرمز عبر الواتساب. حاول مجدداً.'));
    } catch (_) {
      _showError('حدث خطأ في الاتصال بالسيرفر. حاول مجدداً.');
    }
  }

  Future<void> _resendOtp() async {
    final phone = _otpPhone;
    if (phone == null || _resendSecondsLeft > 0) return;
    _setLoading();
    await _requestOtp(phone, _purpose);
  }

  void _startResendCountdown(int seconds) {
    _resendTimer?.cancel();
    if (!mounted) return;
    setState(() => _resendSecondsLeft = seconds);
    if (seconds <= 0) return;
    _resendTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _resendSecondsLeft--);
      if (_resendSecondsLeft <= 0) timer.cancel();
    });
  }

  // ── الخطوة 2: تأكيد الرمز (السيرفر ينشئ الحساب أو يعيّن الرمز السري) ──
  Future<void> _verifyOtp() async {
    final phone = _otpPhone;
    if (phone == null) return;

    final code = _otpController.text.trim();
    if (!RegExp(r'^[0-9]{6}$').hasMatch(code)) {
      _showError('رمز التحقق يتكون من 6 أرقام');
      return;
    }
    final password = (_purpose == _OtpPurpose.reset
            ? _newPasswordController.text
            : _passwordController.text)
        .trim();
    if (!_isPasswordValid(password)) return;

    _setLoading();
    try {
      final result = await FirebaseFunctions.instance
          .httpsCallable('verifyPhoneOtp')
          .call({'phone': phone, 'code': code, 'password': password});
      final token = (result.data as Map)['token'] as String;
      await FirebaseAuth.instance.signInWithCustomToken(token);
      if (mounted) Navigator.of(context).pop(true);
    } on FirebaseFunctionsException catch (e) {
      _showError(_messageFor(e, fallback: 'حدث خطأ أثناء التحقق. حاول مجدداً.'));
    } on FirebaseAuthException catch (e) {
      _showError('تم التحقق لكن تعذّر تسجيل الدخول: ${e.message}');
    } catch (_) {
      _showError('حدث خطأ في الاتصال بالسيرفر. حاول مجدداً.');
    }
  }

  /// رسائل HttpsError من السيرفر عربية أصلاً؛ الأخطاء الداخلية لها رسالة بديلة.
  String _messageFor(FirebaseFunctionsException e, {required String fallback}) {
    const internalCodes = {'internal', 'unknown', 'unauthenticated'};
    final message = e.message;
    if (internalCodes.contains(e.code) || message == null || message.isEmpty) {
      return fallback;
    }
    return message;
  }

  void _backToCredentials() {
    _resendTimer?.cancel();
    setState(() {
      _step = _AuthStep.credentials;
      _errorMessage = '';
      _otpPhone = null;
      _resendSecondsLeft = 0;
      _otpController.clear();
      _newPasswordController.clear();
    });
  }

  void _setLoading() {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });
  }

  void _showError(String msg) {
    if (mounted) {
      setState(() {
        _errorMessage = msg;
        _isLoading = false;
      });
    }
  }

  // ── الواجهة ──────────────────────────────────────────────────────
  InputDecoration _fieldDecoration({
    required String hint,
    IconData? icon,
    Widget? suffix,
    Color focusColor = AppTheme.neonCyan,
    double letterSpacing = 0,
  }) {
    return InputDecoration(
      prefixIcon: icon == null ? null : Icon(icon, color: AppTheme.neonCyan, size: 20),
      suffixIcon: suffix,
      hintText: hint,
      hintStyle: TextStyle(color: Colors.white38, letterSpacing: letterSpacing),
      filled: true,
      fillColor: Colors.white.withValues(alpha: 0.05),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Colors.white12),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: focusColor),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    );
  }

  Widget _passwordField(TextEditingController controller, String hint) {
    return TextField(
      controller: controller,
      obscureText: _obscurePassword,
      textDirection: TextDirection.ltr,
      style: const TextStyle(color: Colors.white),
      decoration: _fieldDecoration(
        hint: hint,
        icon: Icons.lock_outline,
        suffix: IconButton(
          icon: Icon(
            _obscurePassword ? Icons.visibility_off : Icons.visibility,
            color: Colors.white38,
            size: 20,
          ),
          onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
        ),
      ),
    );
  }

  String get _title {
    if (_step == _AuthStep.credentials) return widget.title;
    return _purpose == _OtpPurpose.reset ? 'تعيين رمز سري جديد' : 'حساب جديد - تفعيل واتساب';
  }

  String get _subtitle {
    if (_step == _AuthStep.credentials) return widget.message;
    return _purpose == _OtpPurpose.reset
        ? 'أرسلنا رمز تحقق إلى رقمك على الواتساب. أدخله مع الرمز السري الجديد.'
        : 'تم إرسال كود التفعيل إلى رقمك على الواتساب. أدخله لإكمال إنشاء الحساب.';
  }

  @override
  Widget build(BuildContext context) {
    final isOtp = _step == _AuthStep.otp;

    return PointerInterceptor(
      child: Dialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppTheme.neonCyan, width: 2),
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(isOtp ? Icons.chat : Icons.shield_outlined,
                  color: isOtp ? Colors.greenAccent : AppTheme.neonCyan, size: 48),
              const SizedBox(height: 16),
              Text(
                _title,
                style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Text(
                _subtitle,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 20),

              if (_errorMessage.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: AppTheme.cyberRed.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.cyberRed.withValues(alpha: 0.4)),
                    ),
                    child: Text(
                      _errorMessage,
                      style: const TextStyle(color: AppTheme.cyberRed, fontSize: 13),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),

              if (!isOtp) ...[
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white),
                  decoration: _fieldDecoration(hint: '07xxxxxxxxx', icon: Icons.phone_android),
                ),
                const SizedBox(height: 12),
                _passwordField(_passwordController, 'الرمز السري (6 خانات على الأقل)'),
                const SizedBox(height: 8),
                const Text(
                  'إذا لم يكن لديك حساب، سيتم إرسال كود الواتساب تلقائياً.',
                  style: TextStyle(color: Colors.white30, fontSize: 11),
                  textAlign: TextAlign.center,
                ),
              ] else ...[
                TextField(
                  controller: _otpController,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  maxLength: 6,
                  style: const TextStyle(color: Colors.white, fontSize: 24, letterSpacing: 8),
                  decoration: _fieldDecoration(
                    hint: '------',
                    focusColor: Colors.greenAccent,
                    letterSpacing: 8,
                  ).copyWith(counterText: ''),
                ),
                if (_purpose == _OtpPurpose.reset) ...[
                  const SizedBox(height: 12),
                  _passwordField(_newPasswordController, 'الرمز السري الجديد (6 خانات على الأقل)'),
                ],
                const SizedBox(height: 4),
                TextButton(
                  onPressed: (_isLoading || _resendSecondsLeft > 0) ? null : _resendOtp,
                  child: Text(
                    _resendSecondsLeft > 0
                        ? 'إعادة الإرسال بعد $_resendSecondsLeft ثانية'
                        : 'إعادة إرسال الرمز',
                    style: TextStyle(
                      color: _resendSecondsLeft > 0 ? Colors.white30 : Colors.greenAccent,
                      fontSize: 13,
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 16),

              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: isOtp ? Colors.greenAccent : AppTheme.neonCyan,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  onPressed: _isLoading ? null : (isOtp ? _verifyOtp : _submitLogin),
                  child: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
                        )
                      : Text(
                          isOtp ? 'تأكيد' : 'دخول',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                ),
              ),
              const SizedBox(height: 8),

              if (!isOtp)
                TextButton(
                  onPressed: _isLoading ? null : _startPasswordReset,
                  child: const Text('نسيت الرمز السري؟', style: TextStyle(color: AppTheme.neonCyan)),
                ),

              TextButton(
                onPressed: _isLoading
                    ? null
                    : () {
                        if (isOtp) {
                          _backToCredentials();
                        } else {
                          Navigator.of(context).pop(false);
                        }
                      },
                child: Text(isOtp ? 'رجوع' : 'إلغاء', style: const TextStyle(color: Colors.white54)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

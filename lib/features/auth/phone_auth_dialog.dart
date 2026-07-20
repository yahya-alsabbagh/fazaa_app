import 'dart:math';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import '../../core/theme/app_theme.dart';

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
  final TextEditingController _phoneController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final TextEditingController _smsController = TextEditingController();
  
  bool _isLoading = false;
  String _errorMessage = '';
  bool _obscurePassword = true;
  
  // States for new user flow
  bool _isNewUser = false;
  String? _generatedCode;

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    _smsController.dispose();
    super.dispose();
  }

  /// Normalizes the phone number to a consistent format for use as identifier.
  String _normalizePhone(String raw) {
    String phone = raw.trim();
    if (!phone.startsWith('+')) {
      if (phone.startsWith('0')) {
        phone = '+964${phone.substring(1)}';
      } else if (!phone.startsWith('964')) {
        phone = '+964$phone';
      } else {
        phone = '+$phone';
      }
    }
    phone = phone.replaceAll(RegExp(r'[\s\-]'), '');
    return phone;
  }

  Future<void> _submitLoginOrSendSMS() async {
    final phoneText = _phoneController.text.trim();
    final passwordText = _passwordController.text.trim();

    if (phoneText.isEmpty) {
      _showError('يرجى إدخال رقم الهاتف');
      return;
    }
    if (passwordText.isEmpty) {
      _showError('يرجى إدخال الرمز السري');
      return;
    }
    if (passwordText.length < 6) {
      _showError('الرمز السري يجب أن يكون 6 خانات على الأقل');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    final phoneNumber = _normalizePhone(phoneText);
    final internalEmail = '${phoneNumber.replaceAll('+', '')}@fazaa.game';

    try {
      // 1. Try to sign in with Email/Password
      final credential = await FirebaseAuth.instance.signInWithEmailAndPassword(
        email: internalEmail,
        password: passwordText,
      );

      // If success, they are logged in!
      if (credential.user != null && mounted) {
        Navigator.of(context).pop(true);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'user-not-found' || e.code == 'invalid-credential') {
        // Since Email Enumeration Protection merges user-not-found and wrong-password into invalid-credential,
        // we check via our Cloud Function if the account actually exists.
        try {
          final checkUrl = Uri.parse('https://us-central1-fazaa-sspiq-433f2.cloudfunctions.net/checkUserExists');
          final checkResponse = await http.post(
            checkUrl,
            headers: {
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode({"email": internalEmail}),
          );

          if (checkResponse.statusCode == 200) {
            final data = jsonDecode(checkResponse.body);
            if (data['exists'] == true) {
              // User exists, so the invalid-credential was because of a WRONG PASSWORD!
              _showError('الرمز السري غير صحيح! تأكد من الرمز.');
              return;
            } else {
              // User doesn't exist -> New User!
              _startWhatsAppAuth(phoneNumber);
              return;
            }
          } else {
             // Cloud function failed, fallback to generic message
             _showError('خطأ في التحقق من الحساب، حاول مجدداً.');
             return;
          }
        } catch (err) {
          _showError('خطأ في الاتصال، حاول مجدداً.');
          return;
        }
      } else if (e.code == 'wrong-password') {
        _showError('الرمز السري غير صحيح! تأكد من الرمز.');
      } else if (e.code == 'too-many-requests') {
        _showError('محاولات كثيرة! انتظر قليلاً ثم حاول مجدداً.');
      } else {
        _showError('خطأ في تسجيل الدخول: ${e.message}');
      }
    } catch (e) {
      _showError('حدث خطأ غير متوقع. حاول مرة أخرى.');
    }
  }

  Future<void> _startWhatsAppAuth(String phoneNumber) async {
    try {
      // 1. Generate 6-digit code
      final random = Random();
      _generatedCode = (100000 + random.nextInt(900000)).toString();

      // 2. Format phone for WhatsApp API (remove +)
      final apiPhone = phoneNumber.replaceAll('+', '');

      // 3. Send Request to WhatsApp API via Firebase Cloud Function (Bypassing CORS)
      final url = Uri.parse('https://us-central1-fazaa-sspiq-433f2.cloudfunctions.net/sendWhatsAppOtp');
      final response = await http.post(
        url,
        headers: {
          'Content-Type': 'application/json',
          'Accept': 'application/json',
        },
        body: jsonEncode({
          "recipient": apiPhone,
          "message": _generatedCode,
        }),
      );

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (mounted) {
          setState(() {
            _isNewUser = true;
            _isLoading = false;
          });
        }
      } else {
        debugPrint('WhatsApp API Error: ${response.statusCode} - ${response.body}');
        _showError('فشل في إرسال الكود عبر الواتساب. تأكد من الرقم.');
      }
    } catch (e) {
      debugPrint('[WhatsAppAuth] error: $e');
      _showError('حدث خطأ في الاتصال بالسيرفر. حاول مجدداً.');
    }
  }

  Future<void> _verifySMSAndCreateAccount() async {
    final smsCode = _smsController.text.trim();
    if (smsCode.isEmpty) {
      _showError('يرجى إدخال رمز الواتساب');
      return;
    }

    if (smsCode != _generatedCode) {
      _showError('رمز التفعيل غير صحيح! تأكد من الرمز.');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final phoneText = _phoneController.text.trim();
      final phoneNumber = _normalizePhone(phoneText);
      final internalEmail = '${phoneNumber.replaceAll('+', '')}@fazaa.game';
      final passwordText = _passwordController.text.trim();

      // Create the account since OTP is correct
      final credential = await FirebaseAuth.instance.createUserWithEmailAndPassword(
        email: internalEmail,
        password: passwordText,
      );

      if (credential.user != null && mounted) {
        Navigator.of(context).pop(true);
      }
    } on FirebaseAuthException catch (e) {
      if (e.code == 'email-already-in-use') {
         _showError('هذا الحساب موجود مسبقاً! يبدو أنك أدخلت رمزاً سرياً خاطئاً في البداية.');
      } else {
        _showError('حدث خطأ أثناء التفعيل: ${e.message}');
      }
    } catch (e) {
      _showError('حدث خطأ غير متوقع: $e');
    }
  }

  void _showError(String msg) {
    if (mounted) {
      setState(() {
        _errorMessage = msg;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return PointerInterceptor(
      child: Dialog(
        backgroundColor: AppTheme.surfaceDark,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: AppTheme.neonCyan, width: 2),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header icon
              Icon(_isNewUser ? Icons.chat : Icons.shield_outlined, 
                   color: _isNewUser ? Colors.greenAccent : AppTheme.neonCyan, 
                   size: 48),
              const SizedBox(height: 16),
              
              // Title
              Text(
                _isNewUser ? 'حساب جديد - تفعيل واتساب' : widget.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              
              // Message
              Text(
                _isNewUser 
                  ? 'تم إرسال كود التفعيل إلى رقمك على الواتساب. أدخله لإكمال إنشاء الحساب.' 
                  : widget.message,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 20),

              // Error message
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

              // Fields
              if (!_isNewUser) ...[
                // Phone number field
                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.phone_android, color: AppTheme.neonCyan, size: 20),
                    hintText: '07xxxxxxxxx',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppTheme.neonCyan),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
                const SizedBox(height: 12),

                // Password field
                TextField(
                  controller: _passwordController,
                  obscureText: _obscurePassword,
                  textDirection: TextDirection.ltr,
                  style: const TextStyle(color: Colors.white),
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.lock_outline, color: AppTheme.neonCyan, size: 20),
                    suffixIcon: IconButton(
                      icon: Icon(
                        _obscurePassword ? Icons.visibility_off : Icons.visibility,
                        color: Colors.white38,
                        size: 20,
                      ),
                      onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                    ),
                    hintText: 'الرمز السري (6 خانات على الأقل)',
                    hintStyle: const TextStyle(color: Colors.white38),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: AppTheme.neonCyan),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
                const SizedBox(height: 8),
                
                // Hint
                const Text(
                  'إذا لم يكن لديك حساب، سيتم إرسال كود الواتساب تلقائياً.',
                  style: TextStyle(color: Colors.white30, fontSize: 11),
                  textAlign: TextAlign.center,
                ),
              ] else ...[
                // SMS Code Field
                TextField(
                  controller: _smsController,
                  keyboardType: TextInputType.number,
                  textDirection: TextDirection.ltr,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 24, letterSpacing: 8),
                  decoration: InputDecoration(
                    hintText: '------',
                    hintStyle: const TextStyle(color: Colors.white38, letterSpacing: 8),
                    filled: true,
                    fillColor: Colors.white.withValues(alpha: 0.05),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Colors.white12),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(color: Colors.greenAccent),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  ),
                ),
              ],
              
              const SizedBox(height: 16),

              // Submit button
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: _isNewUser ? Colors.greenAccent : AppTheme.neonCyan,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: _isLoading 
                      ? null 
                      : (_isNewUser ? _verifySMSAndCreateAccount : _submitLoginOrSendSMS),
                  child: _isLoading 
                      ? const SizedBox(
                          width: 20, height: 20,
                          child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
                        )
                      : Text(
                          _isNewUser ? 'تأكيد الواتساب' : 'دخول',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                ),
              ),
              const SizedBox(height: 8),

              // Cancel button
              TextButton(
                onPressed: _isLoading ? null : () {
                  if (_isNewUser) {
                    // Go back to login form
                    setState(() {
                      _isNewUser = false;
                      _errorMessage = '';
                      _generatedCode = null;
                    });
                  } else {
                    Navigator.of(context).pop(false);
                  }
                },
                child: Text(_isNewUser ? 'رجوع' : 'إلغاء', style: const TextStyle(color: Colors.white54)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

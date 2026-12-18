import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../core/theme/app_theme.dart';
import '../map/map_screen.dart';
import 'phone_auth_dialog.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> with SingleTickerProviderStateMixin {
  late AnimationController _pulseController;
  late Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 2.0, end: 15.0).animate(
      CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Background - Cyberpunk Sumerian Pattern
          _buildCuneiformPattern(),
          
          // Ziggurat Silhouette
          _buildZigguratSilhouette(),

          // Main Content
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 32.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Spacer(flex: 2),
                  
                  // Main Title
                  Center(
                    child: Column(
                      children: [
                        Image.asset('assets/images/base/base_256.png', width: 150, height: 150),
                        // العنوان بذهبي معدني وظل تحته.
                        Stack(
                          children: [
                            Transform.translate(
                              offset: const Offset(0, 4),
                              child: Text('فزعة',
                                  style: AppTheme.heading(fontSize: 72, color: AppTheme.frameDark.withValues(alpha: 0.55))
                                      .copyWith(height: 1.1)),
                            ),
                            ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback: (r) => const LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [AppTheme.goldLight, AppTheme.gold, AppTheme.goldDeep],
                              ).createShader(r),
                              child: Text('فزعة',
                                  style: AppTheme.heading(fontSize: 72, color: Colors.white).copyWith(height: 1.1)),
                            ),
                          ],
                        ),
                        Text(
                          '2177',
                          style: Theme.of(context).textTheme.displaySmall?.copyWith(
                            color: AppTheme.warning,
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 4,
                            shadows: [
                              BoxShadow(
                                color: AppTheme.shadow,
                                blurRadius: 10,
                                spreadRadius: 2,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  
                  // Sub Title
                  Center(
                    child: Text(
                      'مستقبل الشوارع القديمة',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        color: AppTheme.textMuted,
                        fontSize: 20,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  
                  const Spacer(flex: 3),
                  
                  // Login Options
                  // Login Options
                  _buildGlassButton(
                    label: 'تسجيل الدخول برقم الهاتف',
                    icon: Icons.phone_android,
                    onTap: () async {
                      final user = FirebaseAuth.instance.currentUser;
                      if (user != null && !user.isAnonymous) {
                        if (mounted) {
                          Navigator.pushReplacement(
                            context,
                            MaterialPageRoute(builder: (context) => const MainMapScreen()),
                          );
                        }
                        return;
                      }

                      final verified = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => const PhoneAuthDialog(
                          title: 'تسجيل الدخول',
                          message: 'أدخل رقم هاتفك لتسجيل الدخول وحفظ بياناتك في فزعة.',
                        ),
                      );
                      if (verified == true && mounted) {
                        Navigator.pushReplacement(
                          context,
                          MaterialPageRoute(builder: (context) => const MainMapScreen()),
                        );
                      }
                    },
                  ),
                  
                  const SizedBox(height: 32),
                  
                  // Primary Action Button (Play as Guest)
                  AnimatedBuilder(
                    animation: _glowAnimation,
                    builder: (context, child) {
                      return GestureDetector(
                        onTap: () async {
                          final user = FirebaseAuth.instance.currentUser;
                          if (user != null && !user.isAnonymous) {
                            await FirebaseAuth.instance.signOut();
                            await FirebaseAuth.instance.signInAnonymously();
                          } else if (user == null) {
                            await FirebaseAuth.instance.signInAnonymously();
                          }
                          
                          if (mounted) {
                            Navigator.pushReplacement(
                              context,
                              MaterialPageRoute(builder: (context) => const MainMapScreen()),
                            );
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          decoration: BoxDecoration(
                            gradient: const LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [AppTheme.goldLight, AppTheme.gold, AppTheme.goldDeep],
                            ),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: AppTheme.frameDark,
                              width: 2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.shadow,
                                blurRadius: _glowAnimation.value,
                                spreadRadius: _glowAnimation.value / 4,
                              ),
                            ],
                          ),
                          child: Center(
                            child: Text(
                              'الدخول كضيف',
                              style: AppTheme.heading(fontSize: 21, color: AppTheme.frameDark),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                  
                  const Spacer(),
                  
                  // Footer
                  Center(
                    child: Text(
                      'Published by SSPiq | شركة التسوق الذكي',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppTheme.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGlassButton({required String label, required IconData icon, required VoidCallback onTap}) {
    return SizedBox(
      height: 54,
      child: OutlinedButton.icon(
        onPressed: onTap,
        icon: Icon(icon, size: 22),
        label: Text(label, style: AppTheme.heading(fontSize: 16, color: AppTheme.textPrimary)),
      ),
    );
  }

  Widget _buildCuneiformPattern() {
    // A simple grid of cuneiform-like characters subtly placed in the background
    final String cuneiform = '𒀭 𒈾 𒈨 𒂗 𒆠 𒀀 𒈾 𒈨 𒂗 𒀭 𒈾 𒈨 𒂗 𒆠 𒀀 𒈾 𒈨 𒂗';
    
    return Opacity(
      opacity: 0.05,
      child: Container(
        padding: const EdgeInsets.all(20),
        child: Wrap(
          spacing: 20,
          runSpacing: 40,
          alignment: WrapAlignment.center,
          children: List.generate(100, (index) {
            return Text(
              cuneiform.split(' ')[index % cuneiform.split(' ').length],
              style: const TextStyle(
                fontFamily: 'FazaaCuneiform',
                color: AppTheme.accent,
                fontSize: 24,
                fontWeight: FontWeight.bold,
              ),
            );
          }),
        ),
      ),
    );
  }

  Widget _buildZigguratSilhouette() {
    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      height: 300,
      child: Opacity(
        opacity: 0.15,
        child: CustomPaint(
          painter: ZigguratPainter(),
        ),
      ),
    );
  }
}

class ZigguratPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = AppTheme.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    final path = Path();
    
    // Draw a stylized Ziggurat using circuit-like straight lines
    final double stepWidth = size.width / 8;
    final double stepHeight = size.height / 4;
    
    // Start bottom left
    path.moveTo(0, size.height);
    
    // First step
    path.lineTo(stepWidth, size.height);
    path.lineTo(stepWidth, size.height - stepHeight);
    
    // Second step
    path.lineTo(stepWidth * 2, size.height - stepHeight);
    path.lineTo(stepWidth * 2, size.height - (stepHeight * 2));
    
    // Third step
    path.lineTo(stepWidth * 3, size.height - (stepHeight * 2));
    path.lineTo(stepWidth * 3, size.height - (stepHeight * 3));
    
    // Top platform
    path.lineTo(size.width - (stepWidth * 3), size.height - (stepHeight * 3));
    
    // Down Third Step
    path.lineTo(size.width - (stepWidth * 3), size.height - (stepHeight * 2));
    path.lineTo(size.width - (stepWidth * 2), size.height - (stepHeight * 2));
    
    // Down Second Step
    path.lineTo(size.width - (stepWidth * 2), size.height - stepHeight);
    path.lineTo(size.width - stepWidth, size.height - stepHeight);
    
    // Down First Step
    path.lineTo(size.width - stepWidth, size.height);
    path.lineTo(size.width, size.height);

    // Add some random "circuit" lines coming off the structure
    path.moveTo(stepWidth * 1.5, size.height - stepHeight);
    path.lineTo(stepWidth * 1.5, size.height - stepHeight * 1.5);
    path.lineTo(stepWidth * 1.2, size.height - stepHeight * 1.5);

    path.moveTo(size.width - (stepWidth * 2.5), size.height - (stepHeight * 2));
    path.lineTo(size.width - (stepWidth * 2.5), size.height - (stepHeight * 2.5));
    path.lineTo(size.width - (stepWidth * 2.8), size.height - (stepHeight * 2.5));

    // Draw the path with a glow effect
    canvas.drawPath(path, paint);
    
    // Add glowing circles at corners
    final glowPaint = Paint()
      ..color = AppTheme.accent
      ..style = PaintingStyle.fill;
      
    canvas.drawCircle(Offset(stepWidth * 3, size.height - (stepHeight * 3)), 4, glowPaint);
    canvas.drawCircle(Offset(size.width - (stepWidth * 3), size.height - (stepHeight * 3)), 4, glowPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

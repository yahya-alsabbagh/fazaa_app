import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

import 'core/constants/app_strings.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';
import 'core/theme/game_art.dart';
import 'core/services/clan_service.dart';
import 'core/services/player_base_service.dart';
import 'core/services/resource_service.dart';

import 'core/services/inbox_service.dart';
import 'core/services/account_service.dart';
import 'core/services/army_service.dart';
import 'core/services/combat_service.dart';
import 'core/services/chat_service.dart';
import 'features/auth/login_screen.dart';
import 'features/map/map_screen.dart';
import 'core/utils/returning_player.dart';
import 'core/web/web_ready.dart';
import 'core/services/cloud_functions.dart';

final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();

/// يُخرج اللاعب فقط إن حُذف حسابه أو عُطّل. خطأ الشبكة لا يُخرجه أبداً.
Future<void> _verifyStoredUser(User user) async {
  const gone = {'user-not-found', 'user-disabled', 'user-token-expired', 'invalid-user-token'};
  try {
    await user.reload();
  } on FirebaseAuthException catch (e) {
    if (!gone.contains(e.code)) return;
    debugPrint('[Fazaa] Stored account is gone (${e.code}). Starting a new guest session.');
    await FirebaseAuth.instance.signOut();
    await FirebaseAuth.instance.signInAnonymously();
  } catch (_) {}
}

Future<void> main() async {
  // 1. Ensure Flutter engine is initialized before any platform calls
  WidgetsFlutterBinding.ensureInitialized();
  // الخطوط الأساسية مضمّنة (assets/google_fonts) وتُحمَّل قبل أول شاشة، فلا
  // يظهر النص بخط بديل ولا يُنزَّل خط احتياطي من الشبكة.
  final fontsReady = GoogleFonts.pendingFonts([
    GoogleFonts.cairo(),
    GoogleFonts.cairo(fontWeight: FontWeight.w700),
    GoogleFonts.changa(fontWeight: FontWeight.w600),
    GoogleFonts.changa(fontWeight: FontWeight.w700),
  ]).timeout(const Duration(seconds: 4), onTimeout: () => const []).catchError((_) => const []);
  // فهرس الرسومات: أي صورة تُضاف لمجلدها تظهر بلا تعديل كود.
  final artReady = GameArt.load();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    
    try {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (e) {
      if (e.toString().contains('web-storage-unsupported')) {
        await FirebaseAuth.instance.setPersistence(Persistence.NONE);
      }
    }

    // الجلسة المحفوظة تُستعاد محلياً بلا شبكة.
    final initialUser = await FirebaseAuth.instance.authStateChanges().first;
    if (initialUser != null) {
      // التحقق من أن الحساب ما زال موجوداً يجري في الخلفية فلا يؤخر الفتح.
      unawaited(_verifyStoredUser(initialUser));
    } else {
      await FirebaseAuth.instance.signInAnonymously();
    }
  } catch (e) {
    debugPrint('[Fazaa] Firebase init failed: $e — continuing without auth.');
  }
  
  ClanService? clanService;
  try {
    clanService = ClanService();
    await clanService.init();
  } catch (e) {
    debugPrint('[Fazaa] ClanService init failed: $e');
  }

  // 2. Force Portrait-Only mode (not supported on web)
  if (!kIsWeb) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
    ]);
  }

  // 3. Transparent status bar with light (white) icons (not supported on web)
  if (!kIsWeb) {
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark, // iOS
      ),
    );
  }

  await fontsReady;
  await artReady;

  // دوال اللعب تبقى شغالة وقت ما اللعبة مفتوحة، فالضغطات ما تنتظر تشغيلها.
  FunctionsWarmer().start();

  runApp(
    // 4. MultiProvider — root of the dependency tree
    MultiProvider(
      providers: [
        ChangeNotifierProvider<LocationService>(
          create: (_) => LocationService(),
        ),
        ChangeNotifierProvider<ClanService>.value(
          value: clanService ?? ClanService(),
        ),

        ChangeNotifierProvider<AccountService>(
          create: (_) => AccountService(),
          lazy: false,
        ),
        ChangeNotifierProvider<InboxService>(
          create: (_) => InboxService(),
        ),
        ChangeNotifierProvider<PlayerBaseService>(
          create: (_) => PlayerBaseService()..init(),
        ),
        ChangeNotifierProvider<ResourceService>(
          create: (_) => ResourceService()..init(),
        ),
        // كسول: مستمع الجيش يبدأ أول ما تنفتح شاشة الثكنة.
        ChangeNotifierProvider<ArmyService>(
          create: (_) => ArmyService(),
        ),
        // غير كسول: الهجمات القادمة وتقارير المعارك تظهر على الخريطة أول ما تنفتح اللعبة.
        ChangeNotifierProvider<CombatService>(
          create: (_) => CombatService(),
          lazy: false,
        ),
        // الدردشة والحضور: غير كسول حتى يبين اللاعب "متصل" أول ما تنفتح اللعبة.
        ChangeNotifierProvider<ChatService>(
          create: (ctx) => ChatService(
            location: ctx.read<LocationService>(),
            bases: ctx.read<PlayerBaseService>(),
            resources: ctx.read<ResourceService>(),
            clans: ctx.read<ClanService>(),
          ),
          lazy: false,
        ),
      ],
      child: const FazaaApp(),
    ),
  );
}

// ── Root App Widget ───────────────────────────────────────────────────────────

class FazaaApp extends StatelessWidget {
  const FazaaApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: AppStrings.appTitle,
      debugShowCheckedModeBanner: false,
      navigatorObservers: [routeObserver],
      theme: AppTheme.darkTheme,
      home: const SplashScreen(),
    );
  }
}

// ── Splash Screen ─────────────────────────────────────────────────────────────

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _glowController;
  late final Animation<double> _glowAnimation;

  @override
  void initState() {
    super.initState();

    // Pulsing neon glow animation
    _glowController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    )..repeat(reverse: true);

    _glowAnimation = Tween<double>(begin: 0.4, end: 1.0).animate(
      CurvedAnimation(parent: _glowController, curve: Curves.easeInOut),
    );

    // Run both in parallel: min 3s splash + permission check
    _initAndNavigate();
  }

  /// تعذّر تحميل الخريطة: يظهر زر إعادة المحاولة بدل التعليق.
  bool _scriptsFailed = false;

  Future<void> _initAndNavigate() async {
    final results = await Future.wait<Object?>([
      waitForPageScripts(),
      ReturningPlayer.check(FirebaseAuth.instance.currentUser),
      // إذن الموقع يُطلب هنا، ولا ينتظره الفتح أكثر من 3 ثوانٍ.
      _initLocation().timeout(const Duration(seconds: 3), onTimeout: () {}),
      // أقل مدة للشاشة حتى لا تومض.
      Future<void>.delayed(const Duration(milliseconds: 600)),
    ]);
    if (!mounted) return;
    if (results[0] != true) {
      setState(() => _scriptsFailed = true);
      return;
    }
    final returning = results[1] == true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => returning ? const MainMapScreen() : const LoginScreen(),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 350),
      ),
    );
  }

  Future<void> _initLocation() async {
    try {
      await context.read<LocationService>().requestPermission();
    } catch (e) {
      debugPrint('[SplashScreen] Location init: $e');
    }
  }

  @override
  void dispose() {
    _glowController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            // ── شعار شاشة التحميل ──────────────────────────
            AnimatedBuilder(
              animation: _glowAnimation,
              builder: (_, __) => Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: _glowAnimation.value * 0.35),
                      blurRadius: 24,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: Icon(
                  Icons.hexagon_outlined,
                  size: 100,
                  color: AppTheme.accent
                      .withValues(alpha: 0.6 + _glowAnimation.value * 0.4),
                ),
              ),
            ),

            const SizedBox(height: 24),

            // ── App Title ──────────────────────────────────
            Text(
              AppStrings.appTitle,
              style: textTheme.displayLarge,
            ),

            const SizedBox(height: 16),

            // ── Status Text ────────────────────────────────
            Directionality(
              textDirection: TextDirection.rtl,
              child: Text(
                AppStrings.checkingPrestige,
                style: textTheme.bodyLarge?.copyWith(
                  color: AppTheme.textMuted,
                ),
                textAlign: TextAlign.center,
              ),
            ),

            const SizedBox(height: 40),

            if (_scriptsFailed) ...[
              Text(
                'تعذّر تحميل الخريطة. تأكد من الاتصال وأعد المحاولة.',
                style: textTheme.bodyMedium?.copyWith(color: AppTheme.textMuted),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: reloadPage,
                icon: const Icon(Icons.refresh),
                label: const Text('إعادة المحاولة'),
              ),
            ] else
              SizedBox(
                width: 180,
                child: LinearProgressIndicator(
                  color: AppTheme.accent,
                  backgroundColor: AppTheme.surfaceDark,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

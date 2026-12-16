import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:provider/provider.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'firebase_options.dart';

import 'core/constants/app_strings.dart';
import 'core/services/location_service.dart';
import 'core/theme/app_theme.dart';
import 'core/services/clan_service.dart';
import 'core/services/player_base_service.dart';
import 'core/services/resource_service.dart';

import 'core/services/inbox_service.dart';
import 'core/services/account_service.dart';
import 'core/services/army_service.dart';
import 'core/services/combat_service.dart';
import 'features/auth/login_screen.dart';
import 'core/services/cloud_functions.dart';

final RouteObserver<ModalRoute<void>> routeObserver = RouteObserver<ModalRoute<void>>();

Future<void> main() async {
  // 1. Ensure Flutter engine is initialized before any platform calls
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    
    try {
      await FirebaseAuth.instance.setPersistence(Persistence.LOCAL);
    } catch (e) {
      if (e.toString().contains('web-storage-unsupported')) {
        await FirebaseAuth.instance.setPersistence(Persistence.NONE);
      }
    }

    // Wait for the auth state to restore from IndexedDB
    final initialUser = await FirebaseAuth.instance.authStateChanges().first;
    if (initialUser != null) {
      try {
        await initialUser.reload();
      } catch (e) {
        debugPrint('[Fazaa] User token invalid (deleted from console). Signing out...');
        await FirebaseAuth.instance.signOut();
        await FirebaseAuth.instance.signInAnonymously();
      }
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

  Future<void> _initAndNavigate() async {
    try {
      await Future.wait([
        // Minimum splash display time
        Future<void>.delayed(const Duration(seconds: 4)), // Increased to 4s for better feel
        // Location permission check with timeout for Web stability
        _initLocation().timeout(const Duration(seconds: 3), onTimeout: () {
          debugPrint('[SplashScreen] Location check timed out - proceeding to map.');
        }),
      ]);
    } catch (e) {
      debugPrint('[SplashScreen] Init error: $e');
    }

    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (_, __, ___) => const LoginScreen(),
        transitionsBuilder: (_, animation, __, child) => FadeTransition(
          opacity: animation,
          child: child,
        ),
        transitionDuration: const Duration(milliseconds: 1000),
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

            // ── Loading Indicator ──────────────────────────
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

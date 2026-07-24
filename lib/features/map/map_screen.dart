import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart' as google_maps_platform;
import 'dart:math' as math;
import '../inbox/inbox_screen.dart';
import '../../core/services/inbox_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:provider/provider.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import '../../main.dart';
import '../../core/services/location_service.dart';
import '../../core/services/h3_service_interface.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/territory_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/map_style.dart';
import '../../core/utils/marker_generator.dart';
import '../clan/clan_screen.dart';
import '../profile/profile_view.dart';

import '../auth/phone_auth_dialog.dart';

class MainMapScreen extends StatefulWidget {
  const MainMapScreen({super.key});

  @override
  State<MainMapScreen> createState() => _MainMapScreenState();
}

class _MainMapScreenState extends State<MainMapScreen> with RouteAware {
  bool _isOverlayOpen = false;
  bool _isRoutePushed = false;
  DateTime _lastFlutterInteractionTime = DateTime.now().subtract(const Duration(seconds: 1));
  // ── Map Controller ──────────────────────────────────────
  GoogleMapController? _googleMapController;

  // Default: Baghdad, Iraq
  static const LatLng _baghdad = LatLng(33.3152, 44.3661);

  // ── Location Stream ─────────────────────────────────────
  StreamSubscription<geo.Position>? _locationSub;
  StreamSubscription<QuerySnapshot>? _territoriesSub;
  StreamSubscription<QuerySnapshot>? _usersSub;
  Timer? _cooldownTimer;
  Timer? _energyTimer;

  // ── Mock player data ────────────────────────────────────
  String _playerName = 'لاعب';
  int _powerLevel = 85;

  // ── H3 Hexagon Grid ──────────────────────────────────────
  final H3ServiceBase _h3Service = H3ServiceBase();
  BigInt? _currentH3Index;

  // Managers
  Set<Polygon> _polygons = {};
  Set<Polyline> _polylines = {};
  Set<Circle> _circles = {};

  bool _isBgGridInitialized = false;
  geo.Position? _lastPosition;
  bool _isWarRoomMode = false;

  // ── Captured Territories (Phase 7.0) ────────────────────────────────────
  final Map<BigInt, String> _capturedTerritories = {};
  bool _localTerritoriesLoaded = false;
  
  // ── Cooldown & Glow Effects (Phase 8.0) ─────────────────────────────────
  bool _isCooldownActive = false;
  int _cooldownSeconds = 0;
  BigInt? _glowingHexagon;

  // ── Location marker ─────────────────────────────────────────────────────
  Set<Marker> _markers = {};
  BitmapDescriptor? _blueDotMarker;

  CameraPosition? _initialCamera;
  String _currentUserId = 'unknown';

  Future<void> _initUserId() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user != null) {
      _currentUserId = user.uid;
    } else {
      final prefs = await SharedPreferences.getInstance();
      String? guestId = prefs.getString('guest_user_id');
      if (guestId == null) {
        guestId = 'guest_${DateTime.now().millisecondsSinceEpoch}';
        await prefs.setString('guest_user_id', guestId);
      }
      _currentUserId = guestId;
    }
  }

  @override
  void initState() {
    super.initState();
    _initUserId();
    
    // Player name is now handled dynamically by ClanService via context.watch

    final pos = context.read<LocationService>().lastPosition;
    _initialCamera = CameraPosition(
      target: pos != null ? LatLng(pos.latitude, pos.longitude) : _baghdad,
      zoom: 16.0,
    );

    _startLocationTracking();

    // Listen to clan color changes and update map immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClanService>().addListener(_onClanColorChanged);
    });

    // Load territories from local storage first, THEN start Firestore listener
    _initTerritories();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    routeObserver.subscribe(this, ModalRoute.of(context)!);
  }

  Future<void> _initTerritories() async {
    _localTerritoriesLoaded = true;

    _territoriesSub = FirebaseFirestore.instance
        .collection('territories')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      
      final currentUserId = _currentUserId;
      int userTerritoryCount = 0;
      
      // CLEAR local memory to ensure Firebase is the absolute source of truth!
      _capturedTerritories.clear();
      
      for (var doc in snapshot.docs) {
        try {
          final hexInt = BigInt.parse(doc.id, radix: 16);
          final String ownerId = doc.data()['ownerId'] as String? ?? '';
          _capturedTerritories[hexInt] = ownerId;
          
          if (currentUserId != null && ownerId == currentUserId) {
             userTerritoryCount++;
          }
        } catch (e) {
          debugPrint('[MainMapScreen] Error parsing hexIndex: ${doc.id}');
        }
      }
      
      setState(() {});
      
      WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<TerritoryService>().updateCount(userTerritoryCount);
          }
      });
      
      if (_lastPosition != null) {
        _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
      }
    }, onError: (e) {
      debugPrint('[MainMapScreen] Firestore listen error (using local data): $e');
    });

    // Garbage Collector: Auto-delete territories if their owner is deleted from the 'users' collection
    _usersSub = FirebaseFirestore.instance.collection('users').snapshots().listen((snapshot) async {
      if (!mounted) return;
      
      final validUsers = snapshot.docs.map((d) => d.id).toSet();
      
      // Find orphaned territories
      final orphanedHexes = _capturedTerritories.entries
          .where((entry) => !validUsers.contains(entry.value))
          .toList();

      for (var entry in orphanedHexes) {
        final hexDocId = entry.key.toRadixString(16).toUpperCase();
        try {
          await FirebaseFirestore.instance.collection('territories').doc(hexDocId).delete();
          debugPrint('[GarbageCollector] Auto-deleted orphaned territory $hexDocId for deleted user ${entry.value}');
        } catch(e) {
          debugPrint('[GarbageCollector] Error deleting orphaned territory: $e');
        }
      }
    });
  }

  void _onClanColorChanged() {
    if (_lastPosition != null && mounted) {
      _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
    }
  }

  Future<void> _startLocationTracking() async {
    final locationService = context.read<LocationService>();
    try {
      await locationService.requestPermission();
      
      // Force fetch initial location to make dot appear instantly
      final pos = await locationService.getCurrentPosition();
      _onPositionUpdate(pos);
      
      _locationSub = locationService.positionStream.listen(_onPositionUpdate);
    } catch (e) {
      debugPrint('[MainMapScreen] Location error: $e');
    }
  }

  Future<void> _onPositionUpdate(geo.Position position) async {
    // Throttle on web to prevent WebGL crash from noisy GPS
    if (kIsWeb && _lastPosition != null) {
      final distance = geo.Geolocator.distanceBetween(
        _lastPosition!.latitude,
        _lastPosition!.longitude,
        position.latitude,
        position.longitude,
      );
      // Ignore updates less than 1 meter apart on Web to save CPU/Memory
      if (distance < 1.0) return;
    }

    _lastPosition = position;

    // Use Marker for the blue dot to ensure it renders above polygons
    setState(() {
      _markers = {
        Marker(
          markerId: const MarkerId('my_location'),
          position: LatLng(position.latitude, position.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan),
          zIndex: 100, // Top layer
        )
      };
    });

    if (_googleMapController != null && !_isWarRoomMode) {
      _googleMapController?.animateCamera(
        CameraUpdate.newLatLng(LatLng(position.latitude, position.longitude)),
      );
    }
    _updateHexagonOverlay(position);
  }

  Future<void> _updateHexagonOverlay(geo.Position position,
      {bool forceUpdate = false}) async {
    final latLng = ll.LatLng(position.latitude, position.longitude);
    final h3Index = _h3Service.getH3Index(latLng);

    if (_currentH3Index == h3Index && _isBgGridInitialized && !forceUpdate) {
      return; // No change in hexagon
    }
    _currentH3Index = h3Index;
    
    Set<Polygon> newPolygons = {};
    Set<Polyline> newPolylines = {};

    // NOTE: Ghost grid drawing
    if (!_isBgGridInitialized || forceUpdate) {
      _isBgGridInitialized = true;
    }
    
    // 1. Background grid (VERY subtle, almost invisible)
    // Reduce radius drastically on Web to prevent mobile browser memory crash (WebGL limits)
    final bgRadius = kIsWeb ? 2 : 10; 
    final bgIndices = _h3Service.getHexagonsInRadius(
        h3Index, bgRadius);

    for (final index in bgIndices) {
      final boundary = _h3Service.getHexagonBoundary(index);
      final positions = boundary
          .map((ll.LatLng p) => LatLng(p.latitude, p.longitude))
          .toList();

      // Check if this bg hex is captured
      final String? bgOwnerId = _capturedTerritories[index];
      final bool bgIsCaptured = bgOwnerId != null;
      final currentUid = _currentUserId;
      final bool bgIsMine = bgIsCaptured && bgOwnerId == currentUid;

      if (bgIsCaptured) {
        // Show captured territories even in background with distinct color
        newPolygons.add(Polygon(
          polygonId: PolygonId('bg_$index'),
          points: positions,
          fillColor: bgIsMine 
            ? const Color(0xFFFFD700).withValues(alpha: 0.30) // YELLOW for mine
            : Colors.redAccent.withValues(alpha: 0.20), // Red for enemy
          strokeWidth: 0,
        ));
        newPolylines.add(Polyline(
          polylineId: PolylineId('bg_border_$index'),
          points: [...positions, positions.first],
          color: bgIsMine 
            ? const Color(0xFFFFD700).withValues(alpha: 0.6)
            : Colors.redAccent.withValues(alpha: 0.4),
          width: 2,
        ));
      } else {
        // Uncaptured background - very subtle
        newPolygons.add(Polygon(
          polygonId: PolygonId('bg_$index'),
          points: positions,
          fillColor: const Color(0xFF00FFFF).withValues(alpha: 0.02),
          strokeWidth: 0,
        ));
        newPolylines.add(Polyline(
          polylineId: PolylineId('bg_border_$index'),
          points: [...positions, positions.first],
          color: const Color(0xFF00FFFF).withValues(alpha: 0.08),
          width: 1,
        ));
      }
    }

    // 2. Active Area (Top Layer) - hexagons you can interact with
    final activeIndices =
        _h3Service.getHexagonsInRadius(h3Index, 2); // 19 hexes

    for (final index in activeIndices) {
      final boundary = _h3Service.getHexagonBoundary(index);
      final positions = boundary
          .map((ll.LatLng p) => LatLng(p.latitude, p.longitude))
          .toList();

      final String? ownerId = _capturedTerritories[index];
      final isCaptured = ownerId != null;
      final currentUserId = _currentUserId;
      final isMine = isCaptured && ownerId == currentUserId;
      
      // We remove the background poly explicitly so we can override it
      newPolygons.removeWhere((p) => p.polygonId.value == 'bg_$index');
      newPolylines.removeWhere((p) => p.polylineId.value == 'bg_border_$index');

      // Determine styles based on capture and glow states.
      final bool isGlowing = (_glowingHexagon == index);
      Color polygonFillColor;
      Color polygonStrokeColor;
      double polygonStrokeWidth;
      
      if (isGlowing) {
        polygonFillColor = Colors.white.withValues(alpha: 0.85);
        polygonStrokeColor = Colors.white;
        polygonStrokeWidth = 5.0;
      } else {
        if (isMine) {
          // ★ MY TERRITORY = BRIGHT YELLOW ★
          polygonFillColor = const Color(0xFFFFD700).withValues(alpha: 0.45);
          polygonStrokeColor = const Color(0xFFFFD700);
          polygonStrokeWidth = 3.0;
        } else if (isCaptured) {
          // Enemy territory = Red
          polygonFillColor = Colors.redAccent.withValues(alpha: 0.35);
          polygonStrokeColor = Colors.redAccent;
          polygonStrokeWidth = 2.0;
        } else {
          // Empty active area = subtle white outline (your range)
          polygonFillColor = AppTheme.neonCyan.withValues(alpha: 0.03);
          polygonStrokeColor = AppTheme.neonCyan.withValues(alpha: 0.25);
          polygonStrokeWidth = 1.0;
        }
      }

      newPolygons.add(Polygon(
        polygonId: PolygonId('active_$index'),
        points: positions,
        fillColor: polygonFillColor,
        strokeWidth: 0,
        zIndex: 2,
      ));

      newPolylines.add(Polyline(
        polylineId: PolylineId('border_$index'),
        points: [...positions, positions.first],
        color: polygonStrokeColor,
        width: polygonStrokeWidth.toInt(),
        zIndex: 2,
      ));
    }

    // 3. Global Territories (ensure all owned territories are visible everywhere)
    final drawnIndices = <BigInt>{...bgIndices, ...activeIndices};
    _capturedTerritories.forEach((hexIndex, ownerId) {
      if (ownerId == _currentUserId && !drawnIndices.contains(hexIndex)) {
        final boundary = _h3Service.getHexagonBoundary(hexIndex);
        final positions = boundary
            .map((ll.LatLng p) => LatLng(p.latitude, p.longitude))
            .toList();

        newPolygons.add(Polygon(
          polygonId: PolygonId('global_mine_$hexIndex'),
          points: positions,
          fillColor: const Color(0xFFFFD700).withValues(alpha: 0.30),
          strokeWidth: 0,
        ));
        newPolylines.add(Polyline(
          polylineId: PolylineId('global_mine_border_$hexIndex'),
          points: [...positions, positions.first],
          color: const Color(0xFFFFD700).withValues(alpha: 0.6),
          width: 2,
        ));
      }
    });

    if (!mounted) return;
    setState(() {
      _polygons = newPolygons;
      _polylines = newPolylines;
    });
  }

  @override
  void dispose() {
    routeObserver.unsubscribe(this);
    _locationSub?.cancel();
    _territoriesSub?.cancel();
    _usersSub?.cancel();
    _googleMapController?.dispose();
    _cooldownTimer?.cancel();
    _energyTimer?.cancel();
    context.read<ClanService>().removeListener(_onClanColorChanged);
    super.dispose();
  }

  @override
  void didPushNext() {
    setState(() => _isRoutePushed = true);
  }

  @override
  void didPopNext() {
    setState(() => _isRoutePushed = false);
  }

  // ── Callbacks ───────────────────────────────────────────

  Future<void> _toggleWarRoomMode() async {
    setState(() {
      _isWarRoomMode = !_isWarRoomMode;
    });

    final position = context.read<LocationService>().lastPosition;

    if (_isWarRoomMode) {
      _googleMapController?.animateCamera(
        CameraUpdate.zoomTo(9.5),
      );
    } else {
      if (position != null) {
        // If we are already near the target, do nothing.
        if (_lastPosition != null) {
          final dist = geo.Geolocator.distanceBetween(
            _lastPosition!.latitude, _lastPosition!.longitude,
            position.latitude, position.longitude
          );
          if (dist < 5.0) return; // Already there
        }
        
        _googleMapController?.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(position.latitude, position.longitude),
              zoom: 16.0,
            ),
          ),
        );
      }
    }
  }

  Future<void> _locateMe() async {
    final locationService = context.read<LocationService>();
    geo.Position? position = locationService.lastPosition;

    if (position == null) {
      try {
        position = await locationService.getCurrentPosition();
      } catch (e) {
      debugPrint('[MainMapScreen] _locateMe error: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'تعذر تحديد الموقع، تفقد خدمة الـ GPS وصلاحيات الموقع',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            backgroundColor: AppTheme.cyberRed,
            duration: Duration(seconds: 3),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }
    }

    if (_isWarRoomMode) {
      setState(() {
        _isWarRoomMode = false;
      });
    }

    _googleMapController?.animateCamera(
      CameraUpdate.newCameraPosition(
        CameraPosition(
          target: LatLng(position.latitude, position.longitude),
          zoom: 16.0,
        ),
      ),
    );
  }

  void _onMapCreated(GoogleMapController controller) async {
    _googleMapController = controller;
    
    // Style is already applied in the GoogleMap widget directly
    // try {
    //   await _googleMapController?.setMapStyle(darkMapStyle);
    // } catch (e) {
    //   debugPrint('[MainMapScreen] Error setting map style: $e');
    // }

    if (_lastPosition != null) {
      _updateHexagonOverlay(_lastPosition!);
    }
  }

  void _onMapTap(LatLng tapPosition) async {
    if (_isOverlayOpen || _isWarRoomMode || _isCooldownActive) return;

    // Ignore map tap if a Flutter UI element was just touched!
    if (DateTime.now().difference(_lastFlutterInteractionTime).inMilliseconds < 500) {
      return; 
    }

    final latLng = ll.LatLng(tapPosition.latitude, tapPosition.longitude);
    final tappedH3Index = _h3Service.getH3Index(latLng);

    if (_currentH3Index == null) return;

    // 1. Check if already captured by THIS user (Allow abandoning even if out of range)
    if (_capturedTerritories.containsKey(tappedH3Index)) {
      final ownerId = _capturedTerritories[tappedH3Index];
      final currentUserId = _currentUserId;
      
      if (ownerId == currentUserId) {
        // It's mine, show abandon UI
        setState(() => _isOverlayOpen = true);
        await showModalBottomSheet(
          context: context,
          backgroundColor: Colors.transparent,
          builder: (ctx) => _buildAbandonBottomSheet(tappedH3Index),
        );
        await Future.delayed(const Duration(milliseconds: 300));
        if (mounted) setState(() => _isOverlayOpen = false);
        return;
      }
    }

    // 2. Validate range (within 2 radius) for any other interaction
    final activeIndices = _h3Service.getHexagonsInRadius(_currentH3Index!, 2);

    if (!activeIndices.contains(tappedH3Index)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'المنطقة خارج نطاق سيطرتك!',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            backgroundColor: AppTheme.cyberRed,
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    // Guest check
    final clanService = context.read<ClanService>();
    final user = FirebaseAuth.instance.currentUser;
    if (user != null && user.isAnonymous && clanService.captureCount >= 7) {
      setState(() => _isOverlayOpen = true);
      final verified = await showDialog<bool>(
        context: context,
        builder: (ctx) => const PhoneAuthDialog(
          title: 'تأكيد الهوية',
          message: 'لقد استهلكت أراضي الضيف. يجب تسجيل الدخول لكي تواصل احتلال المزيد من الأراضي وحفظ تقدمك!',
        ),
      );
      await Future.delayed(const Duration(milliseconds: 300));
      if (mounted) setState(() => _isOverlayOpen = false);
      if (verified != true) return;
    }

    // Energy Check
    if (clanService.energy < 5) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'لا تملك طاقة كافية! انتظر حتى يتم تجديد الطاقة.',
              style: TextStyle(fontWeight: FontWeight.bold),
              textAlign: TextAlign.center,
            ),
            backgroundColor: AppTheme.cyberRed,
            duration: Duration(seconds: 2),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
      return;
    }

    // Show capture confirmation UI (works for empty and enemies)
    setState(() => _isOverlayOpen = true);
    await showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildCaptureBottomSheet(tappedH3Index),
    );
    await Future.delayed(const Duration(milliseconds: 300));
    if (mounted) setState(() => _isOverlayOpen = false);
  }

  Future<void> _captureHexagon(BigInt hexIndexBigInt) async {
    final hexIndex = hexIndexBigInt.toRadixString(16).toUpperCase();
    final currentUserId = _currentUserId;
    final clanService = context.read<ClanService>();
    final playerName = clanService.playerName;
    final clanId = clanService.clanId ?? 'no_clan';
    final clanName = clanService.clanName;

    if (clanService.energy < 5) return;
    
    // Deduct energy & inc captures locally immediately
    await clanService.deductEnergyAndIncrementCapture();
    
    // Optimistic UI update
    _capturedTerritories[hexIndexBigInt] = currentUserId;
    if (_lastPosition != null) {
      _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
    }
    
    try {
      await FirebaseFirestore.instance.collection('territories').doc(hexIndex).set({
        'ownerId': currentUserId,
        'clanId': clanId,
        'clanName': clanName,
        'playerId': currentUserId.length > 8 ? currentUserId.substring(0, 8) : currentUserId,
        'playerName': playerName,
        'capturedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      debugPrint('[MainMapScreen] Territory $hexIndex saved to Firestore ✓');
    } catch (e) {
      debugPrint('[MainMapScreen] Firestore write failed: $e');
      // Revert optimistic update if write fails
      _capturedTerritories.remove(hexIndexBigInt);
      if (_lastPosition != null) {
        _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('فشل الاتصال بقاعدة البيانات، لم يتم الحفظ!', textAlign: TextAlign.center),
            backgroundColor: AppTheme.cyberRed,
          )
        );
      }
    }

    // Removed startCooldown logic as territories now remain permanently
  }

  // Local storage caching removed to enforce 100% Firebase sync.

  void _triggerGlowEffect(BigInt hexIndexBigInt) {
    setState(() {
      _glowingHexagon = hexIndexBigInt;
    });
    if (_lastPosition != null) {
      _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
    }

    Future.delayed(const Duration(milliseconds: 700), () { // SLightly longer glow
      if (mounted) {
        setState(() {
          _glowingHexagon = null;
        });
        if (_lastPosition != null) {
          _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
        }
      }
    });
  }

  void _startCooldown(BigInt hexIndexBigInt, int duration) {
    setState(() {
      _isCooldownActive = true;
      _cooldownSeconds = duration;
    });

    _tickCooldown(hexIndexBigInt);
  }

  void _tickCooldown(BigInt hexIndexBigInt) {
    Future.delayed(const Duration(seconds: 1), () {
      if (!mounted) return;
      
      setState(() {
        _cooldownSeconds--;
      });

      if (_cooldownSeconds > 0) {
        _tickCooldown(hexIndexBigInt);
      } else {
        setState(() {
          _isCooldownActive = false;
        });
        
        // Cooldown finished! Now capture it.
        _captureHexagon(hexIndexBigInt);
        _triggerGlowEffect(hexIndexBigInt);
      }
    });
  }

  Future<void> _abandonHexagon(String hexIndex) async {
    // 1. Remove locally for optimistic update
    try {
      final hexInt = BigInt.parse(hexIndex, radix: 16);
      _capturedTerritories.remove(hexInt);
    } catch (_) {}
    
    // 2. Delete from Firestore
    try {
      await FirebaseFirestore.instance.collection('territories').doc(hexIndex).delete();
    } catch (e) {
      debugPrint('[MainMapScreen] Firestore delete failed: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('فشل الاتصال بقاعدة البيانات، لم يتم الحذف!', textAlign: TextAlign.center),
            backgroundColor: AppTheme.cyberRed,
          )
        );
      }
    }
  }

  Widget _buildCaptureBottomSheet(BigInt index) {
    return PointerInterceptor(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 110, left: 16, right: 16),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.cyberRed, width: 2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.cyberRed.withValues(alpha: 0.3),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.security, color: AppTheme.cyberRed, size: 48),
              const SizedBox(height: 16),
              Text(
                'تأكيد السيطرة على هذا القطاع؟',
                style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'معرف القطاع: ${index.toRadixString(16).toUpperCase()}',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 32),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.pop(context),
                    style: OutlinedButton.styleFrom(
                      side: const BorderSide(color: Colors.white54),
                      foregroundColor: Colors.white,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                    child: const Text('إلغاء'),
                  ),
                  ElevatedButton(
                      onPressed: () {
                        Navigator.pop(context); // Close bottom sheet
                        
                        final isEnemy = _capturedTerritories.containsKey(index) && _capturedTerritories[index] != _currentUserId;
                        final duration = 3;

                        _startCooldown(index, duration);
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.cyberRed,
                      foregroundColor: Colors.white,
                      padding:
                          const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                      elevation: 8,
                      shadowColor: AppTheme.cyberRed,
                    ),
                    child: const Text('السيطرة (10 طاقة)',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAbandonBottomSheet(BigInt index) {
    return PointerInterceptor(
      child: Padding(
        padding: const EdgeInsets.only(bottom: 110, left: 16, right: 16),
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: Colors.orange, width: 2),
          boxShadow: [
            BoxShadow(
              color: Colors.orange.withValues(alpha: 0.3),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.warning_amber_rounded, color: Colors.orange, size: 48),
          const SizedBox(height: 16),
          Text(
            'هل تريد التخلي عن هذه المنطقة؟',
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            'ستفقد السيطرة على القطاع: ${index.toRadixString(16).toUpperCase()}',
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppTheme.textMuted),
          ),
          const SizedBox(height: 32),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                style: OutlinedButton.styleFrom(
                  side: const BorderSide(color: Colors.white54),
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                ),
                child: const Text('إلغاء'),
              ),
              ElevatedButton(
                  onPressed: () async {
                    Navigator.pop(context);
                    
                    // Optimistic update
                    setState(() {
                      _capturedTerritories.remove(index);
                    });
                    if (_lastPosition != null) {
                    _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
                  }
                  
                  // Delete from Firestore
                  final hexIndexString = index.toRadixString(16).toUpperCase();
                  await _abandonHexagon(hexIndexString);
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                  elevation: 8,
                  shadowColor: Colors.orange,
                ),
                child: const Text('تخلي عن المنطقة',
                    style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    )));
  }

  // ── Build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Stack(
        children: [
          // ── Full-Screen Google Map ─────────
          if (_initialCamera != null)
            GoogleMap(
              key: const ValueKey('googleMapWidget'),
              style: darkMapStyle,
              onMapCreated: _onMapCreated,
              onTap: (_isOverlayOpen || _isRoutePushed) ? null : _onMapTap,
              initialCameraPosition: _initialCamera!,
              polygons: _polygons,
              polylines: _polylines,
              circles: _circles,
              markers: _markers, // Use markers for other things
              myLocationEnabled: true, // Native blue dot works best
              myLocationButtonEnabled: false,
              compassEnabled: false,
              mapToolbarEnabled: false,
              zoomControlsEnabled: false,
              scrollGesturesEnabled: !(_isOverlayOpen || _isRoutePushed),
              zoomGesturesEnabled: !(_isOverlayOpen || _isRoutePushed),
              rotateGesturesEnabled: !kIsWeb && !(_isOverlayOpen || _isRoutePushed),
              tiltGesturesEnabled: !kIsWeb && !(_isOverlayOpen || _isRoutePushed),
            ),

          Positioned.fill(
            child: Listener(
              behavior: HitTestBehavior.deferToChild,
              onPointerDown: (_) => _lastFlutterInteractionTime = DateTime.now(),
              child: Stack(
                children: [
                  // ── Status Card Overlay (top) ─────────────────
                  SafeArea(
                    child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: PointerInterceptor(
                child: StatusCard(
                  playerName: context.watch<ClanService>().playerName,
                  powerLevel: context.watch<ClanService>().energy,
                ),
              ),
            ),
          ),

          // ── Center Cooldown Overlay ─────────────────
          if (_isCooldownActive)
            Center(
              child: Text(
                '$_cooldownSeconds',
                style: Theme.of(context).textTheme.displayLarge?.copyWith(
                      color: Colors.white,
                      fontSize: 100, // Bigger
                      fontWeight: FontWeight.w900,
                      shadows: [
                        BoxShadow(
                          color: AppTheme.neonCyan.withValues(alpha: 0.9),
                          blurRadius: 30, // Make text itself glow
                          spreadRadius: 10,
                        ),
                        const BoxShadow(
                          color: Colors.black54,
                          blurRadius: 10,
                          offset: Offset(2, 2)
                        ),
                      ],
                    ),
              ),
            ),

          // ── Action Buttons ────────────────────
          Positioned(
            bottom: 140, // Moved higher up to avoid floating bottom nav bar
            right: 16,
            child: PointerInterceptor(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {},
                child: Column(
                  mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton(
                  heroTag: 'warRoomBtn',
                  onPressed: _toggleWarRoomMode,
                  backgroundColor: AppTheme.surfaceDark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side:
                        const BorderSide(color: AppTheme.neonCyan, width: 1.5),
                  ),
                  child: Icon(
                    _isWarRoomMode ? Icons.person_pin_circle : Icons.public,
                    color: AppTheme.neonCyan,
                  ),
                ),
                const SizedBox(height: 16),
                FloatingActionButton(
                  heroTag: 'locateMeBtn',
                  onPressed: _locateMe,
                  backgroundColor: AppTheme.surfaceDark,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side:
                        const BorderSide(color: AppTheme.neonCyan, width: 1.5),
                  ),
                  child: const Icon(
                    Icons.my_location,
                    color: AppTheme.neonCyan,
                  ),
                ),
              ],
            ),
            ),
            ),
          ),

          // ── Bottom Navigation Bar ─────────────────────
          Positioned(
            left: 16,
            right: 16,
            bottom: 24, // Floating above the bottom
            child: PointerInterceptor(
              child: Container(
              padding: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(
                color: AppTheme.surfaceDark.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppTheme.neonCyan, width: 1.5),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.neonCyan.withValues(alpha: 0.15),
                    blurRadius: 20,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _NavButton(
                    icon: Icons.backpack,
                    label: 'الحقيبة',
                    onTap: () {},
                  ),
                  _NavButton(
                    icon: Icons.storefront,
                    label: 'المتجر',
                    onTap: () {},
                  ),
                  _NavButton(
                    icon: Icons.shield,
                    label: 'العشيرة',
                    onTap: () {
                      Navigator.push(
                          context,
                          MaterialPageRoute(
                              builder: (_) => const ClanScreen()));
                    },
                  ),
                  Consumer<InboxService>(
                    builder: (context, inboxService, child) {
                      final hasUnread = inboxService.unreadCount > 0;
                      return _NavButton(
                        icon: Icons.mail_outline,
                        label: 'الرسائل',
                        showBadge: hasUnread,
                        onTap: () {
                          _isRoutePushed = true;
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const InboxScreen()),
                          ).then((_) {
                            if (mounted) setState(() => _isRoutePushed = false);
                          });
                        },
                      );
                    },
                  ),
                ],
              ),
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
}

class _NavButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool showBadge;

  const _NavButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.showBadge = false,
  });

  @override
  Widget build(BuildContext context) {
    const goldColor = Colors.amber; // Matching Profile Gold
    return InkWell(
      onTap: onTap,
      splashColor: goldColor.withValues(alpha: 0.2),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  color: goldColor,
                  size: 28,
                ),
                if (showBadge)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.surfaceDark, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                    color: goldColor,
                    fontWeight: FontWeight.bold,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

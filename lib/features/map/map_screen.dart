import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:pointer_interceptor/pointer_interceptor.dart';
import 'package:google_maps_flutter_platform_interface/google_maps_flutter_platform_interface.dart' as google_maps_platform;
import '../inbox/inbox_screen.dart';
import '../../core/services/inbox_service.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:provider/provider.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  Map<BigInt, String> _capturedTerritories = {};
  Set<BigInt> _mainBaseHexes = {};
  Map<BigInt, Map<String, dynamic>> _buildings = {};
  
  BigInt? _currentH3Index;
  geo.Position? _lastPosition;
  Set<Polyline> _polylines = {};
  Set<Polygon> _polygons = {};
  Set<Circle> _circles = {};
  Set<Marker> _markers = {};
  bool _isBgGridInitialized = false;
  double _currentZoom = 17.0; // Default zoom
  final Map<int, BitmapDescriptor> _baseIcons = {};
  final Map<String, Map<int, Map<int, BitmapDescriptor>>> _towerIcons = {};
  bool _isWarRoomMode = false;

  // ── Captured Territories (Phase 7.0) ────────────────────────────────────
  bool _localTerritoriesLoaded = false;
  
  // ── Cooldown & Glow Effects (Phase 8.0) ─────────────────────────────────
  bool _isCooldownActive = false;
  int _cooldownSeconds = 0;
  BigInt? _glowingHexagon;

  // ── Location marker & Base markers ───────────────────────────────────────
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
    _loadCustomMarkers();
    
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

  Future<void> _loadCustomMarkers() async {
    // Preload base icons for zoom levels 12-20 (slightly bigger than towers)
    for (int i = 12; i <= 20; i++) {
       double towerSize = 32.0 * math.pow(2, i - 16);
       double baseSize = math.max(36.0, towerSize * 1.5); // Fixed minimum size 36px on zoom out so it is always clearly visible!
       _baseIcons[i] = await BitmapDescriptor.asset(
         ImageConfiguration(size: Size(baseSize, baseSize)),
         'assets/images/base_transparent.png',
       );
    }

    // Preload tower icons with star levels (1 to 5) for all supported towers
    final List<String> towerTypes = ['tower_1', 'tower_2'];
    for (final type in towerTypes) {
      _towerIcons[type] = {};
      final ui.Image? img = await MarkerGenerator.loadUiImage('assets/images/$type.png');
      if (img == null) continue;

      for (int zoom = 12; zoom <= 20; zoom++) {
        _towerIcons[type]![zoom] = {};
        double towerSize = 32.0 * math.pow(2, zoom - 16);
        for (int level = 1; level <= 5; level++) {
          _towerIcons[type]![zoom]![level] = await MarkerGenerator.createTowerMarkerWithStars(img, towerSize, level);
        }
      }
    }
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
      int userCalculatedPower = 0;
      
      // CLEAR local memory to ensure Firebase is the absolute source of truth!
      _capturedTerritories.clear();
      _mainBaseHexes.clear();
      _buildings.clear();
      
      for (var doc in snapshot.docs) {
        try {
          final data = doc.data();
          final hexInt = BigInt.parse(doc.id, radix: 16);
          final String ownerId = data['ownerId'] as String? ?? '';
          _capturedTerritories[hexInt] = ownerId;
          
          bool isUserOwner = (currentUserId != null && ownerId == currentUserId);
          if (isUserOwner) {
             userTerritoryCount++;
          }
          
          bool isBaseDoc = data['isMainBase'] == true || data['isBase'] == true || data['baseType'] == 'main';
          if (isBaseDoc) {
            _mainBaseHexes.add(hexInt);
            if (isUserOwner) userCalculatedPower += 100;
          }

          if (data.containsKey('building') && data['building'] != null) {
            _buildings[hexInt] = Map<String, dynamic>.from(data['building']);
            if (isUserOwner) userCalculatedPower += 100;
          }
        } catch (e) {
          debugPrint('[MainMapScreen] Error parsing hexIndex: ${doc.id}');
        }
      }
      
      setState(() {});
      
      WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            context.read<TerritoryService>().updateCount(userTerritoryCount);
            context.read<ClanService>().setPower(userCalculatedPower);
          }
      });
      
      if (_lastPosition != null) {
        _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
      }
      _updateMarkers();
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

    _updateMarkers();

    if (_googleMapController != null && !_isWarRoomMode) {
      _googleMapController?.animateCamera(
        CameraUpdate.newLatLng(LatLng(position.latitude, position.longitude)),
      );
    }
    _updateHexagonOverlay(position);
  }

  void _updateMarkers() {
    final Set<Marker> newMarkers = {};

    // 1. Blue dot (My Location)
    if (_lastPosition != null) {
      newMarkers.add(Marker(
        markerId: const MarkerId('my_location'),
        position: LatLng(_lastPosition!.latitude, _lastPosition!.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan),
        zIndex: 100,
      ));
    }

    // Visibility: own buildings always visible, enemy buildings only in range
    int zoomLevel = _currentZoom.round().clamp(12, 20);
    final visibleHexes = _currentH3Index != null
        ? _h3Service.getHexagonsInRadius(_currentH3Index!, kIsWeb ? 2 : 10)
        : <BigInt>{};

    // 2. Main Bases (zoom-scaled, slightly bigger than towers)
    BitmapDescriptor? baseIcon = _baseIcons[zoomLevel];
    if (baseIcon != null) {
      for (final baseHex in _mainBaseHexes) {
        final String? baseOwner = _capturedTerritories[baseHex];
        final bool isMine = baseOwner == _currentUserId;
        
        // Own buildings always visible; enemy buildings only if in range
        if (!isMine && _currentH3Index != null && !visibleHexes.contains(baseHex)) continue;

        final boundary = _h3Service.getHexagonBoundary(baseHex);
        if (boundary.isNotEmpty) {
          double latSum = 0;
          double lngSum = 0;
          for (final point in boundary) {
            latSum += point.latitude;
            lngSum += point.longitude;
          }
          final center = LatLng(latSum / boundary.length, lngSum / boundary.length);

          newMarkers.add(Marker(
            markerId: MarkerId('base_$baseHex'),
            position: center,
            icon: baseIcon,
            zIndex: 50,
            onTap: () => _handleHexagonInteraction(baseHex),
          ));
        }
      }
    }

    // 3. Buildings (Towers) - zoom-scaled
    for (final hex in _buildings.keys) {
      final String? buildingOwner = _capturedTerritories[hex];
      final bool isMine = buildingOwner == _currentUserId;
      
      // Own buildings always visible; enemy buildings only if in range
      if (!isMine && _currentH3Index != null && !visibleHexes.contains(hex)) continue;

      final building = _buildings[hex]!;
      final String type = building['type'] ?? 'tower_1';
      final int level = (_buildings[hex]?['level'] as num?)?.toInt().clamp(1, 5) ?? 1;
      
      final BitmapDescriptor? towerIcon = _towerIcons[type]?[zoomLevel]?[level] ?? _towerIcons['tower_1']?[zoomLevel]?[1];

      if (towerIcon != null) {
        final boundary = _h3Service.getHexagonBoundary(hex);
        if (boundary.isNotEmpty) {
          double latSum = 0;
          double lngSum = 0;
          for (final point in boundary) {
            latSum += point.latitude;
            lngSum += point.longitude;
          }
          final center = LatLng(latSum / boundary.length, lngSum / boundary.length);

          newMarkers.add(Marker(
            markerId: MarkerId('building_$hex'),
            position: center,
            icon: towerIcon,
            zIndexInt: 49,
            onTap: () => _handleHexagonInteraction(hex),
          ));
        }
      }
    }

    setState(() {
      _markers = newMarkers;
    });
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
            ? const Color(0xFFFFD700).withValues(alpha: 0.15)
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
          polygonFillColor = const Color(0xFFFFD700).withValues(alpha: 0.20);
          polygonStrokeColor = const Color(0xFFFFD700).withValues(alpha: 0.5);
          polygonStrokeWidth = 2.0;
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
    if (_isWarRoomMode) {
      setState(() {
        _isWarRoomMode = false;
      });
    }

    LatLng? targetLatLng;

    // 1. Try to find user's Main Base first
    for (final baseHex in _mainBaseHexes) {
      if (_capturedTerritories[baseHex] == _currentUserId) {
        final boundary = _h3Service.getHexagonBoundary(baseHex);
        if (boundary.isNotEmpty) {
          double latSum = 0;
          double lngSum = 0;
          for (final point in boundary) {
            latSum += point.latitude;
            lngSum += point.longitude;
          }
          targetLatLng = LatLng(latSum / boundary.length, lngSum / boundary.length);
          break;
        }
      }
    }

    // 2. If no main base, try any captured territory belonging to user
    if (targetLatLng == null) {
      for (final entry in _capturedTerritories.entries) {
        if (entry.value == _currentUserId) {
          final boundary = _h3Service.getHexagonBoundary(entry.key);
          if (boundary.isNotEmpty) {
            double latSum = 0;
            double lngSum = 0;
            for (final point in boundary) {
              latSum += point.latitude;
              lngSum += point.longitude;
            }
            targetLatLng = LatLng(latSum / boundary.length, lngSum / boundary.length);
            break;
          }
        }
      }
    }

    // 3. If no territories owned, fall back to GPS location
    if (targetLatLng == null) {
      final locationService = context.read<LocationService>();
      geo.Position? position = locationService.lastPosition ?? _lastPosition;
      if (position != null) {
        targetLatLng = LatLng(position.latitude, position.longitude);
      } else {
        try {
          position = await locationService.getCurrentPosition();
          targetLatLng = LatLng(position.latitude, position.longitude);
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
    }

    if (targetLatLng != null) {
      // Use moveCamera for instant response without web animation lag!
      _googleMapController?.moveCamera(
        CameraUpdate.newCameraPosition(
          CameraPosition(
            target: targetLatLng,
            zoom: 17.0,
          ),
        ),
      );
    }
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
    _handleHexagonInteraction(tappedH3Index);
  }

  void _handleHexagonInteraction(BigInt tappedH3Index) async {
    if (_isOverlayOpen || _isWarRoomMode || _isCooldownActive) return;
    if (_currentH3Index == null) return;

    // 1. Check if already captured by THIS user (Allow abandoning even if out of range)
    if (_capturedTerritories.containsKey(tappedH3Index)) {
      final ownerId = _capturedTerritories[tappedH3Index];
      final currentUserId = _currentUserId;
      
      if (ownerId == currentUserId) {
        // It's mine, show abandon UI
        setState(() => _isOverlayOpen = true);
        await showDialog(
          context: context,
          builder: (ctx) => _buildOwnedTerritoryDialog(tappedH3Index),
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
    await showDialog(
      context: context,
      builder: (ctx) => _buildCaptureDialog(tappedH3Index),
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
    final clanService = context.read<ClanService>();
    try {
      final hexInt = BigInt.parse(hexIndex, radix: 16);
      
      int powerToLose = 0;
      if (_mainBaseHexes.contains(hexInt)) powerToLose += 100;
      if (_buildings.containsKey(hexInt)) powerToLose += 100;

      if (powerToLose > 0) {
        clanService.addPower(-powerToLose);
      }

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

  Widget _buildCaptureDialog(BigInt index) {
    bool isEnemyBase = _mainBaseHexes.contains(index);

    if (isEnemyBase) {
      return Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: PointerInterceptor(
          child: Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.redAccent, width: 2),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: Colors.white, size: 24),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white10,
                        shape: const CircleBorder(),
                      ),
                    ),
                  ],
                ),
                const Icon(Icons.shield, color: Colors.redAccent, size: 48),
                const SizedBox(height: 16),
                Text(
                  'قاعدة محصنة!',
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'لا يمكنك تدمير أو احتلال قواعد اللاعبين الآخرين في الوقت الحالي!',
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.textMuted),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 24),
              ],
            ),
          ),
        ),
      );
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: PointerInterceptor(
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
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close, color: Colors.white, size: 24),
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.white10,
                      shape: const CircleBorder(),
                    ),
                  ),
                ],
              ),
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
                'منطقة إستراتيجية جديدة قابلة للضم إلى نفوذك',
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: AppTheme.textMuted),
              ),
              const SizedBox(height: 32),
              ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context); // Close dialog
                    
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
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOwnedTerritoryDialog(BigInt index) {
    bool isBase = _mainBaseHexes.contains(index);
    bool hasBuilding = _buildings.containsKey(index);
    bool alreadyHasBase = _mainBaseHexes.any((hex) => _capturedTerritories[hex] == _currentUserId);
    bool canBuildBase = false;
    
    if (!isBase && !alreadyHasBase && !hasBuilding) {
      final neighbors = _h3Service.getHexagonsInRadius(index, 1);
      canBuildBase = neighbors.every((hex) => _capturedTerritories[hex] == _currentUserId);
    }

    bool canBuildDefense = !isBase && !hasBuilding && alreadyHasBase;

    int currentLevel = 1;
    if (hasBuilding) {
      currentLevel = (_buildings[index]?['level'] as num?)?.toInt().clamp(1, 5) ?? 1;
    }
    bool canUpgrade = hasBuilding && !isBase && currentLevel < 5;
    final int upgradeCost = currentLevel * 50;

    String subtitle;
    if (isBase) {
      subtitle = 'فقدان القاعدة سيتطلب منك 100 ذهب لبناء واحدة جديدة لاحقاً!';
    } else if (hasBuilding) {
      subtitle = 'يوجد برج دفاعي (المستوى $currentLevel) مبني على هذا القطاع\n(يجب تدمير البرج أولاً قبل التخلي عن المنطقة)';
    } else {
      subtitle = 'أرض خاضعة لسيطرتك العشائرية';
    }

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: PointerInterceptor(
        child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: isBase ? Colors.red : Colors.green, width: 2),
          boxShadow: [
            BoxShadow(
              color: isBase ? Colors.red.withValues(alpha: 0.3) : Colors.green.withValues(alpha: 0.3),
              blurRadius: 20,
              spreadRadius: 2,
            ),
          ],
        ),
        child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close, color: Colors.white, size: 24),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.white10,
                  shape: const CircleBorder(),
                ),
              ),
            ],
          ),
          Icon(isBase ? Icons.home : (hasBuilding ? Icons.cell_tower : Icons.security), 
               color: isBase ? Colors.red : Colors.green, size: 48),
          const SizedBox(height: 16),
          Text(
            isBase ? 'قاعدتك الرئيسية' : (hasBuilding ? 'برج دفاعي' : 'قطاع خاضع لسيطرتك'),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.bold,
                ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: Theme.of(context)
                .textTheme
                .bodyMedium
                ?.copyWith(color: AppTheme.textMuted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 32),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.center,
            children: [
              if (canBuildBase)
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _buildMainBase(index);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  child: const Text('بناء القاعدة (100 ذهب)'),
                ),
              if (canBuildDefense)
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _showConstructionDialog(index);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.blue,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  child: const Text('بناء'),
                ),
              if (canUpgrade)
                ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    _confirmUpgradeTower(index, currentLevel, upgradeCost);
                  },
                  icon: const Icon(Icons.upgrade, size: 22),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amber,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                    elevation: 6,
                  ),
                  label: Text('تطوير (المستوى ${currentLevel + 1}) - $upgradeCost ذهب',
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                ),
              if (hasBuilding && !isBase && currentLevel >= 5)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.amber.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.star, color: Colors.amber, size: 20),
                      SizedBox(width: 8),
                      Text('البرج في المستوى الأقصى (MAX ⭐⭐⭐⭐⭐)',
                          style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold)),
                    ],
                  ),
                ),
              // Destroy tower button (only if has building and not a base)
              if (hasBuilding && !isBase)
                ElevatedButton(
                  onPressed: () {
                    Navigator.pop(context);
                    _confirmDestroyTower(index);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.deepOrange,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  ),
                  child: const Text('تدمير البرج'),
                ),
              // Abandon button (Only show if no building OR if it is the main base)
              if (!hasBuilding || isBase)
                ElevatedButton(
                  onPressed: () {
                    if (isBase) {
                      Navigator.pop(context);
                      _confirmAbandonBase(index);
                    } else {
                      Navigator.pop(context);
                      setState(() {
                        _capturedTerritories.remove(index);
                      });
                      if (_lastPosition != null) {
                        _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
                      }
                      final hexIndexString = index.toRadixString(16).toUpperCase();
                      _abandonHexagon(hexIndexString);
                    }
                  },
                style: ElevatedButton.styleFrom(
                  backgroundColor: isBase ? Colors.red : Colors.orange,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                  elevation: 8,
                  shadowColor: isBase ? Colors.red : Colors.orange,
                ),
                child: Text(isBase ? 'تخلي عن القاعدة' : 'تخلي عن المنطقة',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
          const SizedBox(height: 16),
        ],
      ),
    )));
  }

  void _confirmAbandonBase(BigInt index) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.scaffoldBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
            SizedBox(width: 8),
            Expanded(child: Text('تأكيد التخلي عن القاعدة', style: TextStyle(color: Colors.white, fontSize: 18))),
          ],
        ),
        content: const Text(
          'هل أنت متأكد أنك تريد التخلي عن قاعدتك الرئيسية؟\n\nستفقد القاعدة والقوة المرتبطة بها، وستحتاج 100 ذهب لبناء واحدة جديدة!',
          style: TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              setState(() {
                _capturedTerritories.remove(index);
                _mainBaseHexes.remove(index);
              });
              if (_lastPosition != null) {
                _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
              }
              final hexIndexString = index.toRadixString(16).toUpperCase();
              _abandonHexagon(hexIndexString);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('نعم، تخلي', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _confirmDestroyTower(BigInt index) {
    final int bLevel = (_buildings[index]?['level'] as num?)?.toInt().clamp(1, 5) ?? 1;
    final int powerToLose = 100 + ((bLevel - 1) * 50);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.scaffoldBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.delete_forever, color: Colors.deepOrange, size: 28),
            SizedBox(width: 8),
            Expanded(child: Text('تأكيد تدمير البرج', style: TextStyle(color: Colors.white, fontSize: 18))),
          ],
        ),
        content: Text(
          'هل أنت متأكد أنك تريد تدمير هذا البرج؟\n\nستفقد البرج والقوة المرتبطة به ($powerToLose نقطة). لن تسترد الذهب المستخدم في بنائه.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              final clanService = context.read<ClanService>();
              clanService.addPower(-powerToLose);
              
              final hexIndexString = index.toRadixString(16).toUpperCase();
              await FirebaseFirestore.instance.collection('territories').doc(hexIndexString).update({
                'building': FieldValue.delete(),
              });
              
              setState(() {
                _buildings.remove(index);
              });
              _updateMarkers();
              
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('تم تدمير البرج بنجاح')),
                );
              }
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.deepOrange),
            child: const Text('نعم، دمّر', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  void _showConstructionDialog(BigInt index) {
    showDialog(
      context: context,
      builder: (ctx) => _buildConstructionDialog(index),
    );
  }

  Widget _buildConstructionDialog(BigInt index) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: PointerInterceptor(
        child: Container(
          height: 450,
          decoration: BoxDecoration(
            color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: AppTheme.neonCyan, width: 2),
            boxShadow: [
              BoxShadow(
                color: AppTheme.neonCyan.withValues(alpha: 0.3),
                blurRadius: 20,
                spreadRadius: 2,
              ),
            ],
          ),
          child: DefaultTabController(
            length: 1,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 8, right: 8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text('قائمة البناء العسكري', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                      ),
                      IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close, color: Colors.white70, size: 22),
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white.withValues(alpha: 0.1),
                          shape: const CircleBorder(),
                          padding: const EdgeInsets.all(8),
                        ),
                      ),
                    ],
                  ),
                ),
                const TabBar(
                  indicatorColor: AppTheme.neonCyan,
                  labelColor: AppTheme.neonCyan,
                  unselectedLabelColor: Colors.white54,
                  tabs: [
                    Tab(icon: Icon(Icons.security), text: 'دفاعات'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    children: [
                      // الدفاعات
                      _buildDefenseTab(index),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDefenseTab(BigInt index) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildBuildingCard(
          title: 'برج المراقبة والدفاع',
          description: 'برج دفاعي أساسي لحماية حدودك من المتسللين.',
          imagePath: 'assets/images/tower_1.png',
          goldCost: 50,
          onBuild: () {
            Navigator.pop(context); // Close dialog
            _buildTower(index, 'tower_1', 50);
          },
        ),
        const SizedBox(height: 12),
        _buildBuildingCard(
          title: 'برج الحراسة المطور',
          description: 'برج دفاعي متقدم يعزز تحصينات عشيرتك وحماية أراضيك.',
          imagePath: 'assets/images/tower_2.png',
          goldCost: 50,
          onBuild: () {
            Navigator.pop(context); // Close dialog
            _buildTower(index, 'tower_2', 50);
          },
        ),
      ],
    );
  }

  Widget _buildBuildingCard({
    required String title,
    required String description,
    required String imagePath,
    required int goldCost,
    required VoidCallback onBuild,
  }) {
    return Card(
      color: Colors.white.withValues(alpha: 0.05),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Colors.white24),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Image.asset(imagePath, width: 64, height: 64, fit: BoxFit.contain),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16)),
                  const SizedBox(height: 4),
                  Text(description, style: TextStyle(color: AppTheme.textMuted, fontSize: 12)),
                ],
              ),
            ),
            const SizedBox(width: 16),
            ElevatedButton(
              onPressed: onBuild,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
              ),
              child: Text('بناء\n$goldCost ذهب', textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _buildTower(BigInt index, String type, int cost) async {
    final clanService = context.read<ClanService>();
    
    if (clanService.userGold < cost) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('لا تملك ذهب كافٍ (تحتاج $cost)')),
        );
      }
      return;
    }
    
    final success = await clanService.deductGold(cost);
    if (!success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ أثناء خصم الذهب')),
        );
      }
      return;
    }
    
    final hexIndexString = index.toRadixString(16).toUpperCase();
    await FirebaseFirestore.instance.collection('territories').doc(hexIndexString).set({
      'building': {
        'type': type,
        'level': 1,
        'builtAt': FieldValue.serverTimestamp(),
      }
    }, SetOptions(merge: true));
    
    if (mounted) {
      clanService.addPower(100);
      setState(() {
        _buildings[index] = {
          'type': type,
          'level': 1,
        };
      });
      _updateMarkers();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم البناء بنجاح!')),
      );
    }
  }

  void _confirmUpgradeTower(BigInt index, int currentLevel, int cost) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppTheme.scaffoldBg,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.upgrade, color: Colors.amber, size: 28),
            SizedBox(width: 8),
            Expanded(child: Text('تأكيد تطوير البرج', style: TextStyle(color: Colors.white, fontSize: 18))),
          ],
        ),
        content: Text(
          'هل تريد تطوير هذا البرج إلى المستوى ${currentLevel + 1} مقابل $cost ذهب؟\n\nسيزداد تحصين البرج بنجمة ذهبية إضافية وتحصل على +50 نقطة قوة للعشيرة!',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('إلغاء', style: TextStyle(color: Colors.white54)),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.pop(ctx);
              await _upgradeTower(index, currentLevel, cost);
            },
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
            child: const Text('نعم، طوّر الآن', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Future<void> _upgradeTower(BigInt index, int currentLevel, int cost) async {
    final clanService = context.read<ClanService>();
    
    if (clanService.userGold < cost) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('لا تملك ذهب كافٍ للتطوير (تحتاج $cost ذهب)')),
        );
      }
      return;
    }
    
    final success = await clanService.deductGold(cost);
    if (!success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ أثناء خصم الذهب')),
        );
      }
      return;
    }
    
    final int newLevel = currentLevel + 1;
    final hexIndexString = index.toRadixString(16).toUpperCase();
    await FirebaseFirestore.instance.collection('territories').doc(hexIndexString).set({
      'building': {
        'level': newLevel,
        'upgradedAt': FieldValue.serverTimestamp(),
      }
    }, SetOptions(merge: true));
    
    if (mounted) {
      clanService.addPower(50);
      setState(() {
        if (_buildings.containsKey(index)) {
          _buildings[index]!['level'] = newLevel;
        }
      });
      _updateMarkers();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تم تطوير البرج للمستوى $newLevel بنجاح! ⭐')),
      );
    }
  }

  Future<void> _buildMainBase(BigInt index) async {
    Navigator.pop(context);
    
    final clanService = context.read<ClanService>();
    if (clanService.userGold < 100) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لا تملك ذهب كافٍ لبناء القاعدة (تحتاج 100)')),
        );
      }
      return;
    }
    
    final success = await clanService.deductGold(100);
    if (!success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('حدث خطأ أثناء خصم الذهب')),
        );
      }
      return;
    }
    
    final hexIndexString = index.toRadixString(16).toUpperCase();
    await FirebaseFirestore.instance.collection('territories').doc(hexIndexString).set({
      'isMainBase': true,
      'baseType': 'main',
    }, SetOptions(merge: true));
    
    if (mounted) {
      clanService.addPower(100);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم بناء القاعدة الرئيسية بنجاح!')),
      );
    }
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
              onCameraMove: (position) {
                if ((position.zoom - _currentZoom).abs() >= 1.0) {
                  _currentZoom = position.zoom;
                  _updateMarkers();
                }
              },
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
            bottom: 75, // Positioned nicely above the thinner bottom nav bar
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
            bottom: 6, // Almost touching the bottom edge of the screen!
            child: PointerInterceptor(
              child: Container(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
              decoration: BoxDecoration(
                color: AppTheme.surfaceDark.withValues(alpha: 0.90),
                borderRadius: BorderRadius.circular(20),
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
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Stack(
              clipBehavior: Clip.none,
              children: [
                Icon(
                  icon,
                  color: goldColor,
                  size: 22,
                ),
                if (showBadge)
                  Positioned(
                    right: -2,
                    top: -2,
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: Colors.red,
                        shape: BoxShape.circle,
                        border: Border.all(color: AppTheme.surfaceDark, width: 1.0),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 2),
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: goldColor,
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

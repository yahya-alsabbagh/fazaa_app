import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:provider/provider.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

import '../../core/services/location_service.dart';
import '../../core/services/h3_service_interface.dart';
import '../../core/services/clan_service.dart';
import '../../core/services/territory_service.dart';
import '../../core/theme/app_theme.dart';
import '../../core/theme/map_style.dart';
import '../clan/clan_screen.dart';
import '../profile/profile_view.dart';

class MainMapScreen extends StatefulWidget {
  const MainMapScreen({super.key});

  @override
  State<MainMapScreen> createState() => _MainMapScreenState();
}

class _MainMapScreenState extends State<MainMapScreen> {
  // ── Map Controller ──────────────────────────────────────
  GoogleMapController? _googleMapController;

  // Default: Baghdad, Iraq
  static const LatLng _baghdad = LatLng(33.3152, 44.3661);

  // ── Location Stream ─────────────────────────────────────
  StreamSubscription<geo.Position>? _locationSub;
  StreamSubscription<QuerySnapshot>? _territoriesSub;

  // ── Mock player data ────────────────────────────────────
  final String _playerName = 'أبو درع';
  final int _powerLevel = 85;

  // ── H3 Hexagon Grid ──────────────────────────────────────
  final H3ServiceBase _h3Service = H3ServiceBase();
  BigInt? _currentH3Index;

  // Managers
  Set<Polygon> _polygons = {};
  Set<Polyline> _polylines = {};

  bool _isBgGridInitialized = false;
  geo.Position? _lastPosition;
  bool _isWarRoomMode = false;

  // ── Captured Territories (Phase 7.0) ────────────────────────────────────
  final Set<BigInt> _capturedTerritories = {};
  
  // ── Cooldown & Glow Effects (Phase 8.0) ─────────────────────────────────
  bool _isCooldownActive = false;
  int _cooldownSeconds = 0;
  BigInt? _glowingHexagon;

  @override
  void initState() {
    super.initState();
    _startLocationTracking();

    // Listen to clan color changes and update map immediately
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<ClanService>().addListener(_onClanColorChanged);
    });

    // ── Live listen to captured territories from Firebase
    _territoriesSub = FirebaseFirestore.instance
        .collection('territories')
        .snapshots()
        .listen((snapshot) {
      if (!mounted) return;
      
      setState(() {
        _capturedTerritories.clear();
        int userTerritoryCount = 0;
        final currentUserId = FirebaseAuth.instance.currentUser?.uid;
        
        for (var doc in snapshot.docs) {
          // Document ID is the HexIndex String, we parse it back to BigInt
          try {
            final hexInt = BigInt.parse(doc.id, radix: 16);
            _capturedTerritories.add(hexInt);
            
            // Count territories owned by Current User
            if (currentUserId != null && doc.data()['ownerId'] == currentUserId) {
               userTerritoryCount++;
            }
          } catch (e) {
            debugPrint('[MainMapScreen] Error parsing hexIndex: ${doc.id}');
          }
        }
        
        // Update the shared TerritoryService Provider
        WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              context.read<TerritoryService>().updateCount(userTerritoryCount);
            }
        });
      });
      
      if (_lastPosition != null) {
        _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
      }
    }, onError: (e) {
      debugPrint('[MainMapScreen] Error listening to territories: $e');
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
      _locationSub = locationService.positionStream.listen(_onPositionUpdate);
    } catch (e) {
      debugPrint('[MainMapScreen] Location error: $e');
    }
  }

  Future<void> _onPositionUpdate(geo.Position position) async {
    _lastPosition = position;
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
    
    // To maintain similar logic, we build bg grids first
    final bgIndices = _h3Service.getHexagonsInRadius(
        h3Index, 10); // Radius 10 is ~331 hexagons (good sweetspot)

    for (final index in bgIndices) {
      final boundary = _h3Service.getHexagonBoundary(index);
      final positions = boundary
          .map((ll.LatLng p) => LatLng(p.latitude, p.longitude))
          .toList();

      newPolygons.add(Polygon(
        polygonId: PolygonId('bg_$index'),
        points: positions,
        fillColor: const Color(0xFF00FFFF).withValues(alpha: 0.05), // Neon Cyan Ghost-Grid (reduced from 0.15)
        strokeWidth: 0,
      ));

      newPolylines.add(Polyline(
        polylineId: PolylineId('bg_border_$index'),
        points: [...positions, positions.first], // Close the loop
        color: const Color(0xFF00FFFF).withValues(alpha: 0.15), // Neon Cyan Ghost-Grid (reduced from 0.35)
        width: 2, // Ghost-Grid
      ));
    }

    // 2. Active Area (Top Layer)
    final activeIndices =
        _h3Service.getHexagonsInRadius(h3Index, 2); // 19 hexes

    for (final index in activeIndices) {
      final boundary = _h3Service.getHexagonBoundary(index);
      final positions = boundary
          .map((ll.LatLng p) => LatLng(p.latitude, p.longitude))
          .toList();

      final isCaptured = _capturedTerritories.contains(index);
      Color clanColor = const Color(0xFF00FFFF);
      if (mounted) {
        clanColor = context.read<ClanService>().clanColor;
      }
      
      final fillColor = isCaptured ? clanColor : const Color(0xFF00FFFF);

      // We remove the background poly explicitly so we can override it clearly with new ID
      newPolygons.removeWhere((p) => p.polygonId.value == 'bg_$index');
      newPolylines.removeWhere((p) => p.polylineId.value == 'bg_border_$index');

      // Determine styles based on capture and glow states.
      final bool isGlowing = (_glowingHexagon == index);
      Color polygonFillColor;
      Color polygonStrokeColor;
      double polygonStrokeWidth;
      
      if (isGlowing) {
        polygonFillColor = Colors.white.withValues(alpha: 0.85); // Increased Glow
        polygonStrokeColor = Colors.white;
        polygonStrokeWidth = 5.0; // Thicker border
      } else {
        polygonFillColor = fillColor.withValues(alpha: isCaptured ? 0.25 : 0.15); // Bright Active (reduced from 0.45 and 0.35)
        polygonStrokeColor = isCaptured ? fillColor : fillColor.withValues(alpha: 0.5);
        polygonStrokeWidth = isCaptured ? 2.0 : 1.0;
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
        zIndex: 3,
      ));
    }

    if (!mounted) return;
    setState(() {
      _polygons = newPolygons;
      _polylines = newPolylines;
    });
  }

  @override
  void dispose() {
    _locationSub?.cancel();
    _territoriesSub?.cancel();
    context.read<ClanService>().removeListener(_onClanColorChanged);
    super.dispose();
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

  void _onMapTap(LatLng tapPosition) {
    if (_isWarRoomMode || _isCooldownActive) return;

    final latLng = ll.LatLng(tapPosition.latitude, tapPosition.longitude);
    final tappedH3Index = _h3Service.getH3Index(latLng);

    if (_currentH3Index == null) return;

    // Validate range (within 2 radius)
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

    // Check if already captured
    if (_capturedTerritories.contains(tappedH3Index)) {
      // Show abandon confirmation UI
      showModalBottomSheet(
        context: context,
        backgroundColor: Colors.transparent,
        builder: (ctx) => _buildAbandonBottomSheet(tappedH3Index),
      );
      return;
    }

    // Show capture confirmation UI
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _buildCaptureBottomSheet(tappedH3Index),
    );
  }

  Future<void> _captureHexagon(BigInt hexIndexBigInt) async {
    final hexIndex = hexIndexBigInt.toRadixString(16).toUpperCase();
    try {
      final currentUserId = FirebaseAuth.instance.currentUser?.uid ?? 'unknown_user';
      // Mally phase: Assume 'no_clan' until clan creation logic is fully implemented.
      final String clanId = 'no_clan';
      
      await FirebaseFirestore.instance.collection('territories').doc(hexIndex).set({
        'ownerId': currentUserId,
        'clanId': clanId,
        'playerId': currentUserId,
        'capturedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));

      // Start the Cooldown immediately
      _startCooldown(hexIndexBigInt);

    } catch (e) {
      debugPrint('[MainMapScreen] Error capturing hexagon: $e');
    }
  }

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

  void _startCooldown(BigInt hexIndexBigInt) {
    setState(() {
      _isCooldownActive = true;
      _cooldownSeconds = 3;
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
        // Trigger glow ONLY after countdown finishes
        _triggerGlowEffect(hexIndexBigInt);
      }
    });
  }

  Future<void> _abandonHexagon(String hexIndex) async {
    try {
      await FirebaseFirestore.instance.collection('territories').doc(hexIndex).delete();
    } catch (e) {
      debugPrint('[MainMapScreen] Error abandoning hexagon: $e');
    }
  }

  Widget _buildCaptureBottomSheet(BigInt index) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: const Border(
          top: BorderSide(color: AppTheme.cyberRed, width: 2),
        ),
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
                onPressed: () async {
                  Navigator.pop(context);
                  setState(() {
                    _capturedTerritories.add(index);
                  });
                  if (_lastPosition != null) {
                    _updateHexagonOverlay(_lastPosition!, forceUpdate: true);
                  }
                  
                  // Save to Firestore & Handle Effects
                  await _captureHexagon(index);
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
    );
  }

  Widget _buildAbandonBottomSheet(BigInt index) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: AppTheme.scaffoldBg.withValues(alpha: 0.95),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: const Border(
          top: BorderSide(color: Colors.orange, width: 2),
        ),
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
    );
  }

  // ── Build ───────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.scaffoldBg,
      body: Stack(
        children: [
          // ── Full-Screen Google Map ─────────
          GoogleMap(
            key: const ValueKey('googleMapWidget'),
            style: darkMapStyle,
            onMapCreated: _onMapCreated,
            onTap: _onMapTap,
            initialCameraPosition: const CameraPosition(
              target: _baghdad,
              zoom: 14.0,
            ),
            polygons: _polygons,
            polylines: _polylines,
            // Web guards: these features are not supported on web
            myLocationEnabled: !kIsWeb,
            myLocationButtonEnabled: false,
            compassEnabled: false,
            mapToolbarEnabled: false,
            zoomControlsEnabled: false,
            rotateGesturesEnabled: !kIsWeb,
            tiltGesturesEnabled: !kIsWeb,
          ),

          // ── Status Card Overlay (top) ─────────────────
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: StatusCard(
                playerName: _playerName,
                powerLevel: _powerLevel,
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

          // ── Bottom Navigation Bar ─────────────────────
          Positioned(
            left: 16,
            right: 16,
            bottom: 24, // Floating above the bottom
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
                  _NavButton(
                    icon: Icons.mail_outline,
                    label: 'الرسائل',
                    onTap: () {},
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

  const _NavButton({
    required this.icon,
    required this.label,
    required this.onTap,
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
            Icon(
              icon,
              color: goldColor,
              size: 28,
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

import re

with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# 1. Remove _updateHexagons() calls from _onPositionUpdate and _updateMarkers
text = text.replace('_updateHexagons();', '// _updateHexagons();')

# 2. Add _promptBuildBase flag
if 'bool _hasPromptedBase = false;' not in text:
    text = text.replace('bool _userHasBase = false;', 'bool _userHasBase = false;\n  bool _hasPromptedBase = false;')

# 3. Add Base icons to class properties
if 'BitmapDescriptor? _myBaseIcon;' not in text:
    text = text.replace('final Map<int, BitmapDescriptor> _baseIcons = {};', '''BitmapDescriptor? _myBaseIcon;
  BitmapDescriptor? _enemyBaseIcon;
  BitmapDescriptor? _blueDotMarker;
  final Map<int, BitmapDescriptor> _baseIcons = {};''')

# 4. Modify _loadCustomMarkers to load the custom markers properly
load_custom_markers_old = '''  Future<void> _loadCustomMarkers() async {
    // Preload base icons for zoom levels 12-20 (slightly bigger than towers) using MarkerGenerator (fromBytes is 100% web safe!)
    final ui.Image? baseImg = await MarkerGenerator.loadUiImage('assets/images/base_256.png');
    if (baseImg != null) {
      for (int i = 12; i <= 20; i++) {
         double towerSize = 32.0 * math.pow(2, i - 16);
         double baseSize = math.max(36.0, towerSize * 1.5); // Fixed minimum size 36px on zoom out so it is always clearly visible!
         try {
           _baseIcons[i] = await MarkerGenerator.createBaseMarker(baseImg, baseSize);
         } catch (e) {
           debugPrint('[MainMapScreen] Error loading base icon for zoom $i: $e');
         }
      }
    } else {
      debugPrint('[MainMapScreen] Could not load ui.Image for asset: assets/images/base_256.png');
    }'''

load_custom_markers_new = '''  Future<void> _loadCustomMarkers() async {
    try {
      _myBaseIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/base_256.png',
      );
      _enemyBaseIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/enemy_base_256.png',
      );
      _blueDotMarker = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
    } catch (e) {
      debugPrint('[MainMapScreen] Error loading base icons: $e');
    }'''

text = text.replace(load_custom_markers_old, load_custom_markers_new)

# 5. Inject _promptBuildBase call into _onPositionUpdate
on_pos_old = '''  Future<void> _onPositionUpdate(geo.Position position) async {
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

    _updateMarkers();'''

on_pos_new = '''  Future<void> _onPositionUpdate(geo.Position position) async {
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

    setState(() {
      _lastPosition = position;
    });

    _updateMarkers();

    if (_currentUserId != null && !_userHasBase && _localTerritoriesLoaded && !_hasPromptedBase) {
       _promptBuildBase();
    }'''

text = text.replace(on_pos_old, on_pos_new)

# 6. Change _updateMarkers to draw the bases using Marker and Blue Dot
update_markers_old = '''    final currentUserId = _currentUserId;
    for (var entry in _allBases.entries) {
       final ownerId = entry.key;
       final pos = entry.value;
       final isMine = (ownerId == currentUserId);
       
       // Draw base as a glowing circle for now
       newCircles.add(Circle(
         circleId: CircleId('base_$ownerId'),
         center: pos,
         radius: 25.0,
         fillColor: (isMine ? _clanColor : Colors.red).withOpacity(0.5),
         strokeColor: isMine ? _clanColor : Colors.red,
         strokeWidth: 2,
       ));
    }'''

update_markers_new = '''    if (_lastPosition != null && _blueDotMarker != null) {
      newMarkers.add(Marker(
        markerId: const MarkerId('my_location'),
        position: LatLng(_lastPosition!.latitude, _lastPosition!.longitude),
        icon: _blueDotMarker!,
        anchor: const Offset(0.5, 0.5),
        zIndex: 100,
      ));
    }
    
    final currentUserId = _currentUserId;
    for (var entry in _allBases.entries) {
       final ownerId = entry.key;
       final pos = entry.value;
       final isMine = (ownerId == currentUserId);
       
       newMarkers.add(Marker(
         markerId: MarkerId('base_$ownerId'),
         position: pos,
         icon: isMine ? (_myBaseIcon ?? BitmapDescriptor.defaultMarker) : (_enemyBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)),
         anchor: const Offset(0.5, 0.5),
         zIndex: 50,
       ));
    }'''

text = text.replace(update_markers_old, update_markers_new)

# 7. Add _promptBuildBase method right after _onPositionUpdate
prompt_method = '''
  void _promptBuildBase() {
    if (_hasPromptedBase) return;
    _hasPromptedBase = true;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return AlertDialog(
          title: const Text('أهلاً بك أيها القائد!'),
          content: const Text('يرجى بناء قاعدتك الرئيسية للبدء. سيتم بناؤها في موقعك الحالي (بمسافة لا تزيد عن 25 متراً).'),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(context);
                if (_lastPosition != null) {
                  _buildMainBase(LatLng(_lastPosition!.latitude, _lastPosition!.longitude));
                }
              },
              child: const Text('ابنِ القاعدة الآن'),
            ),
          ],
        );
      },
    );
  }
'''

# Find end of _onPositionUpdate
pos_update_end = text.find('void _updateMarkers() {')
if pos_update_end != -1:
    text = text[:pos_update_end] + prompt_method + '\n  ' + text[pos_update_end:]

# 8. Disable hexagon drawing completely by preventing _polygons population
poly_old = '''    setState(() {
      _markers = newMarkers;
      _circles = newCircles;
    });'''
poly_new = '''    setState(() {
      _markers = newMarkers;
      _circles = newCircles;
      _polygons = {}; // Disable hexagons
    });'''
text = text.replace(poly_old, poly_new)

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)

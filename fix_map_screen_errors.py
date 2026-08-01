import re

with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# 1. Remove duplicate _blueDotMarker
# Line 89 (approx)
text = re.sub(r'BitmapDescriptor\?\s+_blueDotMarker;\n', '', text, count=1)
# Keep the one near line 75

# 2. Add _hasPromptedBase to properties
if 'bool _hasPromptedBase = false;' not in text:
    text = text.replace('bool _isWarRoomMode = false;', 'bool _isWarRoomMode = false;\n  bool _hasPromptedBase = false;')

# 3. Fix fromAssetImage -> BitmapDescriptor.asset
old_assets = '''      _myBaseIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/base_256.png',
      );
      _enemyBaseIcon = await BitmapDescriptor.fromAssetImage(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/enemy_base_256.png',
      );'''

new_assets = '''      _myBaseIcon = await BitmapDescriptor.asset(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/base_256.png',
      );
      _enemyBaseIcon = await BitmapDescriptor.asset(
        const ImageConfiguration(size: Size(64, 64)),
        'assets/images/base/enemy_base_256.png',
      );'''
text = text.replace(old_assets, new_assets)

# 4. Fix _onPositionUpdate logic for userHasBase
old_onpos = '''    if (_currentUserId != null && !_userHasBase && _localTerritoriesLoaded && !_hasPromptedBase) {
       _promptBuildBase();
    }'''

new_onpos = '''    if (_currentUserId != 'unknown' && _localTerritoriesLoaded && !_hasPromptedBase) {
      bool userHasBase = _mainBaseHexes.any((hex) => _capturedTerritories[hex] == _currentUserId);
      if (!userHasBase) {
        _promptBuildBase();
      }
    }'''
text = text.replace(old_onpos, new_onpos)

# 5. Fix _promptBuildBase LatLng -> BigInt issue
old_prompt = '''                if (_lastPosition != null) {
                  _buildMainBase(LatLng(_lastPosition!.latitude, _lastPosition!.longitude));
                }'''

new_prompt = '''                if (_lastPosition != null) {
                  final latLng = ll.LatLng(_lastPosition!.latitude, _lastPosition!.longitude);
                  final h3Index = _h3Service.getH3Index(latLng);
                  _buildMainBase(h3Index);
                }'''
text = text.replace(old_prompt, new_prompt)

# 6. Optional: fix zIndex -> zIndexInt
text = text.replace('zIndex: 100,', 'zIndexInt: 100,')
text = text.replace('zIndex: 50,', 'zIndexInt: 50,')

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)


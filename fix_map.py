with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

start = text.find('Future<void> _loadCustomMarkers() async {')
if start != -1:
    end = text.find('final List<String> towerTypes', start)
    if end != -1:
        new_block = '''Future<void> _loadCustomMarkers() async {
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
      debugPrint('[MainMapScreen] Error loading base icons: \');
    }

    // Preload tower icons with star levels (1 to 5) for all supported towers
    '''
        text = text[:start] + new_block + text[end:]

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)

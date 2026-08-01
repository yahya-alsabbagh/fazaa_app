import re

with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# Fix the base markers loop inside _updateMarkers()
def replace_base_marker(match):
    return """      // Own buildings always visible; enemy buildings only if in range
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
          icon: isMine ? (_myBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow)) : (_enemyBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)),
          zIndexInt: 50,
          anchor: const Offset(0.5, 0.5),
          onTap: () => _handleHexagonInteraction(baseHex),
        ));
      }"""

# Use regex to find the block for Main Bases
pattern = re.compile(r'// Own buildings always visible; enemy buildings only if in range.*?\}\s*\}\s*\}\s*}', re.DOTALL)

# Let's do a more robust replace using string finding
start_str = "for (final baseHex in _mainBaseHexes) {"
start_idx = text.find(start_str)
if start_idx != -1:
    end_idx = text.find('// 3. Buildings (Towers)', start_idx)
    if end_idx != -1:
        # Re-write the whole 2. Main Bases section
        old_section = text[start_idx:end_idx]
        new_section = """for (final baseHex in _mainBaseHexes) {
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
            icon: isMine ? (_myBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow)) : (_enemyBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)),
            zIndexInt: 50,
            anchor: const Offset(0.5, 0.5),
            onTap: () => _handleHexagonInteraction(baseHex),
          ));
        }
      }
    }

    """
        text = text[:start_idx] + new_section + text[end_idx:]

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)

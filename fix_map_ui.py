import re

with open('lib/features/map/map_screen.dart', 'r', encoding='utf-8') as f:
    text = f.read()

# 1. Update _updateMarkers to use custom base icons
old_markers_base = '''    // 2. Main Bases (zoom-scaled, slightly bigger than towers)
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
    }'''

new_markers_base = '''    // 2. Main Bases (zoom-scaled, slightly bigger than towers)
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
          icon: isMine ? (_myBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueYellow)) : (_enemyBaseIcon ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed)),
          zIndexInt: 50,
          anchor: const Offset(0.5, 0.5),
          onTap: () => _handleHexagonInteraction(baseHex),
        ));
      }
    }'''
text = text.replace(old_markers_base, new_markers_base)


# 2. Fix _blueDotMarker usage in _updateMarkers
old_blue_dot = '''    // 1. Blue dot (My Location)
    if (_lastPosition != null) {
      newMarkers.add(Marker(
        markerId: const MarkerId('my_location'),
        position: LatLng(_lastPosition!.latitude, _lastPosition!.longitude),
        icon: BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueCyan),
        zIndex: 100,
      ));
    }'''

new_blue_dot = '''    // 1. Blue dot (My Location)
    if (_lastPosition != null) {
      newMarkers.add(Marker(
        markerId: const MarkerId('my_location'),
        position: LatLng(_lastPosition!.latitude, _lastPosition!.longitude),
        icon: _blueDotMarker ?? BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue),
        zIndexInt: 100,
        anchor: const Offset(0.5, 0.5),
      ));
    }'''
text = text.replace(old_blue_dot, new_blue_dot)


# 3. Disable Hexagon grid appearance by emptying _polygons and _polylines at the end of _updateHexagonOverlay
old_overlay_end = '''    if (!mounted) return;
    setState(() {
      _polygons = newPolygons;
      _polylines = newPolylines;
    });'''

new_overlay_end = '''    if (!mounted) return;
    setState(() {
      _polygons = {}; // Hexagons disabled completely
      _polylines = {}; // Hexagons disabled completely
    });'''
text = text.replace(old_overlay_end, new_overlay_end)

with open('lib/features/map/map_screen.dart', 'w', encoding='utf-8') as f:
    f.write(text)

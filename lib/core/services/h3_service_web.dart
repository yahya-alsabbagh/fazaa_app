import 'dart:js_interop';
import 'package:latlong2/latlong.dart';
import 'h3_service_interface.dart';

// ── JS Interop Bindings for h3-js v4 ──────────────────────────────────────────
// These bind to the global `h3` object loaded from web/assets/js/h3-js.min.js.
// This file is NEVER loaded on Mobile/Desktop — guaranteed by conditional imports.

@JS('h3.latLngToCell')
external JSString _jsLatLngToCell(JSNumber lat, JSNumber lng, JSNumber res);

@JS('h3.cellToBoundary')
external JSArray<JSArray<JSNumber>> _jsCellToBoundary(JSString h3Index);

@JS('h3.gridDisk')
external JSArray<JSString> _jsGridDisk(JSString origin, JSNumber k);

/// Factory function called by the conditional import system.
H3ServiceBase createH3Service() => H3ServiceWeb();

/// Web implementation using h3-js v4 via dart:js_interop.
class H3ServiceWeb implements H3ServiceBase {
  @override
  BigInt getH3Index(LatLng location, {int? resolution}) {
    final hexStr = _jsLatLngToCell(
      location.latitude.toJS,
      location.longitude.toJS,
      (resolution ?? H3ServiceBase.resolution).toJS,
    ).toDart;
    return BigInt.parse(hexStr, radix: 16);
  }

  @override
  List<LatLng> getHexagonBoundary(BigInt h3Index) {
    final hexStr = h3Index.toRadixString(16);
    final jsCoords = _jsCellToBoundary(hexStr.toJS).toDart;
    return jsCoords.map((pair) {
      final coords = pair.toDart;
      return LatLng(
        coords[0].toDartDouble,
        coords[1].toDartDouble,
      );
    }).toList();
  }

  @override
  List<BigInt> getHexagonsInRadius(BigInt centerIndex, int k) {
    final hexStr = centerIndex.toRadixString(16);
    final jsHexes = _jsGridDisk(hexStr.toJS, k.toJS).toDart;
    return jsHexes.map((h) => BigInt.parse(h.toDart, radix: 16)).toList();
  }
}

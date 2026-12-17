import 'package:h3_flutter/h3_flutter.dart';
import 'package:latlong2/latlong.dart';
import 'h3_service_interface.dart';

/// Factory function called by the conditional import system.
H3ServiceBase createH3Service() => H3ServiceNative();

/// Native (Mobile/Desktop) implementation using h3_flutter FFI.
/// This file is NEVER loaded on Web — guaranteed by conditional imports.
class H3ServiceNative implements H3ServiceBase {
  final H3 _h3 = const H3Factory().load();

  @override
  BigInt getH3Index(LatLng location, {int? resolution}) {
    return _h3.geoToCell(
      GeoCoord(lat: location.latitude, lon: location.longitude),
      resolution ?? H3ServiceBase.resolution,
    );
  }

  @override
  List<LatLng> getHexagonBoundary(BigInt h3Index) {
    final coords = _h3.cellToBoundary(h3Index);
    return coords.map((c) => LatLng(c.lat, c.lon)).toList();
  }

  @override
  List<BigInt> getHexagonsInRadius(BigInt centerIndex, int k) {
    return _h3.gridDisk(centerIndex, k);
  }
}

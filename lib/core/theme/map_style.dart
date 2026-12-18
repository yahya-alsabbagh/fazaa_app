/// نمط الخريطة الثلجي الفاتح (المواصفات د26): أرض بيضاء مزرقة، وطرق بيضاء،
/// وطرق سريعة بلون ذهبي فاتح للتباين، وماء أزرق صافٍ، ونص كحلي يُقرأ تحت الشمس.
const String frostMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#e6eef5"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#3c5670"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#f5f9fc"}]},
  {"elementType": "labels.icon", "stylers": [{"saturation": -50}, {"lightness": 15}]},
  {"featureType": "administrative", "elementType": "geometry.stroke", "stylers": [{"color": "#a3bbd0"}]},
  {"featureType": "administrative.locality", "elementType": "labels.text.fill", "stylers": [{"color": "#1f3a57"}]},
  {"featureType": "landscape.man_made", "elementType": "geometry", "stylers": [{"color": "#dde7f0"}]},
  {"featureType": "poi", "elementType": "geometry", "stylers": [{"color": "#d8e3ed"}]},
  {"featureType": "poi", "elementType": "labels.text.fill", "stylers": [{"color": "#5d7690"}]},
  {"featureType": "poi.business", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#cfe5d4"}]},
  {"featureType": "road", "elementType": "geometry.fill", "stylers": [{"color": "#ffffff"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#c5d5e3"}]},
  {"featureType": "road", "elementType": "labels.text.fill", "stylers": [{"color": "#4d6680"}]},
  {"featureType": "road.highway", "elementType": "geometry.fill", "stylers": [{"color": "#ffe7ad"}]},
  {"featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#e0b968"}]},
  {"featureType": "transit", "elementType": "geometry", "stylers": [{"color": "#d8e3ed"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#8ec3e8"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#2d5a80"}]}
]
''';

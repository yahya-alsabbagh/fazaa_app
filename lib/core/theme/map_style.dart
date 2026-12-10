/// نمط الخريطة الفاتح الدافئ (الطابع العسكري الدافئ، المواصفات 0.2): أرض
/// رملية، وطرق فاتحة، وماء رمادي مزرق، ونص بني داكن يُقرأ تحت الشمس.
const String warmMapStyle = '''
[
  {"elementType": "geometry", "stylers": [{"color": "#e9e2d0"}]},
  {"elementType": "labels.text.fill", "stylers": [{"color": "#5a513c"}]},
  {"elementType": "labels.text.stroke", "stylers": [{"color": "#f4eedf"}]},
  {"elementType": "labels.icon", "stylers": [{"saturation": -60}, {"lightness": 10}]},
  {"featureType": "administrative", "elementType": "geometry.stroke", "stylers": [{"color": "#b9ab86"}]},
  {"featureType": "administrative.locality", "elementType": "labels.text.fill", "stylers": [{"color": "#3f3828"}]},
  {"featureType": "landscape.man_made", "elementType": "geometry", "stylers": [{"color": "#e2dac5"}]},
  {"featureType": "poi", "elementType": "geometry", "stylers": [{"color": "#ddd4bc"}]},
  {"featureType": "poi", "elementType": "labels.text.fill", "stylers": [{"color": "#7a6f55"}]},
  {"featureType": "poi.business", "stylers": [{"visibility": "off"}]},
  {"featureType": "poi.park", "elementType": "geometry", "stylers": [{"color": "#cfd6b2"}]},
  {"featureType": "road", "elementType": "geometry.fill", "stylers": [{"color": "#fbf7ee"}]},
  {"featureType": "road", "elementType": "geometry.stroke", "stylers": [{"color": "#d6cbb0"}]},
  {"featureType": "road", "elementType": "labels.text.fill", "stylers": [{"color": "#6b604a"}]},
  {"featureType": "road.highway", "elementType": "geometry.fill", "stylers": [{"color": "#f0dcaa"}]},
  {"featureType": "road.highway", "elementType": "geometry.stroke", "stylers": [{"color": "#c9ad6b"}]},
  {"featureType": "transit", "elementType": "geometry", "stylers": [{"color": "#ddd4bc"}]},
  {"featureType": "water", "elementType": "geometry", "stylers": [{"color": "#a9c1c6"}]},
  {"featureType": "water", "elementType": "labels.text.fill", "stylers": [{"color": "#4d6468"}]}
]
''';

import 'dart:math' as math;

/// A mosque returned by the Overpass / OpenStreetMap API, enriched with
/// a Haversine distance from the user's current location.
class NearbyMosque {
  const NearbyMosque({
    required this.id,
    required this.lat,
    required this.lon,
    required this.distanceMeters,
    this.nameAr,
    this.nameEn,
  });

  final int id;
  final double lat;
  final double lon;
  final double distanceMeters;

  /// Arabic name from OSM tag `name:ar` (may be null).
  final String? nameAr;

  /// English / transliterated name from OSM tag `name:en` or `name` (may be null).
  final String? nameEn;

  /// Returns the best available localised name, falling back through Arabic →
  /// English → a generic "Mosque" label.
  String localizedName(String languageCode) {
    if (languageCode == 'ar') {
      return nameAr ?? nameEn ?? 'مسجد';
    }
    return nameEn ?? nameAr ?? 'Mosque';
  }

  /// Human-readable distance: metres below 1 km, kilometres above.
  String formattedDistance(String languageCode) {
    if (distanceMeters < 1000) {
      final m = distanceMeters.round();
      return languageCode == 'ar' ? '$m م' : '${m}m';
    }
    final km = (distanceMeters / 1000).toStringAsFixed(1);
    return languageCode == 'ar' ? '$km كم' : '${km}km';
  }

  // ---------------------------------------------------------------------------
  // Static Haversine helper (pure Dart — no package dependency)
  // ---------------------------------------------------------------------------

  /// Returns the distance in metres between two WGS-84 coordinates.
  static double haversineMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusM = 6371000.0;
    final dLat = _toRad(lat2 - lat1);
    final dLon = _toRad(lon2 - lon1);
    final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(_toRad(lat1)) *
            math.cos(_toRad(lat2)) *
            math.sin(dLon / 2) *
            math.sin(dLon / 2);
    return earthRadiusM * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }

  static double _toRad(double deg) => deg * math.pi / 180;
}

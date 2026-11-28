import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../domain/entities/nearby_mosque.dart';

/// Fetches nearby mosques from the OpenStreetMap Overpass API (free, no key).
///
/// Results are sorted by ascending distance from the user's coordinates.
/// A simple in-memory cache avoids re-fetching when the user switches tabs
/// without having moved significantly.
class MosqueRepository {
  MosqueRepository({required http.Client httpClient})
      : _httpClient = httpClient;

  final http.Client _httpClient;

  static const _overpassUrl =
      'https://overpass-api.de/api/interpreter';
  static const _radiusMeters = 5000;
  static const _maxResults = 20;

  // Simple cache: only re-fetch if coordinates changed by >50 m.
  List<NearbyMosque>? _cachedResult;
  double? _cachedLat;
  double? _cachedLon;

  bool _isCacheValid(double lat, double lon) {
    if (_cachedResult == null || _cachedLat == null || _cachedLon == null) {
      return false;
    }
    final dist = NearbyMosque.haversineMeters(
      _cachedLat!,
      _cachedLon!,
      lat,
      lon,
    );
    return dist < 50;
  }

  /// Returns up to [_maxResults] mosques sorted by distance, within
  /// [_radiusMeters] metres of ([lat], [lon]).
  ///
  /// Throws a [MosqueRepositoryException] on network/timeout/parse errors.
  Future<List<NearbyMosque>> fetchNearbyMosques(
    double lat,
    double lon,
  ) async {
    if (_isCacheValid(lat, lon)) return _cachedResult!;

    final query = '''
[out:json][timeout:15];
(
  node["amenity"="place_of_worship"]["religion"="muslim"](around:$_radiusMeters,$lat,$lon);
  way["amenity"="place_of_worship"]["religion"="muslim"](around:$_radiusMeters,$lat,$lon);
);
out center $_maxResults;
''';

    late http.Response response;
    try {
      response = await _httpClient
          .post(
            Uri.parse(_overpassUrl),
            headers: {'Content-Type': 'application/x-www-form-urlencoded'},
            body: 'data=${Uri.encodeComponent(query)}',
          )
          .timeout(const Duration(seconds: 20));
    } on Exception catch (e) {
      throw MosqueRepositoryException('Network error: $e');
    }

    if (response.statusCode != 200) {
      throw MosqueRepositoryException(
        'Overpass returned HTTP ${response.statusCode}',
      );
    }

    late Map<String, dynamic> json;
    try {
      json = jsonDecode(response.body) as Map<String, dynamic>;
    } on FormatException catch (e) {
      throw MosqueRepositoryException('JSON parse error: $e');
    }

    final elements = (json['elements'] as List<dynamic>? ?? []);
    final mosques = <NearbyMosque>[];

    for (final el in elements) {
      final element = el as Map<String, dynamic>;
      final type = element['type'] as String?;

      double? mLat;
      double? mLon;

      if (type == 'node') {
        mLat = (element['lat'] as num?)?.toDouble();
        mLon = (element['lon'] as num?)?.toDouble();
      } else if (type == 'way') {
        final center = element['center'] as Map<String, dynamic>?;
        mLat = (center?['lat'] as num?)?.toDouble();
        mLon = (center?['lon'] as num?)?.toDouble();
      }

      if (mLat == null || mLon == null) continue;

      final tags = element['tags'] as Map<String, dynamic>? ?? {};
      final nameAr = tags['name:ar'] as String?;
      final nameEn =
          (tags['name:en'] as String?) ?? (tags['name'] as String?);
      final id = (element['id'] as num).toInt();

      final distance = NearbyMosque.haversineMeters(lat, lon, mLat, mLon);

      mosques.add(
        NearbyMosque(
          id: id,
          lat: mLat,
          lon: mLon,
          nameAr: nameAr,
          nameEn: nameEn,
          distanceMeters: distance,
        ),
      );
    }

    mosques.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));

    _cachedResult = mosques;
    _cachedLat = lat;
    _cachedLon = lon;

    return mosques;
  }

  /// Clears the cache (e.g. after a pull-to-refresh).
  void clearCache() {
    _cachedResult = null;
    _cachedLat = null;
    _cachedLon = null;
  }
}

class MosqueRepositoryException implements Exception {
  const MosqueRepositoryException(this.message);
  final String message;

  @override
  String toString() => 'MosqueRepositoryException: $message';
}

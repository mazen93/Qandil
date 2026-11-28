import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../../domain/entities/nearby_mosque.dart';

/// Fetches nearby mosques with robust multi-endpoint fallbacks:
/// 1. Nominatim OpenStreetMap API (bounded bbox query by lat/lon, fast, highly available).
/// 2. Overpass API (fallback if Nominatim fails or returns empty).
///
/// Features:
/// - Explicit User-Agent header (required by OSM policy).
/// - 8-second connection/read timeouts.
/// - In-memory cache (50m displacement threshold).
class MosqueRepository {
  MosqueRepository({required http.Client httpClient})
      : _httpClient = httpClient;

  final http.Client _httpClient;

  static const _nominatimUrl = 'https://nominatim.openstreetmap.org/search';
  static const _overpassUrl = 'https://overpass-api.de/api/interpreter';
  static const _userAgent = 'QandilApp/1.0 (contact@qandil.app)';
  static const _maxResults = 25;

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

  /// Fetches nearby mosques. Tries Nominatim first, then Overpass as fallback.
  Future<List<NearbyMosque>> fetchNearbyMosques(
    double lat,
    double lon,
  ) async {
    if (_isCacheValid(lat, lon)) return _cachedResult!;

    // 1. Try Nominatim first
    try {
      final mosques = await _fetchFromNominatim(lat, lon);
      if (mosques.isNotEmpty) {
        _cache(mosques, lat, lon);
        return mosques;
      }
    } on Exception {
      // Continue to Overpass fallback
    }

    // 2. Fallback to Overpass API
    try {
      final mosques = await _fetchFromOverpass(lat, lon);
      if (mosques.isNotEmpty) {
        _cache(mosques, lat, lon);
        return mosques;
      }
    } on Exception catch (e) {
      throw MosqueRepositoryException('Failed to fetch mosques: $e');
    }

    // If both returned empty without throwing
    _cache([], lat, lon);
    return [];
  }

  /// Nominatim search with viewbox around lat/lon (~5 km radius = ~0.045 deg).
  Future<List<NearbyMosque>> _fetchFromNominatim(
    double lat,
    double lon,
  ) async {
    const delta = 0.045; // ~5km
    final minLon = lon - delta;
    final maxLon = lon + delta;
    final minLat = lat - delta;
    final maxLat = lat + delta;

    final uri = Uri.parse(
      '$_nominatimUrl?format=json&q=mosque&viewbox=$minLon,$maxLat,$maxLon,$minLat&bounded=1&limit=$_maxResults&accept-language=ar,en',
    );

    final response = await _httpClient.get(
      uri,
      headers: {
        HttpHeaders.userAgentHeader: _userAgent,
        HttpHeaders.acceptHeader: 'application/json',
      },
    ).timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      throw MosqueRepositoryException('Nominatim HTTP ${response.statusCode}');
    }

    final list = jsonDecode(response.body) as List<dynamic>;
    final mosques = <NearbyMosque>[];

    for (final item in list) {
      final map = item as Map<String, dynamic>;
      final mLat = double.tryParse(map['lat']?.toString() ?? '');
      final mLon = double.tryParse(map['lon']?.toString() ?? '');
      if (mLat == null || mLon == null) continue;

      final name = map['name'] as String? ?? '';
      final displayName = map['display_name'] as String? ?? '';
      final resolvedName = name.isNotEmpty
          ? name
          : (displayName.split(',').firstOrNull?.trim() ?? 'مسجد');

      final id = (map['place_id'] as num?)?.toInt() ??
          (map['osm_id'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch;

      final dist = NearbyMosque.haversineMeters(lat, lon, mLat, mLon);

      mosques.add(
        NearbyMosque(
          id: id,
          lat: mLat,
          lon: mLon,
          nameAr: resolvedName,
          nameEn: resolvedName,
          distanceMeters: dist,
        ),
      );
    }

    mosques.sort((a, b) => a.distanceMeters.compareTo(b.distanceMeters));
    return mosques;
  }

  /// Overpass API query.
  Future<List<NearbyMosque>> _fetchFromOverpass(
    double lat,
    double lon,
  ) async {
    final query = '''
[out:json][timeout:8];
(
  node["amenity"="place_of_worship"]["religion"="muslim"](around:5000,$lat,$lon);
  way["amenity"="place_of_worship"]["religion"="muslim"](around:5000,$lat,$lon);
);
out center $_maxResults;
''';

    final response = await _httpClient
        .post(
          Uri.parse(_overpassUrl),
          headers: {
            HttpHeaders.contentTypeHeader: 'application/x-www-form-urlencoded',
            HttpHeaders.userAgentHeader: _userAgent,
          },
          body: 'data=${Uri.encodeComponent(query)}',
        )
        .timeout(const Duration(seconds: 8));

    if (response.statusCode != 200) {
      throw MosqueRepositoryException('Overpass HTTP ${response.statusCode}');
    }

    final json = jsonDecode(response.body) as Map<String, dynamic>;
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
    return mosques;
  }

  void _cache(List<NearbyMosque> mosques, double lat, double lon) {
    _cachedResult = mosques;
    _cachedLat = lat;
    _cachedLon = lon;
  }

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

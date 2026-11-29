import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/entities/radio_station.dart';
import '../../domain/repositories/radio_repository.dart';
import '../datasources/curated_radio_stations.dart';

/// Fetches live Quran radio stations from MP3Quran v3 API with curated HTTPS
/// fallback and persists favorite station IDs locally as JSON.
class RadioRepositoryImpl implements RadioRepository {
  RadioRepositoryImpl({
    http.Client? httpClient,
    Future<Directory> Function()? documentsDirectoryProvider,
  })  : _httpClient = httpClient ?? http.Client(),
        _documentsDirectoryProvider =
            documentsDirectoryProvider ?? getApplicationDocumentsDirectory;

  static const String _arEndpoint =
      'https://www.mp3quran.net/api/v3/radios?language=ar';
  static const String _enEndpoint =
      'https://www.mp3quran.net/api/v3/radios?language=eng';
  static const String _favoritesFileName = 'radio_favorites.json';

  final http.Client _httpClient;
  final Future<Directory> Function() _documentsDirectoryProvider;

  List<RadioStation>? _cachedStations;

  @override
  Future<List<RadioStation>> getStations() async {
    final favoriteIds = await getFavoriteIds();

    if (_cachedStations != null && _cachedStations!.isNotEmpty) {
      return _applyFavorites(_cachedStations!, favoriteIds);
    }

    final remoteStations = await _fetchRemoteStations();
    final merged = _mergeWithCurated(remoteStations);
    _cachedStations = merged;
    return _applyFavorites(merged, favoriteIds);
  }

  Future<List<RadioStation>> _fetchRemoteStations() async {
    try {
      final responses = await Future.wait([
        _httpClient
            .get(Uri.parse(_arEndpoint))
            .timeout(const Duration(seconds: 6)),
        _httpClient
            .get(Uri.parse(_enEndpoint))
            .timeout(const Duration(seconds: 6)),
      ]);

      final arRes = responses[0];
      final enRes = responses[1];

      if (arRes.statusCode != 200 && enRes.statusCode != 200) {
        return const [];
      }

      final arMap = arRes.statusCode == 200
          ? _parseRadiosMap(arRes.body)
          : <int, _RawRadio>{};
      final enMap = enRes.statusCode == 200
          ? _parseRadiosMap(enRes.body)
          : <int, _RawRadio>{};

      final allIds = <int>{...arMap.keys, ...enMap.keys};
      final stations = <RadioStation>[];

      for (final id in allIds) {
        final ar = arMap[id];
        final en = enMap[id];
        final url = (ar?.url.isNotEmpty == true ? ar!.url : en?.url ?? '').trim();
        if (!_isValidHttpsStream(url)) continue;

        stations.add(
          RadioStation(
            id: 'mp3quran_$id',
            nameAr: (ar?.name ?? en?.name ?? '').trim(),
            nameEn: (en?.name ?? ar?.name ?? '').trim(),
            streamUrl: url,
            category: _inferCategory(
              nameAr: ar?.name ?? '',
              nameEn: en?.name ?? '',
            ),
          ),
        );
      }

      return stations;
    } catch (_) {
      // Network offline or timeout -> fall back seamlessly to curated stations.
      return const [];
    }
  }

  Map<int, _RawRadio> _parseRadiosMap(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) return const {};
    final radios = decoded['radios'];
    if (radios is! List) return const {};

    final result = <int, _RawRadio>{};
    for (final item in radios) {
      if (item is! Map<String, dynamic>) continue;
      final id = item['id'];
      final name = item['name'];
      final url = item['url'];
      if (id is int && name is String && url is String) {
        result[id] = _RawRadio(name: name, url: url);
      }
    }
    return result;
  }

  List<RadioStation> _mergeWithCurated(List<RadioStation> remote) {
    final seenUrls = <String>{};
    final result = <RadioStation>[];

    for (final station in kCuratedRadioStations) {
      final normalizedUrl = _normalizeUrl(station.streamUrl);
      if (seenUrls.add(normalizedUrl)) {
        result.add(station);
      }
    }

    for (final station in remote) {
      final normalizedUrl = _normalizeUrl(station.streamUrl);
      if (seenUrls.add(normalizedUrl)) {
        result.add(station);
      }
    }

    return result;
  }

  List<RadioStation> _applyFavorites(
    List<RadioStation> stations,
    Set<String> favoriteIds,
  ) {
    return stations
        .map((s) => s.copyWith(isFavorite: favoriteIds.contains(s.id)))
        .toList(growable: false);
  }

  bool _isValidHttpsStream(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty;
  }

  String _normalizeUrl(String url) {
    final trimmed = url.trim().toLowerCase();
    return trimmed.endsWith('/') ? trimmed.substring(0, trimmed.length - 1) : trimmed;
  }

  RadioCategory _inferCategory({
    required String nameAr,
    required String nameEn,
  }) {
    final lowerEn = nameEn.toLowerCase();
    if (nameAr.contains('الحرم') ||
        nameAr.contains('المسجد النبوي') ||
        nameAr.contains('السعودية') ||
        lowerEn.contains('makkah') ||
        lowerEn.contains('madinah') ||
        lowerEn.contains('haram') ||
        lowerEn.contains('saudia') ||
        lowerEn.contains('saudi')) {
      return RadioCategory.haramain;
    }
    if (nameAr.contains('تفسير') ||
        nameAr.contains('رقية') ||
        nameAr.contains('تراتيل') ||
        nameAr.contains('أذكار') ||
        nameAr.contains('الإذاعة العامة') ||
        lowerEn.contains('tafsir') ||
        lowerEn.contains('ruqyah') ||
        lowerEn.contains('roqiah') ||
        lowerEn.contains('main') ||
        lowerEn.contains('public')) {
      return RadioCategory.general;
    }
    return RadioCategory.reciters;
  }

  @override
  Future<Set<String>> getFavoriteIds() async {
    try {
      final dir = await _documentsDirectoryProvider();
      final file = File(p.join(dir.path, _favoritesFileName));
      if (!await file.exists()) return <String>{};
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return decoded.whereType<String>().toSet();
      }
    } catch (_) {}
    return <String>{};
  }

  @override
  Future<Set<String>> toggleFavorite(String stationId) async {
    final current = await getFavoriteIds();
    final updated = Set<String>.from(current);
    if (!updated.add(stationId)) {
      updated.remove(stationId);
    }
    try {
      final dir = await _documentsDirectoryProvider();
      final file = File(p.join(dir.path, _favoritesFileName));
      await file.writeAsString(jsonEncode(updated.toList(growable: false)));
    } catch (_) {}
    return updated;
  }
}

class _RawRadio {
  const _RawRadio({required this.name, required this.url});
  final String name;
  final String url;
}

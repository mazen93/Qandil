import '../entities/radio_station.dart';

/// Repository contract for fetching Quran radio stations and persisting favorites.
abstract interface class RadioRepository {
  /// Returns available HTTPS radio stations with favorite flags applied.
  Future<List<RadioStation>> getStations();

  /// Returns saved favorite station IDs.
  Future<Set<String>> getFavoriteIds();

  /// Toggles favorite status for [stationId] and returns the updated set.
  Future<Set<String>> toggleFavorite(String stationId);
}

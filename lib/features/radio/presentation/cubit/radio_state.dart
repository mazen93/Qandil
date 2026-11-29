import '../../domain/entities/radio_station.dart';

/// Filter tabs for the Quran Radio station list.
enum RadioFilter {
  all,
  favorites,
  haramain,
  general,
  reciters,
}

/// Immutable state for [RadioCubit].
class RadioState {
  const RadioState({
    this.isLoading = false,
    this.stations = const [],
    this.searchQuery = '',
    this.selectedFilter = RadioFilter.all,
    this.activeStation,
    this.isPlaying = false,
    this.isBuffering = false,
    this.sleepTimerRemaining,
    this.errorMessage,
  });

  final bool isLoading;
  final List<RadioStation> stations;
  final String searchQuery;
  final RadioFilter selectedFilter;
  final RadioStation? activeStation;
  final bool isPlaying;
  final bool isBuffering;
  final Duration? sleepTimerRemaining;
  final String? errorMessage;

  List<RadioStation> get filteredStations {
    final query = searchQuery.trim().toLowerCase();
    return stations.where((station) {
      final matchesFilter = switch (selectedFilter) {
        RadioFilter.all => true,
        RadioFilter.favorites => station.isFavorite,
        RadioFilter.haramain => station.category == RadioCategory.haramain,
        RadioFilter.general => station.category == RadioCategory.general,
        RadioFilter.reciters => station.category == RadioCategory.reciters,
      };
      if (!matchesFilter) return false;
      if (query.isEmpty) return true;
      return station.nameAr.toLowerCase().contains(query) ||
          station.nameEn.toLowerCase().contains(query);
    }).toList(growable: false);
  }

  static const Object _unset = Object();

  RadioState copyWith({
    bool? isLoading,
    List<RadioStation>? stations,
    String? searchQuery,
    RadioFilter? selectedFilter,
    Object? activeStation = _unset,
    bool? isPlaying,
    bool? isBuffering,
    Object? sleepTimerRemaining = _unset,
    Object? errorMessage = _unset,
  }) {
    return RadioState(
      isLoading: isLoading ?? this.isLoading,
      stations: stations ?? this.stations,
      searchQuery: searchQuery ?? this.searchQuery,
      selectedFilter: selectedFilter ?? this.selectedFilter,
      activeStation: identical(activeStation, _unset)
          ? this.activeStation
          : activeStation as RadioStation?,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      sleepTimerRemaining: identical(sleepTimerRemaining, _unset)
          ? this.sleepTimerRemaining
          : sleepTimerRemaining as Duration?,
      errorMessage: identical(errorMessage, _unset)
          ? this.errorMessage
          : errorMessage as String?,
    );
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is RadioState &&
            other.isLoading == isLoading &&
            _listEquals(other.stations, stations) &&
            other.searchQuery == searchQuery &&
            other.selectedFilter == selectedFilter &&
            other.activeStation == activeStation &&
            other.isPlaying == isPlaying &&
            other.isBuffering == isBuffering &&
            other.sleepTimerRemaining == sleepTimerRemaining &&
            other.errorMessage == errorMessage);
  }

  @override
  int get hashCode => Object.hash(
        isLoading,
        Object.hashAll(stations),
        searchQuery,
        selectedFilter,
        activeStation,
        isPlaying,
        isBuffering,
        sleepTimerRemaining,
        errorMessage,
      );

  static bool _listEquals(List<RadioStation> a, List<RadioStation> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

import 'dart:async';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/services/radio_player_service.dart';
import '../../domain/entities/radio_station.dart';
import '../../domain/repositories/radio_repository.dart';
import 'radio_state.dart';

/// Manages live Quran radio station discovery, playback, favorites, and sleep timer.
class RadioCubit extends Cubit<RadioState> {
  RadioCubit({
    required RadioRepository repository,
    required RadioPlayerGateway playerGateway,
  })  : _repository = repository,
        _playerGateway = playerGateway,
        super(const RadioState()) {
    _statusSub = _playerGateway.onStatusChanged.listen((status) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isPlaying: status.isPlaying,
          isBuffering: status.isBuffering,
          errorMessage: status.hasError ? 'stream_failed' : state.errorMessage,
        ),
      );
    });
  }

  final RadioRepository _repository;
  final RadioPlayerGateway _playerGateway;

  StreamSubscription<RadioPlaybackStatus>? _statusSub;
  Timer? _sleepTimer;

  Future<void> loadStations() async {
    if (state.isLoading) return;
    emit(state.copyWith(isLoading: true, errorMessage: null));
    try {
      final stations = await _repository.getStations();
      if (isClosed) return;
      emit(state.copyWith(isLoading: false, stations: stations));
    } catch (_) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isLoading: false,
          errorMessage: 'load_failed',
        ),
      );
    }
  }

  Future<void> playStation(
    RadioStation station, {
    required String albumLabel,
  }) async {
    emit(
      state.copyWith(
        activeStation: station,
        isBuffering: true,
        errorMessage: null,
      ),
    );
    try {
      await _playerGateway.playStation(station, albumLabel: albumLabel);
    } catch (_) {
      if (isClosed) return;
      emit(
        state.copyWith(
          isPlaying: false,
          isBuffering: false,
          errorMessage: 'stream_failed',
        ),
      );
    }
  }

  Future<void> togglePlayPause({required String albumLabel}) async {
    final active = state.activeStation;
    if (active == null) {
      if (state.stations.isNotEmpty) {
        await playStation(state.stations.first, albumLabel: albumLabel);
      }
      return;
    }

    if (state.isPlaying || state.isBuffering) {
      await _playerGateway.pause();
    } else {
      try {
        await _playerGateway.resume();
      } catch (_) {
        await playStation(active, albumLabel: albumLabel);
      }
    }
  }

  Future<void> stop() async {
    _cancelSleepTimer();
    await _playerGateway.stop();
    if (isClosed) return;
    emit(
      state.copyWith(
        isPlaying: false,
        isBuffering: false,
        sleepTimerRemaining: null,
      ),
    );
  }

  Future<void> toggleFavorite(String stationId) async {
    final updatedIds = await _repository.toggleFavorite(stationId);
    if (isClosed) return;
    final updatedStations = state.stations
        .map((s) => s.copyWith(isFavorite: updatedIds.contains(s.id)))
        .toList(growable: false);
    final updatedActive = state.activeStation?.copyWith(
      isFavorite: updatedIds.contains(state.activeStation!.id),
    );
    emit(
      state.copyWith(
        stations: updatedStations,
        activeStation: updatedActive,
      ),
    );
  }

  void setSearchQuery(String query) {
    emit(state.copyWith(searchQuery: query));
  }

  void setFilter(RadioFilter filter) {
    emit(state.copyWith(selectedFilter: filter));
  }

  void setSleepTimer(Duration? duration) {
    _cancelSleepTimer();
    if (duration == null || duration <= Duration.zero) {
      emit(state.copyWith(sleepTimerRemaining: null));
      return;
    }

    emit(state.copyWith(sleepTimerRemaining: duration));
    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (isClosed) {
        timer.cancel();
        return;
      }
      final current = state.sleepTimerRemaining;
      if (current == null || current <= const Duration(seconds: 1)) {
        timer.cancel();
        unawaited(stop());
      } else {
        emit(
          state.copyWith(
            sleepTimerRemaining: current - const Duration(seconds: 1),
          ),
        );
      }
    });
  }

  void clearError() {
    emit(state.copyWith(errorMessage: null));
  }

  void _cancelSleepTimer() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
  }

  @override
  Future<void> close() async {
    _cancelSleepTimer();
    await _statusSub?.cancel();
    return super.close();
  }
}

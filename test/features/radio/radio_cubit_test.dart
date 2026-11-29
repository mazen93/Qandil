import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qandil/features/radio/data/repositories/radio_repository_impl.dart';
import 'package:qandil/features/radio/data/services/radio_player_service.dart';
import 'package:qandil/features/radio/domain/entities/radio_station.dart';
import 'package:qandil/features/radio/domain/repositories/radio_repository.dart';
import 'package:qandil/features/radio/presentation/cubit/radio_cubit.dart';
import 'package:qandil/features/radio/presentation/cubit/radio_state.dart';

class _FakeRadioPlayerGateway implements RadioPlayerGateway {
  final StreamController<RadioPlaybackStatus> _controller =
      StreamController<RadioPlaybackStatus>.broadcast();

  bool throwOnPlay = false;
  RadioStation? lastPlayed;
  int stopCalls = 0;
  int pauseCalls = 0;
  int resumeCalls = 0;

  @override
  Stream<RadioPlaybackStatus> get onStatusChanged => _controller.stream;

  @override
  Future<void> playStation(
    RadioStation station, {
    required String albumLabel,
  }) async {
    if (throwOnPlay) {
      throw Exception('Network error');
    }
    lastPlayed = station;
    _controller.add(const RadioPlaybackStatus(isPlaying: true, isBuffering: false));
  }

  @override
  Future<void> pause() async {
    pauseCalls++;
    _controller.add(const RadioPlaybackStatus(isPlaying: false));
  }

  @override
  Future<void> resume() async {
    resumeCalls++;
    _controller.add(const RadioPlaybackStatus(isPlaying: true));
  }

  @override
  Future<void> stop() async {
    stopCalls++;
    _controller.add(const RadioPlaybackStatus(isPlaying: false));
  }

  @override
  Future<void> dispose() async {
    await _controller.close();
  }
}

class _FakeRadioRepository implements RadioRepository {
  _FakeRadioRepository(this._stations);

  final List<RadioStation> _stations;
  final Set<String> _favorites = {};

  @override
  Future<Set<String>> getFavoriteIds() async => Set<String>.from(_favorites);

  @override
  Future<List<RadioStation>> getStations() async {
    return _stations
        .map((s) => s.copyWith(isFavorite: _favorites.contains(s.id)))
        .toList(growable: false);
  }

  @override
  Future<Set<String>> toggleFavorite(String stationId) async {
    if (!_favorites.add(stationId)) {
      _favorites.remove(stationId);
    }
    return Set<String>.from(_favorites);
  }
}

void main() {
  group('RadioRepositoryImpl', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('qandil_radio_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('falls back to curated HTTPS stations when remote fails', () async {
      final client = MockClient((_) async => http.Response('error', 500));
      final repo = RadioRepositoryImpl(
        httpClient: client,
        documentsDirectoryProvider: () async => tempDir,
      );

      final stations = await repo.getStations();
      expect(stations, isNotEmpty);
      expect(stations.every((s) => s.streamUrl.startsWith('https://')), isTrue);
    });

    test('filters out non-HTTPS remote streams and persists favorites', () async {
      final client = MockClient((request) async {
        final isAr = request.url.queryParameters['language'] == 'ar';
        return http.Response(
          jsonEncode({
            'radios': [
              {
                'id': 1,
                'name': isAr ? 'محطة آمنة' : 'Safe Station',
                'url': 'https://example.com/safe_stream',
              },
              {
                'id': 2,
                'name': isAr ? 'محطة غير آمنة' : 'Insecure Station',
                'url': 'http://example.com/insecure_stream',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final repo = RadioRepositoryImpl(
        httpClient: client,
        documentsDirectoryProvider: () async => tempDir,
      );

      final stations = await repo.getStations();
      expect(stations.any((s) => s.id == 'mp3quran_1'), isTrue);
      expect(stations.any((s) => s.id == 'mp3quran_2'), isFalse);

      await repo.toggleFavorite('mp3quran_1');
      final updated = await repo.getStations();
      expect(updated.firstWhere((s) => s.id == 'mp3quran_1').isFavorite, isTrue);
    });
  });

  group('RadioCubit', () {
    late _FakeRadioPlayerGateway gateway;
    late _FakeRadioRepository repository;
    late RadioCubit cubit;

    const sampleStations = [
      RadioStation(
        id: 'cairo',
        nameAr: 'إذاعة القاهرة',
        nameEn: 'Cairo Radio',
        streamUrl: 'https://example.com/cairo',
        category: RadioCategory.general,
      ),
      RadioStation(
        id: 'makkah',
        nameAr: 'الحرم المكي',
        nameEn: 'Makkah Live',
        streamUrl: 'https://example.com/makkah',
        category: RadioCategory.haramain,
      ),
    ];

    setUp(() {
      gateway = _FakeRadioPlayerGateway();
      repository = _FakeRadioRepository(sampleStations);
      cubit = RadioCubit(repository: repository, playerGateway: gateway);
    });

    tearDown(() async {
      await cubit.close();
      await gateway.dispose();
    });

    test('loads stations, plays, toggles favorite, and filters', () async {
      await cubit.loadStations();
      expect(cubit.state.stations.length, 2);

      await cubit.playStation(sampleStations[1], albumLabel: 'Quran Radio');
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.activeStation?.id, 'makkah');
      expect(cubit.state.isPlaying, isTrue);

      await cubit.toggleFavorite('makkah');
      expect(cubit.state.activeStation?.isFavorite, isTrue);

      cubit.setFilter(RadioFilter.favorites);
      expect(cubit.state.filteredStations.map((s) => s.id), ['makkah']);

      cubit.setFilter(RadioFilter.all);
      cubit.setSearchQuery('cairo');
      expect(cubit.state.filteredStations.map((s) => s.id), ['cairo']);
    });

    test('emits stream_failed error when playback throws', () async {
      gateway.throwOnPlay = true;
      await cubit.playStation(sampleStations.first, albumLabel: 'Quran Radio');
      expect(cubit.state.errorMessage, 'stream_failed');
      expect(cubit.state.isPlaying, isFalse);
    });

    test('sleep timer stops playback when countdown finishes', () async {
      await cubit.playStation(sampleStations.first, albumLabel: 'Quran Radio');
      cubit.setSleepTimer(const Duration(seconds: 2));
      expect(cubit.state.sleepTimerRemaining, const Duration(seconds: 2));

      await Future<void>.delayed(const Duration(milliseconds: 2300));
      expect(gateway.stopCalls, greaterThanOrEqualTo(1));
      expect(cubit.state.sleepTimerRemaining, isNull);
      expect(cubit.state.isPlaying, isFalse);
    });
  });
}

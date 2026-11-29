import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

import '../../../../core/notifications/adhan_player_service.dart';
import '../../domain/entities/radio_station.dart';

/// Snapshot of live radio playback state emitted by [RadioPlayerGateway].
class RadioPlaybackStatus {
  const RadioPlaybackStatus({
    this.isPlaying = false,
    this.isBuffering = false,
    this.hasError = false,
  });

  final bool isPlaying;
  final bool isBuffering;
  final bool hasError;
}

/// Gateway interface abstracting live radio streaming so [RadioCubit] is unit-testable.
abstract interface class RadioPlayerGateway {
  Stream<RadioPlaybackStatus> get onStatusChanged;

  Future<void> playStation(RadioStation station, {required String albumLabel});

  Future<void> pause();

  Future<void> resume();

  Future<void> stop();

  Future<void> dispose();
}

/// Production [RadioPlayerGateway] powered by `just_audio`, `just_audio_background`,
/// and `audio_session`. Shares the single [AudioPlayer] managed by [AdhanPlayerService]
/// to respect `just_audio_background`'s single-player constraint.
class RadioPlayerService implements RadioPlayerGateway {
  RadioPlayerService({
    AudioPlayer? player,
    AdhanPlayerService? adhanPlayer,
  })  : _adhanPlayer = adhanPlayer,
        _ownsPlayer = player == null && adhanPlayer == null,
        _player = player ?? adhanPlayer?.sharedPlayer ?? AudioPlayer() {
    _init();
  }

  final AudioPlayer _player;
  final AdhanPlayerService? _adhanPlayer;
  final bool _ownsPlayer;

  final StreamController<RadioPlaybackStatus> _statusController =
      StreamController<RadioPlaybackStatus>.broadcast();

  StreamSubscription<PlayerState>? _playerStateSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  StreamSubscription<void>? _becomingNoisySub;
  bool _wasPlayingBeforeInterruption = false;

  @override
  Stream<RadioPlaybackStatus> get onStatusChanged => _statusController.stream;

  Future<void> _init() async {
    _playerStateSub = _player.playerStateStream.listen(
      (state) {
        if (!(_adhanPlayer?.isRadioActive ?? true) ||
            (_adhanPlayer?.isAdhanActive ?? false)) {
          _statusController.add(const RadioPlaybackStatus());
          return;
        }

        final buffering = state.processingState == ProcessingState.loading ||
            state.processingState == ProcessingState.buffering;
        _statusController.add(
          RadioPlaybackStatus(
            isPlaying: state.playing,
            isBuffering: buffering,
          ),
        );
      },
      onError: (_) {
        if (_adhanPlayer?.isRadioActive ?? false) {
          _adhanPlayer?.isRadioActive = false;
          _statusController.add(const RadioPlaybackStatus(hasError: true));
        }
      },
    );

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());

      _interruptionSub = session.interruptionEventStream.listen((event) async {
        if (!(_adhanPlayer?.isRadioActive ?? false)) return;
        if (event.begin) {
          _wasPlayingBeforeInterruption = _player.playing;
          if (_player.playing) {
            await _player.pause();
          }
        } else if (_wasPlayingBeforeInterruption &&
            (event.type == AudioInterruptionType.pause ||
                event.type == AudioInterruptionType.duck)) {
          _wasPlayingBeforeInterruption = false;
          await _player.play();
        }
      });

      _becomingNoisySub = session.becomingNoisyEventStream.listen((_) async {
        if ((_adhanPlayer?.isRadioActive ?? false) && _player.playing) {
          await _player.pause();
        }
      });
    } catch (_) {
      // Safe fallback in test harnesses without native audio session channel.
    }
  }

  @override
  Future<void> playStation(
    RadioStation station, {
    required String albumLabel,
  }) async {
    _adhanPlayer?.isRadioActive = true;

    final mediaItem = MediaItem(
      id: station.id,
      album: albumLabel,
      title: station.nameAr,
      artist: station.nameEn,
    );

    final source = AudioSource.uri(
      Uri.parse(station.streamUrl),
      tag: mediaItem,
    );

    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}

    // Reset any prior live stream buffer before loading the next stream on iOS AVPlayer.
    await _player.stop();
    await _player.setAudioSource(source);
    unawaited(_player.play());
  }

  @override
  Future<void> pause() async {
    await _player.pause();
  }

  @override
  Future<void> resume() async {
    _adhanPlayer?.isRadioActive = true;
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}
    await _player.play();
  }

  @override
  Future<void> stop() async {
    _adhanPlayer?.isRadioActive = false;
    await _player.stop();
    _statusController.add(const RadioPlaybackStatus());
  }

  @override
  Future<void> dispose() async {
    await _playerStateSub?.cancel();
    await _interruptionSub?.cancel();
    await _becomingNoisySub?.cancel();
    await _statusController.close();
    if (_ownsPlayer) {
      await _player.dispose();
    }
  }
}

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:just_audio/just_audio.dart';
import 'package:just_audio_background/just_audio_background.dart';

/// Plays the full bundled `assets/audio/adhan.mp3` (2m13s) using `just_audio`
/// when the user taps an Adhan notification or triggers full Adhan playback.
///
/// Shares a single [AudioPlayer] instance with [QuranAudioPlayerService] because
/// `just_audio_background` strictly enforces a single [AudioPlayer] instance
/// across the entire application.
///
/// ## iOS Background Audio Fix
/// On iOS, when a local notification fires its own system sound (adhan.caf),
/// that sound briefly interrupts the AVAudioSession. If `playFullAdhan()` is
/// called at the same moment (from the notification tap handler), the session
/// interruption can kill the in-app `just_audio` playback after a few seconds.
///
/// The fix is a three-layer defence:
/// 1. Wait 1.5 s before starting playback (lets the notification sound finish).
/// 2. Re-activate the AVAudioSession explicitly before each play attempt.
/// 3. A periodic keep-alive heartbeat (every 500 ms) that calls `player.play()`
///    if the iOS audio session is briefly suspended while backgrounded.
class AdhanPlayerService {
  AdhanPlayerService({AudioPlayer? player}) : _injectedPlayer = player;

  static const String assetPath = 'assets/audio/adhan.mp3';

  /// How long to wait before starting playback when called from a notification
  /// tap, so the iOS system notification sound (adhan.caf, ≤30 s) has time to
  /// hand back the AVAudioSession before `just_audio` claims it.
  static const Duration _notificationSoundClearance = Duration(milliseconds: 1500);

  final AudioPlayer? _injectedPlayer;
  AudioPlayer? _player;
  Timer? _scheduledTimer;
  Timer? _keepAliveTimer;
  Completer<void>? _clearanceCompleter;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<AudioInterruptionEvent>? _interruptionSub;
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  bool _isPlaying = false;
  bool _isAdhanActive = false;

  /// Whether live Quran radio currently owns the shared [AudioPlayer].
  bool isRadioActive = false;

  Stream<bool> get isPlayingStream => _playingController.stream;
  bool get isPlaying => _isPlaying;
  bool get isAdhanActive => _isAdhanActive;

  /// Returns the shared [AudioPlayer] instance so [QuranAudioPlayerService]
  /// and [AdhanPlayerService] never create conflicting `just_audio_background` players.
  AudioPlayer get sharedPlayer => _ensurePlayer();

  void _cancelTimers() {
    _scheduledTimer?.cancel();
    _scheduledTimer = null;
    _keepAliveTimer?.cancel();
    _keepAliveTimer = null;
    final pending = _clearanceCompleter;
    _clearanceCompleter = null;
    if (pending != null && !pending.isCompleted) {
      pending.complete();
    }
  }

  AudioPlayer _ensurePlayer() {
    final existing = _player;
    if (existing != null) return existing;

    final created = _injectedPlayer ?? AudioPlayer();
    _player = created;
    _stateSub = created.playerStateStream.listen((state) {
      if (!_isAdhanActive) {
        if (_isPlaying) {
          _isPlaying = false;
          _playingController.add(false);
        }
        return;
      }
      final isWaitingForDelay = _scheduledTimer != null;
      final playingNow = !isWaitingForDelay &&
          state.playing &&
          state.processingState != ProcessingState.completed;
      if (_isPlaying != playingNow) {
        _isPlaying = playingNow;
        _playingController.add(playingNow);
      }
      if (!isWaitingForDelay &&
          state.processingState == ProcessingState.completed) {
        _isAdhanActive = false;
        unawaited(created.stop());
      }
    });
    return created;
  }

  /// Subscribes to [AudioSession] interruption events so that when iOS briefly
  /// suspends the AVAudioSession (e.g. phone call, Siri, notification sound),
  /// we immediately resume the Adhan once the interruption ends.
  Future<void> _listenForInterruptions(AudioPlayer player) async {
    await _interruptionSub?.cancel();
    _interruptionSub = null;
    try {
      final session = await AudioSession.instance;
      _interruptionSub = session.interruptionEventStream.listen((event) {
        if (!_isAdhanActive) return;
        if (event.begin) {
          // Interruption started — just_audio will pause itself; keep flags set.
        } else {
          // Interruption ended — re-activate session and resume playback.
          if (event.type == AudioInterruptionType.pause ||
              event.type == AudioInterruptionType.duck) {
            // Re-activate the audio session and resume.
            session.setActive(true).then((_) {
              if (_isAdhanActive && !player.playing) {
                unawaited(player.play());
              }
            }).ignore();
          }
        }
      });
    } catch (_) {}
  }

  /// Starts the keep-alive heartbeat for [playFullAdhan].
  /// Every 500 ms it checks whether the player has paused unexpectedly
  /// (iOS background session suspension) and calls `play()` if so.
  void _startKeepAlive(AudioPlayer player) {
    _keepAliveTimer?.cancel();
    _keepAliveTimer = Timer.periodic(const Duration(milliseconds: 500), (_) {
      if (!_isAdhanActive) {
        _keepAliveTimer?.cancel();
        _keepAliveTimer = null;
        return;
      }
      if (!player.playing &&
          player.processingState != ProcessingState.completed &&
          player.processingState != ProcessingState.idle) {
        unawaited(player.play());
      }
    });
  }

  /// Plays the full Adhan audio from `assets/audio/adhan.mp3`.
  ///
  /// A short clearance delay ([_notificationSoundClearance]) is applied so the
  /// iOS notification system sound (adhan.caf) has time to release the
  /// AVAudioSession before `just_audio` claims it.
  Future<void> playFullAdhan({
    String title = 'Qandil — Adhan',
    bool fromNotification = false,
  }) async {
    _cancelTimers();
    isRadioActive = false;
    _isAdhanActive = true;
    final player = _ensurePlayer();

    // Configure and activate the audio session up front.
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await session.setActive(true);
    } catch (_) {
      // Safe fallback in test harnesses without native audio session channel.
    }

    // Load the asset while we wait for the notification sound to clear.
    try {
      await player.stop();
      await player.setLoopMode(LoopMode.off);
      await player.setSpeed(1.0);
      await player.setVolume(1.0);
      await _loadAdhanSource(player, title: title);
    } catch (_) {
      // Safe fallback if asset or audio hardware is unavailable.
      return;
    }

    // When triggered from a notification tap, the iOS system notification sound
    // (adhan.caf) may still be playing. Wait for it to release the session.
    if (fromNotification) {
      final completer = Completer<void>();
      _clearanceCompleter = completer;
      _scheduledTimer = Timer(_notificationSoundClearance, () {
        _scheduledTimer = null;
        if (_clearanceCompleter == completer) {
          _clearanceCompleter = null;
        }
        if (!completer.isCompleted) {
          completer.complete();
        }
      });
      await completer.future;
      if (!_isAdhanActive) return; // Was cancelled during the wait.
    }

    // Re-activate session just before playback (the notification sound may have
    // deactivated it during the clearance delay).
    try {
      final session = await AudioSession.instance;
      await session.setActive(true);
    } catch (_) {}

    try {
      // Note: Do NOT await player.play() in just_audio because play()'s Future
      // only completes when the entire 2m13s track finishes or pauses.
      unawaited(player.play());

      // Start keep-alive heartbeat and interruption listener.
      _startKeepAlive(player);
      await _listenForInterruptions(player);
    } catch (_) {
      // Safe fallback if audio hardware is unavailable.
    }
  }

  /// Keeps the iOS background audio session alive at volume 0 during [delay]
  /// (so locking the device does not suspend the app), then seeks to 0:00 and
  /// plays the full 2m13s Adhan at full volume when [delay] elapses.
  Future<void> scheduleFullAdhan({
    required Duration delay,
    String title = 'Qandil — Adhan',
  }) async {
    if (delay <= Duration.zero) {
      await playFullAdhan(title: title);
      return;
    }

    _cancelTimers();
    isRadioActive = false;
    _isAdhanActive = true;
    final player = _ensurePlayer();

    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.music());
      await session.setActive(true);
    } catch (_) {}

    try {
      await player.stop();
      await player.setLoopMode(LoopMode.one);
      await player.setSpeed(1.0);
      await _loadAdhanSource(player, title: title);
      await player.setVolume(0.0);

      // Schedule the unmute + restart timer BEFORE calling play() because
      // just_audio's play() Future does not complete until playback ends.
      _scheduledTimer = Timer(delay, () async {
        _scheduledTimer = null;
        _keepAliveTimer?.cancel();
        _keepAliveTimer = null;
        if (!_isAdhanActive) return;
        try {
          final session = await AudioSession.instance;
          await session.setActive(true);
        } catch (_) {}
        try {
          await player.setLoopMode(LoopMode.off);
          await player.seek(Duration.zero);
          await player.setVolume(1.0);
          if (!player.playing) {
            unawaited(player.play());
          }
          if (!_isPlaying) {
            _isPlaying = true;
            _playingController.add(true);
          }
          // Start keep-alive + interruption listener for the actual playback phase.
          _startKeepAlive(player);
          await _listenForInterruptions(player);
        } catch (_) {}
      });

      // Keep-alive heartbeat during the countdown: if locking the iPhone screen
      // briefly pauses AVAudioSession, immediately resume muted playback so iOS
      // keeps the background audio session alive until _scheduledTimer fires.
      _keepAliveTimer = Timer.periodic(
        const Duration(milliseconds: 500),
        (_) {
          if (!_isAdhanActive || _scheduledTimer == null) {
            _keepAliveTimer?.cancel();
            _keepAliveTimer = null;
            return;
          }
          if (!player.playing) {
            unawaited(player.play());
          }
        },
      );

      unawaited(player.play());
    } catch (_) {}
  }

  Future<void> _loadAdhanSource(
    AudioPlayer player, {
    required String title,
  }) async {
    try {
      await player.setAudioSource(
        AudioSource.asset(
          assetPath,
          tag: MediaItem(
            id: 'qandil_adhan',
            album: 'Qandil',
            title: title,
            artist: 'Adhan',
          ),
        ),
      );
    } catch (_) {
      // Fallback if JustAudioBackground was not initialized.
      await player.setAsset(assetPath);
    }
  }

  /// Called by [QuranAudioPlayerService] before loading a Quran track so
  /// any scheduled/active Adhan cleanly yields the shared [AudioPlayer].
  Future<void> relinquishToQuran() async {
    _cancelTimers();
    _isAdhanActive = false;
    if (_isPlaying) {
      _isPlaying = false;
      _playingController.add(false);
    }
    try {
      await _player?.setLoopMode(LoopMode.off);
      await _player?.setVolume(1.0);
    } catch (_) {}
  }

  /// Stops any currently playing Adhan audio.
  Future<void> stop() async {
    _cancelTimers();
    final wasAdhan = _isAdhanActive;
    _isAdhanActive = false;
    if (_isPlaying) {
      _isPlaying = false;
      _playingController.add(false);
    }
    try {
      await _player?.setLoopMode(LoopMode.off);
      await _player?.setVolume(1.0);
      if (wasAdhan) {
        await _player?.stop();
      }
    } catch (_) {}
  }

  Future<void> dispose() async {
    _cancelTimers();
    _isAdhanActive = false;
    await _stateSub?.cancel();
    await _interruptionSub?.cancel();
    await _playingController.close();
    await _player?.dispose();
  }
}

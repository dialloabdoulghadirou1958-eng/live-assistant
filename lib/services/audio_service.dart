import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import 'live_audio_service.dart';
import 'platform_audio_route.dart';
import 'web_audio_helper.dart';

/// Production [LiveAudioService]: `record` microphone capture and a
/// single continuous SoLoud buffer-stream player.
///
/// - Input : 16-bit PCM, 16 000 Hz, mono (echo cancel, noise suppress,
///   auto gain, Android `voiceCommunication` + `modeInCommunication` +
///   loudspeaker/Bluetooth routing, iOS `defaultToSpeaker` + Bluetooth).
/// - Output: 16-bit PCM, 24 000 Hz, mono, fed into one buffer stream
///   (never one player per fragment) with low pre-buffer latency (220 ms)
///   and a bounded ring buffer (30 s, avoiding SoLoud's 100 MB default).
///
/// Playback operations (chunk append, flush, stop, dispose) are serialized
/// through [_playChain] and tagged with a [_playbackEpoch]. [flushPlayback]
/// and [stopPlayback] bump the epoch synchronously so queued chunks queued
/// just before a barge-in can never resurrect the interrupted response.
class AudioService implements LiveAudioService {
  /// Target pre-buffer before playback unpauses (SoLoud defaults to 2.0 s).
  /// 220 ms absorbs typical mobile Wi-Fi/4G jitter without stalling mid-word.
  static const double _bufferingTimeNeedsSeconds = 0.22;

  /// Upper bound for the continuous playback buffer (SoLoud defaults to 100 MB).
  static const Duration _maxBufferSizeDuration = Duration(seconds: 30);

  /// 100 ms of 16 kHz / 16-bit / mono PCM per platform-channel batch.
  static const int _micStreamBufferBytes = 3200;

  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;
  bool _permissionConfirmed = false;
  bool _speakerphoneOn = true;
  String? _lastMicPermissionError;

  AudioSource? _playbackSource;
  SoundHandle? _playbackHandle;
  Future<void>? _soloudInit;
  bool _soloudInitialized = false;
  Future<void> _playChain = Future<void>.value();
  int _pendingPlayOps = 0;
  int _playbackEpoch = 0;
  final Pcm16ByteAligner _pcmAligner = Pcm16ByteAligner();
  bool _disposed = false;

  final _micAmplitude = ValueNotifier<double>(0);
  final _outputAmplitude = ValueNotifier<double>(0);

  @override
  ValueListenable<double> get micAmplitude => _micAmplitude;

  @override
  ValueListenable<double> get outputAmplitude => _outputAmplitude;

  @override
  bool get isRecording => _micSub != null;

  @override
  bool get speakerphoneOn => _speakerphoneOn;

  @override
  String? get lastMicPermissionError => _lastMicPermissionError;

  // ---------------------------------------------------------------------
  // Audio session & routing
  // ---------------------------------------------------------------------

  @override
  Future<void> prepareForSession() async {
    if (_disposed) return;
    WebAudioHelper.preparePlayAndRecord();
    // Initialize SoLoud inside the user's tap gesture so mobile browsers
    // unlock Web Audio output at full volume and Android applies voice
    // communication AAudio attributes before mic capture starts.
    unawaited(
      _ensurePlaybackInitialized().catchError((Object e) {
        debugPrint('Playback pre-warm failed (${e.runtimeType})');
      }),
    );
    await PlatformAudioRoute.configureVoiceRoute(
      preferSpeaker: _speakerphoneOn,
    );
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    _speakerphoneOn = enabled;
    if (isRecording || _playbackHandle != null) {
      await PlatformAudioRoute.configureVoiceRoute(preferSpeaker: enabled);
    }
  }

  // ---------------------------------------------------------------------
  // Microphone
  // ---------------------------------------------------------------------

  @override
  Future<bool> ensureMicPermission() async {
    if (kIsWeb) {
      final status = await WebAudioHelper.requestMicPermission();
      _permissionConfirmed = status == WebMicPermissionStatus.granted;
      _lastMicPermissionError = _describeWebMicError(status);
      return _permissionConfirmed;
    }
    final recorder = _recorder ??= AudioRecorder();
    final granted = await recorder.hasPermission();
    _permissionConfirmed = granted;
    _lastMicPermissionError = granted
        ? null
        : 'Permission micro refusée. Activez-la dans les réglages.';
    return granted;
  }

  static String? _describeWebMicError(WebMicPermissionStatus status) =>
      switch (status) {
        WebMicPermissionStatus.granted => null,
        WebMicPermissionStatus.noDeviceFound =>
          'Aucun microphone détecté sur cet environnement. Branchez un micro ou passez en mode LiveKit (texte + audio).',
        WebMicPermissionStatus.deviceBusy =>
          'Microphone déjà utilisé par une autre application. Fermez-la puis réessayez.',
        WebMicPermissionStatus.unsupported =>
          'Navigateur incompatible ou contexte non sécurisé (HTTPS requis pour le micro).',
        WebMicPermissionStatus.deniedByPolicyOrUser =>
          WebAudioHelper.isEmbeddedInIframe
              ? 'Permission micro refusée par cet aperçu intégré. Ouvrez l’application dans un nouvel onglet ou autorisez le micro dans le navigateur.'
              : 'Permission micro refusée par le navigateur. Autorisez le microphone dans les réglages du site.',
      };

  @override
  Future<String?> startMic(
    void Function(Uint8List chunk) onChunk, {
    bool useVoiceProcessing = true,
  }) async {
    if (_disposed) return 'Service audio arrêté.';
    if (_micSub != null) return null; // already running
    final recorder = _recorder ??= AudioRecorder();
    try {
      WebAudioHelper.preparePlayAndRecord();
      if (kIsWeb) {
        if (!_permissionConfirmed) {
          final granted = await ensureMicPermission();
          if (!granted) {
            return _lastMicPermissionError ?? 'Permission micro refusée.';
          }
        }
      } else {
        final granted = await recorder.hasPermission(
          request: !_permissionConfirmed,
        );
        _permissionConfirmed = granted;
        if (!granted) {
          _lastMicPermissionError = 'Permission micro refusée.';
          return 'Permission micro refusée.';
        }
      }
      await PlatformAudioRoute.configureVoiceRoute(
        preferSpeaker: _speakerphoneOn,
      );
      final stream = await recorder.startStream(
        RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          streamBufferSize: _micStreamBufferBytes,
          autoGain: useVoiceProcessing,
          echoCancel: useVoiceProcessing,
          noiseSuppress: useVoiceProcessing,
          audioRouteChange: AudioRouteChangeMode.follow,
          androidConfig: AndroidRecordConfig(
            manageBluetooth: true,
            audioSource: AndroidAudioSource.voiceCommunication,
            audioManagerMode: AudioManagerMode.modeInCommunication,
            speakerphone: _speakerphoneOn,
          ),
          iosConfig: IosRecordConfig(
            categoryOptions: [
              if (_speakerphoneOn) IosAudioCategoryOption.defaultToSpeaker,
              IosAudioCategoryOption.allowBluetooth,
              IosAudioCategoryOption.allowBluetoothA2DP,
            ],
          ),
        ),
      );
      // Re-apply native route after AudioRecord starts so OEM HALs (e.g.
      // Samsung One UI) do not drop back to the handset earpiece, while still
      // yielding to Bluetooth/wired headsets when connected.
      await PlatformAudioRoute.configureVoiceRoute(
        preferSpeaker: _speakerphoneOn,
      );
      _micSub = stream.listen(
        (chunk) {
          if (_disposed) return;
          _setAmplitude(_micAmplitude, pcmAmplitude(chunk));
          try {
            onChunk(chunk);
          } catch (e) {
            debugPrint('Mic chunk forward failed (${e.runtimeType})');
          }
        },
        onError: (Object e) {
          debugPrint('Mic stream error (${e.runtimeType})');
        },
        onDone: () {
          // OS, browser, or Bluetooth disconnected the stream unexpectedly.
          _micSub = null;
          if (!_disposed) {
            _setAmplitude(_micAmplitude, 0);
          }
        },
      );
      return null;
    } catch (e) {
      _permissionConfirmed = false;
      debugPrint('Mic start failed (${e.runtimeType})');
      return 'Impossible de démarrer le microphone. Réessayez.';
    }
  }

  @override
  Future<void> stopMic() async {
    final sub = _micSub;
    _micSub = null;
    await sub?.cancel();
    try {
      await _recorder?.stop();
    } catch (_) {
      // Recorder already stopped (e.g. by the platform in background).
    }
    if (!_disposed) {
      _setAmplitude(_micAmplitude, 0);
    }
    if (_playbackHandle == null) {
      await PlatformAudioRoute.clearVoiceRoute();
      WebAudioHelper.resetAudioSession();
    }
  }

  // ---------------------------------------------------------------------
  // Playback (Gemini audio: PCM 16-bit, 24 kHz, mono)
  // ---------------------------------------------------------------------

  Future<void> _ensurePlaybackInitialized() {
    if (_soloudInitialized) return Future<void>.value();
    final isAndroidNative =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
    return _soloudInit ??= SoLoud.instance
        .init(
          lowLatency: !isAndroidNative,
          androidAAudioAttributes: isAndroidNative
              ? AndroidAAudioAttributes.voiceCommunication
              : AndroidAAudioAttributes.mediaMusic,
        )
        .then((_) {
          _soloudInitialized = true;
        })
        .catchError((Object error, StackTrace stackTrace) {
          _soloudInit = null;
          Error.throwWithStackTrace(error, stackTrace);
        });
  }

  Future<void> _enqueuePlayback(Future<void> Function() operation) {
    _pendingPlayOps++;
    final task = _playChain.then((_) => operation()).whenComplete(() {
      _pendingPlayOps--;
    });
    _playChain = task.catchError((Object e) {
      debugPrint('Playback operation failed (${e.runtimeType})');
    });
    return _playChain;
  }

  static void _setAmplitude(ValueNotifier<double> target, double next) {
    if (next == 0) {
      if (target.value != 0) target.value = 0;
      return;
    }
    if ((next - target.value).abs() >= 0.01) {
      target.value = next;
    }
  }

  void _appendChunkSync(Uint8List pcm) {
    final aligned = _pcmAligner.align(pcm);
    if (aligned.isEmpty) return;
    final source = _playbackSource!;
    SoLoud.instance.addAudioDataStream(source, aligned);
    _setAmplitude(_outputAmplitude, pcmAmplitude(aligned));
    // (Re)start playback only when our own voice handle is missing or ended,
    // avoiding interference with any unrelated SoLoud voices.
    final handle = _playbackHandle;
    final isPlaying =
        handle != null && SoLoud.instance.getIsValidVoiceHandle(handle);
    if (!isPlaying) {
      _playbackHandle = SoLoud.instance.play(source);
    }
  }

  @override
  Future<void> playPcmChunk(Uint8List pcm) {
    if (_disposed || pcm.isEmpty) return Future<void>.value();
    // Fast path: feed SoLoud synchronously once initialized and idle so rapid
    // PCM chunks do not accumulate extra microtask hops.
    if (_pendingPlayOps == 0 && _soloudInitialized && _playbackSource != null) {
      try {
        _appendChunkSync(pcm);
        return Future<void>.value();
      } catch (e) {
        debugPrint('Playback fast-path failed (${e.runtimeType}), recovering');
        // Fall through to queued recovery so the chunk is not silently lost.
      }
    }
    final epoch = _playbackEpoch;
    return _enqueuePlayback(() async {
      if (_disposed || epoch != _playbackEpoch) return;
      await _ensurePlaybackInitialized();
      if (_disposed || epoch != _playbackEpoch) return;
      _playbackSource ??= SoLoud.instance.setBufferStream(
        sampleRate: 24000,
        channels: Channels.mono,
        format: BufferType.s16le,
        bufferingType: BufferingType.released,
        bufferingTimeNeeds: _bufferingTimeNeedsSeconds,
        maxBufferSizeDuration: _maxBufferSizeDuration,
      );
      try {
        _appendChunkSync(pcm);
      } catch (_) {
        // Recreate buffer stream once if the underlying handle became stale.
        await _disposePlaybackSource();
        if (_disposed || epoch != _playbackEpoch) return;
        _playbackSource = SoLoud.instance.setBufferStream(
          sampleRate: 24000,
          channels: Channels.mono,
          format: BufferType.s16le,
          bufferingType: BufferingType.released,
          bufferingTimeNeeds: _bufferingTimeNeedsSeconds,
          maxBufferSizeDuration: _maxBufferSizeDuration,
        );
        _appendChunkSync(pcm);
      }
    });
  }

  @override
  Future<void> flushPlayback() {
    _playbackEpoch++;
    _pcmAligner.reset();
    if (!_disposed) {
      _setAmplitude(_outputAmplitude, 0);
    }
    return _enqueuePlayback(() async {
      final source = _playbackSource;
      if (source == null) return;
      try {
        SoLoud.instance.resetBufferStream(source);
      } catch (_) {
        // Some engines refuse a reset while buffering; dispose instead.
        await _disposePlaybackSource();
      }
    });
  }

  Future<void> _disposePlaybackSource() async {
    final handle = _playbackHandle;
    _playbackHandle = null;
    if (handle != null && _soloudInitialized) {
      try {
        if (SoLoud.instance.getIsValidVoiceHandle(handle)) {
          await SoLoud.instance.stop(handle);
        }
      } catch (_) {
        // Voice already stopped.
      }
    }
    final source = _playbackSource;
    if (source == null) return;
    _playbackSource = null;
    try {
      await SoLoud.instance.disposeSource(source);
    } catch (_) {
      // Already disposed or engine shutting down.
    }
  }

  @override
  Future<void> stopPlayback() {
    _playbackEpoch++;
    _pcmAligner.reset();
    if (!_disposed) {
      _setAmplitude(_outputAmplitude, 0);
    }
    return _enqueuePlayback(() async {
      await _disposePlaybackSource();
      if (!isRecording) {
        await PlatformAudioRoute.clearVoiceRoute();
        WebAudioHelper.resetAudioSession();
      }
    });
  }

  // ---------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _playbackEpoch++;
    await stopMic();
    await _enqueuePlayback(_disposePlaybackSource);
    await PlatformAudioRoute.clearVoiceRoute();
    WebAudioHelper.resetAudioSession();
    if (_soloudInitialized) {
      try {
        SoLoud.instance.deinit();
      } catch (_) {}
      _soloudInitialized = false;
      _soloudInit = null;
    }
    await _recorder?.dispose();
    _recorder = null;
    _micAmplitude.dispose();
    _outputAmplitude.dispose();
  }
}

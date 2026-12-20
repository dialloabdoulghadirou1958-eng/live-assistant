import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import 'live_audio_service.dart';

/// Production [LiveAudioService]: `record` microphone capture and a
/// single continuous SoLoud buffer-stream player.
///
/// - Input : 16-bit PCM, 16 000 Hz, mono (echo cancel + noise suppress
///   requested; applied by the platform when supported).
/// - Output: 16-bit PCM, 24 000 Hz, mono, fed into one buffer stream
///   (never one player per fragment).
///
/// Playback chunks are serialized through [_playChain] and tagged with a
/// [_playbackEpoch]. [flushPlayback] bumps the epoch, so chunks queued
/// just before a barge-in can never resurrect the interrupted response
/// by completing after the flush.
class AudioService implements LiveAudioService {
  AudioRecorder? _recorder;
  StreamSubscription<Uint8List>? _micSub;

  AudioSource? _playbackSource;
  Future<void>? _soloudInit;
  bool _soloudInitialized = false;
  Future<void> _playChain = Future<void>.value();
  int _playbackEpoch = 0;

  final _micAmplitude = ValueNotifier<double>(0);
  final _outputAmplitude = ValueNotifier<double>(0);

  @override
  ValueListenable<double> get micAmplitude => _micAmplitude;

  @override
  ValueListenable<double> get outputAmplitude => _outputAmplitude;

  @override
  bool get isRecording => _micSub != null;

  // ---------------------------------------------------------------------
  // Microphone
  // ---------------------------------------------------------------------

  @override
  Future<bool> ensureMicPermission() async {
    final recorder = _recorder ??= AudioRecorder();
    return recorder.hasPermission();
  }

  @override
  Future<String?> startMic(void Function(Uint8List chunk) onChunk) async {
    if (_micSub != null) return null; // already running
    final recorder = _recorder ??= AudioRecorder();
    try {
      if (!await recorder.hasPermission()) {
        return 'Permission micro refusée.';
      }
      final stream = await recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _micSub = stream.listen(
        (chunk) {
          _micAmplitude.value = pcmAmplitude(chunk);
          try {
            onChunk(chunk);
          } catch (e) {
            debugPrint('Mic chunk forward failed (${e.runtimeType})');
          }
        },
        onError: (Object e) {
          debugPrint('Mic stream error (${e.runtimeType})');
        },
      );
      return null;
    } catch (e) {
      debugPrint('Mic start failed (${e.runtimeType})');
      return 'Impossible de démarrer le microphone. Réessayez.';
    }
  }

  @override
  Future<void> stopMic() async {
    try {
      await _recorder?.stop();
    } catch (_) {
      // Recorder already stopped (e.g. by the platform in background).
    }
    await _micSub?.cancel();
    _micSub = null;
    _micAmplitude.value = 0;
  }

  // ---------------------------------------------------------------------
  // Playback (Gemini audio: PCM 16-bit, 24 kHz, mono)
  // ---------------------------------------------------------------------

  Future<void> _ensurePlaybackInitialized() {
    if (_soloudInitialized) return Future<void>.value();
    return _soloudInit ??= SoLoud.instance.init().then((_) {
      _soloudInitialized = true;
    });
  }

  @override
  Future<void> playPcmChunk(Uint8List pcm) {
    _outputAmplitude.value = pcmAmplitude(pcm);
    final epoch = _playbackEpoch;
    final task = _playChain.then((_) async {
      if (epoch != _playbackEpoch) return; // flushed/stopped meanwhile
      await _ensurePlaybackInitialized();
      if (epoch != _playbackEpoch) return;
      _playbackSource ??= SoLoud.instance.setBufferStream(
        sampleRate: 24000,
        channels: Channels.mono,
        format: BufferType.s16le,
        bufferingType: BufferingType.released,
      );
      final source = _playbackSource!;
      SoLoud.instance.addAudioDataStream(source, pcm);
      // (Re)start playback when the stream was idle so the voice starts
      // as soon as data arrives, without restarting per fragment.
      if (SoLoud.instance.getActiveVoiceCount() == 0) {
        SoLoud.instance.play(source);
      }
    });
    _playChain = task.catchError((Object e) {
      debugPrint('Playback chunk failed (${e.runtimeType})');
    });
    return _playChain;
  }

  @override
  Future<void> flushPlayback() async {
    _playbackEpoch++;
    _outputAmplitude.value = 0;
    final source = _playbackSource;
    if (source == null) return;
    try {
      SoLoud.instance.resetBufferStream(source);
    } catch (_) {
      // Some engines refuse a reset while buffering; dispose instead.
      await _disposePlaybackSource();
    }
  }

  Future<void> _disposePlaybackSource() async {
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
  Future<void> stopPlayback() async {
    _playbackEpoch++;
    _outputAmplitude.value = 0;
    await _disposePlaybackSource();
  }

  // ---------------------------------------------------------------------
  // Cleanup
  // ---------------------------------------------------------------------

  @override
  Future<void> dispose() async {
    await stopMic();
    await stopPlayback();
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

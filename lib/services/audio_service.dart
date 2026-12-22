import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';
import 'package:record/record.dart';

import 'live_audio_service.dart';
import 'pcm_frame_assembler.dart';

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
  static const int _micFrameBytes = 1280; // 40 ms at 16 kHz mono PCM16.
  final PcmFrameAssembler _micFrameAssembler =
      PcmFrameAssembler(frameBytes: _micFrameBytes);
  void Function(Uint8List chunk)? _onMicFrame;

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
          // Request finer streaming callbacks where the native recorder
          // supports them. PcmFrameAssembler below enforces exact 40 ms frames
          // independently of platform-specific callback chunk sizes.
          streamBufferSize: 1280,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _micFrameAssembler.reset();
      _onMicFrame = onChunk;
      _micSub = stream.listen(
        (chunk) {
          // Native recorder chunk boundaries are platform-dependent. Normalize
          // them to 40 ms without changing a single captured PCM sample.
          for (final frame in _micFrameAssembler.add(chunk)) {
            _forwardMicFrame(frame);
          }
        },
        onError: (Object e) {
          debugPrint('Mic stream error (${e.runtimeType})');
        },
      );
      return null;
    } catch (e) {
      _micFrameAssembler.reset();
      _onMicFrame = null;
      debugPrint('Mic start failed (${e.runtimeType})');
      return 'Impossible de démarrer le microphone. Réessayez.';
    }
  }

  void _forwardMicFrame(Uint8List frame) {
    _micAmplitude.value = pcmAmplitude(frame);
    final callback = _onMicFrame;
    if (callback == null) return;
    try {
      callback(frame);
    } catch (e) {
      debugPrint('Mic chunk forward failed (${e.runtimeType})');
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
    // Deliver the last captured bytes before the manager disconnects Gemini.
    // Padding is digital silence only; every captured sample stays bit-exact.
    final finalFrame = _micFrameAssembler.flush();
    if (finalFrame != null) _forwardMicFrame(finalFrame);
    _onMicFrame = null;
    _micAmplitude.value = 0;
  }

  // ---------------------------------------------------------------------
  // Playback (Gemini audio: PCM 16-bit, 24 kHz, mono)
  // ---------------------------------------------------------------------

  Future<void> _ensurePlaybackInitialized() async {
    if (_soloudInitialized) return;
    try {
      await (_soloudInit ??= SoLoud.instance.init().then((_) {
        _soloudInitialized = true;
      }));
    } catch (_) {
      // Allow a later session to retry engine initialization.
      _soloudInit = null;
      rethrow;
    }
  }

  @override
  Future<void> preparePlayback() async {
    await _ensurePlaybackInitialized();
    _playbackSource ??= SoLoud.instance.setBufferStream(
      maxBufferSizeDuration: const Duration(seconds: 3),
      sampleRate: 24000,
      channels: Channels.mono,
      format: BufferType.s16le,
      bufferingType: BufferingType.released,
      // 180 ms balances fast first playback with modest network-jitter tolerance.
      bufferingTimeNeeds: 0.18,
    );
  }

  @override
  Future<void> playPcmChunk(Uint8List pcm) {
    _outputAmplitude.value = pcmAmplitude(pcm);
    final epoch = _playbackEpoch;
    final task = _playChain.then((_) async {
      if (epoch != _playbackEpoch) return; // flushed/stopped meanwhile
      await preparePlayback();
      if (epoch != _playbackEpoch) return;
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

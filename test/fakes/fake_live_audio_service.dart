import 'package:flutter/foundation.dart';

import 'package:jumia/services/live_audio_service.dart';

/// Test double for [LiveAudioService]: records calls, never touches the
/// microphone, speakers, or any native plugin.
class FakeLiveAudioService implements LiveAudioService {
  bool permissionGranted = true;

  @override
  String? lastMicPermissionError;

  int flushCount = 0;
  int stopMicCalls = 0;
  int stopPlaybackCalls = 0;
  int playCalls = 0;
  int prepareCalls = 0;
  int setSpeakerphoneCalls = 0;
  bool micStarted = false;
  bool _speakerphoneOn = true;
  bool? lastUseVoiceProcessing;
  void Function(Uint8List chunk)? micCallback;
  final List<Uint8List> playedChunks = [];

  final _micAmplitude = ValueNotifier<double>(0);
  final _outputAmplitude = ValueNotifier<double>(0);

  @override
  ValueListenable<double> get micAmplitude => _micAmplitude;

  @override
  ValueListenable<double> get outputAmplitude => _outputAmplitude;

  @override
  bool get isRecording => micStarted;

  @override
  bool get speakerphoneOn => _speakerphoneOn;

  @override
  Future<void> prepareForSession() async {
    prepareCalls++;
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    _speakerphoneOn = enabled;
    setSpeakerphoneCalls++;
  }

  @override
  Future<bool> ensureMicPermission() async => permissionGranted;

  @override
  Future<String?> startMic(
    void Function(Uint8List chunk) onChunk, {
    bool useVoiceProcessing = true,
  }) async {
    if (!permissionGranted) return 'Permission micro refusée.';
    micStarted = true;
    lastUseVoiceProcessing = useVoiceProcessing;
    micCallback = onChunk;
    return null;
  }

  @override
  Future<void> stopMic() async {
    stopMicCalls++;
    micStarted = false;
    micCallback = null;
    _micAmplitude.value = 0;
  }

  @override
  Future<void> playPcmChunk(Uint8List pcm) async {
    playCalls++;
    playedChunks.add(pcm);
    _outputAmplitude.value = pcmAmplitude(pcm);
  }

  @override
  Future<void> flushPlayback() async {
    flushCount++;
    _outputAmplitude.value = 0;
  }

  @override
  Future<void> stopPlayback() async {
    stopPlaybackCalls++;
    _outputAmplitude.value = 0;
  }

  @override
  Future<void> dispose() async {
    _micAmplitude.dispose();
    _outputAmplitude.dispose();
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import 'gemini_connection_state.dart';
import 'gemini_webrtc_engine.dart';

/// Production [GeminiWebRtcEngine] backed by `flutter_webrtc` (`1.8.0`).
///
/// Implements the real native WebRTC pipeline required by Gemini Live
/// Interactions API (`v1beta`):
/// 1. `RTCPeerConnection` with Google STUN + optional TURN servers.
/// 2. Microphone capture (`getUserMedia`) with hardware AEC, NS, and AGC.
/// 3. Local audio RTP track attached via `addTrack` (sendrecv audio).
/// 4. Ordered `RTCDataChannel` named `"events"`.
/// 5. SDP offer creation + bounded ICE candidate gathering for non-trickle
///    HTTP signaling (`POST /v1beta/interactions/{id}:webrtc`).
/// 6. Remote SDP answer application (`setRemoteDescription`).
/// 7. Remote audio track attachment for native WebRTC playback + speakerphone
///    routing.
/// 8. Deterministic teardown of tracks, senders, DataChannel, and PC.
class FlutterWebRtcEngine implements GeminiWebRtcEngine {
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _eventsChannel;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  MediaStreamTrack? _localAudioTrack;
  bool _reportedFirstRemoteAudio = false;
  bool _closed = false;

  /// Label mandated by Gemini Live Interactions API WebRTC specification.
  static const String eventsChannelLabel = 'events';

  @override
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
  }) async {
    _closed = false;
    _reportedFirstRemoteAudio = false;
    callbacks.onConnectionPhase(WebRtcConnectionPhase.initializing);

    final configuration = <String, dynamic>{
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    };

    final pc = await createPeerConnection(configuration);
    _peerConnection = pc;

    final iceGatheringComplete = Completer<void>();

    pc.onIceGatheringState = (state) {
      if (_closed) return;
      if (state == RTCIceGatheringState.RTCIceGatheringStateComplete &&
          !iceGatheringComplete.isCompleted) {
        iceGatheringComplete.complete();
      }
    };

    pc.onIceConnectionState = (state) {
      if (_closed) return;
      callbacks.onIcePhase(_mapIceState(state));
    };

    pc.onConnectionState = (state) {
      if (_closed) return;
      callbacks.onConnectionPhase(_mapConnectionState(state));
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (_closed) return;
      if (event.track.kind == 'audio') {
        if (event.streams.isNotEmpty) {
          _remoteStream = event.streams.first;
        }
        event.track.enabled = true;
        callbacks.onRemoteAudioPhase(MediaTrackPhase.active);
        if (!_reportedFirstRemoteAudio) {
          _reportedFirstRemoteAudio = true;
          callbacks.onFirstRemoteAudio();
        }
      }
    };

    pc.onAddStream = (MediaStream stream) {
      if (_closed) return;
      if (stream.getAudioTracks().isNotEmpty) {
        _remoteStream = stream;
        callbacks.onRemoteAudioPhase(MediaTrackPhase.active);
        if (!_reportedFirstRemoteAudio) {
          _reportedFirstRemoteAudio = true;
          callbacks.onFirstRemoteAudio();
        }
      }
    };

    pc.onRemoveStream = (_) {
      if (_closed) return;
      callbacks.onRemoteAudioPhase(MediaTrackPhase.ended);
    };

    // Acquire microphone with native acoustic echo cancellation, noise
    // suppression, and automatic gain control.
    callbacks.onMicTrackPhase(MediaTrackPhase.requesting);
    try {
      final stream = await navigator.mediaDevices.getUserMedia(
        <String, dynamic>{
          'audio': <String, dynamic>{
            'echoCancellation': true,
            'noiseSuppression': true,
            'autoGainControl': true,
            'channelCount': 1,
          },
          'video': false,
        },
      );
      if (_closed) {
        await _disposeStream(stream);
        throw StateError('WebRTC engine closed during microphone acquisition.');
      }
      _localStream = stream;
      final tracks = stream.getAudioTracks();
      if (tracks.isEmpty) {
        callbacks.onMicTrackPhase(MediaTrackPhase.error);
        throw StateError('Aucune piste audio microphone disponible.');
      }
      _localAudioTrack = tracks.first;
      _localAudioTrack!.enabled = true;
      await pc.addTrack(_localAudioTrack!, stream);
      callbacks.onMicTrackPhase(MediaTrackPhase.active);
    } catch (e) {
      callbacks.onMicTrackPhase(MediaTrackPhase.error);
      rethrow;
    }

    // Create the ordered `"events"` DataChannel mandated by Gemini Live API.
    callbacks.onDataChannelPhase(DataChannelPhase.connecting);
    final dcInit = RTCDataChannelInit()..ordered = true;
    final channel = await pc.createDataChannel(eventsChannelLabel, dcInit);
    _eventsChannel = channel;

    channel.onDataChannelState = (state) {
      if (_closed) return;
      callbacks.onDataChannelPhase(_mapDataChannelState(state));
    };

    channel.onMessage = (RTCDataChannelMessage message) {
      if (_closed) return;
      if (!message.isBinary && message.text.isNotEmpty) {
        callbacks.onDataChannelMessage(message.text);
      }
    };

    // Create and set local SDP offer.
    callbacks.onConnectionPhase(WebRtcConnectionPhase.creatingOffer);
    final offer = await pc.createOffer(<String, dynamic>{
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 0,
    });
    await pc.setLocalDescription(offer);

    // Wait briefly for ICE candidates to be embedded in the offer because
    // `/v1beta/interactions/{id}:webrtc` uses single-shot HTTP SDP exchange.
    if (pc.iceGatheringState !=
            RTCIceGatheringState.RTCIceGatheringStateComplete &&
        !iceGatheringComplete.isCompleted) {
      await iceGatheringComplete.future.timeout(
        iceGatheringTimeout,
        onTimeout: () {},
      );
    }

    final localDescription = await pc.getLocalDescription();
    final sdp = localDescription?.sdp ?? offer.sdp;
    if (sdp == null || sdp.trim().isEmpty) {
      throw StateError('Offre SDP locale vide.');
    }
    return sdp;
  }

  @override
  Future<void> applyAnswer(String sdpAnswer) async {
    final pc = _peerConnection;
    if (_closed || pc == null) {
      throw StateError('RTCPeerConnection fermée.');
    }
    final answer = RTCSessionDescription(sdpAnswer, 'answer');
    await pc.setRemoteDescription(answer);
  }

  @override
  Future<void> sendEvent(String jsonPayload) async {
    final channel = _eventsChannel;
    if (_closed ||
        channel == null ||
        channel.state != RTCDataChannelState.RTCDataChannelOpen) {
      throw StateError('DataChannel "events" non ouvert.');
    }
    await channel.send(RTCDataChannelMessage(jsonPayload));
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    final track = _localAudioTrack;
    if (track != null) {
      track.enabled = enabled;
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    if (kIsWeb) return;
    try {
      await Helper.setSpeakerphoneOn(enabled);
    } catch (e) {
      debugPrint('Speakerphone toggle failed (${e.runtimeType})');
    }
  }

  @override
  Future<WebRtcMediaStats?> getMediaStats() async {
    final pc = _peerConnection;
    if (_closed || pc == null) return null;
    try {
      final reports = await pc.getStats();
      var bytesSent = 0;
      var bytesReceived = 0;
      int? packetsLost;
      double? maxJitterMs;

      for (final report in reports) {
        final values = report.values;
        final kind = values['kind'] ?? values['mediaType'];
        if (kind != 'audio') continue;

        if (report.type == 'outbound-rtp') {
          bytesSent += _asInt(values['bytesSent']);
        } else if (report.type == 'inbound-rtp') {
          bytesReceived += _asInt(values['bytesReceived']);
          final lost = values['packetsLost'];
          if (lost != null) {
            packetsLost = (packetsLost ?? 0) + _asInt(lost);
          }
          final jitterSec = _asDouble(values['jitter']);
          if (jitterSec != null) {
            final ms = jitterSec * 1000.0;
            if (maxJitterMs == null || ms > maxJitterMs) {
              maxJitterMs = ms;
            }
          }
        }
      }

      return WebRtcMediaStats(
        bytesSent: bytesSent,
        bytesReceived: bytesReceived,
        packetsLost: packetsLost,
        jitterMs: maxJitterMs,
      );
    } catch (e) {
      debugPrint('WebRTC getStats failed (${e.runtimeType})');
      return null;
    }
  }

  int _asInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.round();
    if (value is String) return int.tryParse(value) ?? 0;
    return 0;
  }

  double? _asDouble(Object? value) {
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    final channel = _eventsChannel;
    _eventsChannel = null;
    if (channel != null) {
      channel.onMessage = null;
      channel.onDataChannelState = null;
      try {
        await channel.close();
      } catch (_) {}
    }

    final localTrack = _localAudioTrack;
    _localAudioTrack = null;
    if (localTrack != null) {
      localTrack.enabled = false;
      try {
        await localTrack.stop();
      } catch (_) {}
    }

    final localStream = _localStream;
    _localStream = null;
    if (localStream != null) {
      await _disposeStream(localStream);
    }

    final remoteStream = _remoteStream;
    _remoteStream = null;
    if (remoteStream != null) {
      await _disposeStream(remoteStream);
    }

    final pc = _peerConnection;
    _peerConnection = null;
    if (pc != null) {
      pc.onIceGatheringState = null;
      pc.onIceConnectionState = null;
      pc.onConnectionState = null;
      pc.onTrack = null;
      pc.onAddStream = null;
      pc.onRemoveStream = null;
      try {
        await pc.close();
      } catch (_) {}
      try {
        await pc.dispose();
      } catch (_) {}
    }
  }

  Future<void> _disposeStream(MediaStream stream) async {
    for (final track in stream.getTracks()) {
      try {
        await track.stop();
      } catch (_) {}
    }
    try {
      await stream.dispose();
    } catch (_) {}
  }

  IcePhase _mapIceState(RTCIceConnectionState state) => switch (state) {
    RTCIceConnectionState.RTCIceConnectionStateNew => IcePhase.newState,
    RTCIceConnectionState.RTCIceConnectionStateChecking => IcePhase.checking,
    RTCIceConnectionState.RTCIceConnectionStateConnected => IcePhase.connected,
    RTCIceConnectionState.RTCIceConnectionStateCompleted => IcePhase.completed,
    RTCIceConnectionState.RTCIceConnectionStateDisconnected =>
      IcePhase.disconnected,
    RTCIceConnectionState.RTCIceConnectionStateFailed => IcePhase.failed,
    RTCIceConnectionState.RTCIceConnectionStateClosed => IcePhase.closed,
    _ => IcePhase.idle,
  };

  WebRtcConnectionPhase _mapConnectionState(RTCPeerConnectionState state) =>
      switch (state) {
        RTCPeerConnectionState.RTCPeerConnectionStateNew =>
          WebRtcConnectionPhase.connecting,
        RTCPeerConnectionState.RTCPeerConnectionStateConnecting =>
          WebRtcConnectionPhase.connecting,
        RTCPeerConnectionState.RTCPeerConnectionStateConnected =>
          WebRtcConnectionPhase.connected,
        RTCPeerConnectionState.RTCPeerConnectionStateDisconnected =>
          WebRtcConnectionPhase.reconnecting,
        RTCPeerConnectionState.RTCPeerConnectionStateFailed =>
          WebRtcConnectionPhase.failed,
        RTCPeerConnectionState.RTCPeerConnectionStateClosed =>
          WebRtcConnectionPhase.closed,
      };

  DataChannelPhase _mapDataChannelState(RTCDataChannelState state) =>
      switch (state) {
        RTCDataChannelState.RTCDataChannelConnecting =>
          DataChannelPhase.connecting,
        RTCDataChannelState.RTCDataChannelOpen => DataChannelPhase.open,
        RTCDataChannelState.RTCDataChannelClosing => DataChannelPhase.closing,
        RTCDataChannelState.RTCDataChannelClosed => DataChannelPhase.closed,
      };
}

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';

import '../network_profile.dart';
import '../platform_audio_route.dart';
import '../web_audio_helper.dart';
import 'gemini_connection_state.dart';
import 'gemini_webrtc_engine.dart';
import 'sdp_opus_optimizer.dart';

/// Production [GeminiWebRtcEngine] backed by `flutter_webrtc` (`1.8.0`).
///
/// Implements the real native WebRTC pipeline required by Gemini Live
/// Interactions API (`v1beta`):
/// 1. Configures Android `AudioSwitchManager` + iOS `AVAudioSession` BEFORE
///    acquiring the mic so audio defaults to hands-free loudspeaker (or a
///    connected Bluetooth/wired headset) instead of the quiet earpiece.
/// 2. `RTCPeerConnection` with Google STUN + optional TURN servers.
/// 3. Microphone capture (`getUserMedia`) with hardware AEC, NS, and AGC.
/// 4. Local audio RTP track attached via `addTrack` (sendrecv audio).
/// 5. Ordered `RTCDataChannel` named `"events"`.
/// 6. SDP offer creation + bounded ICE candidate gathering for non-trickle
///    HTTP signaling (`POST /v1beta/interactions/{id}:webrtc`).
/// 7. Remote SDP answer application (`setRemoteDescription`).
/// 8. Remote audio track attachment for native/web playback + speakerphone
///    routing.
/// 9. Deterministic teardown of tracks, senders, DataChannel, and PC.
class FlutterWebRtcEngine implements GeminiWebRtcEngine {
  RTCPeerConnection? _peerConnection;
  RTCDataChannel? _eventsChannel;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  MediaStreamTrack? _localAudioTrack;
  RTCVideoRenderer? _remoteAudioRenderer;
  SdpAudioCodecInfo? _negotiatedCodecFromSdp;
  bool _reportedFirstRemoteAudio = false;
  bool _preferSpeaker = true;
  bool _closed = false;

  /// Label mandated by Gemini Live Interactions API WebRTC specification.
  static const String eventsChannelLabel = 'events';

  @override
  Future<String> prepareOffer({
    required List<Map<String, dynamic>> iceServers,
    required GeminiWebRtcEngineCallbacks callbacks,
    Duration iceGatheringTimeout = const Duration(seconds: 4),
    bool preferSpeaker = true,
    OpusTuningConfig? opusConfig,
  }) async {
    _closed = false;
    _negotiatedCodecFromSdp = null;
    _reportedFirstRemoteAudio = false;
    _preferSpeaker = preferSpeaker;
    callbacks.onConnectionPhase(WebRtcConnectionPhase.initializing);

    await _configurePreSessionAudio(preferSpeaker: preferSpeaker);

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

    if (kIsWeb) {
      final renderer = RTCVideoRenderer();
      await renderer.initialize();
      if (_closed) {
        await renderer.dispose();
        throw StateError('WebRTC engine closed during renderer init.');
      }
      renderer.muted = false;
      _remoteAudioRenderer = renderer;
    }

    pc.onTrack = (RTCTrackEvent event) {
      if (_closed) return;
      if (event.track.kind == 'audio') {
        event.track.enabled = true;
        unawaited(
          _attachRemoteAudio(
            stream: event.streams.isNotEmpty ? event.streams.first : null,
            track: event.track,
            callbacks: callbacks,
          ),
        );
      }
    };

    pc.onAddStream = (MediaStream stream) {
      if (_closed) return;
      if (stream.getAudioTracks().isNotEmpty) {
        unawaited(
          _attachRemoteAudio(
            stream: stream,
            track: stream.getAudioTracks().first,
            callbacks: callbacks,
          ),
        );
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
      // AudioSwitchManager starts inside getUserMedia on Android; enforce our
      // preferred output route immediately before SDP exchange.
      await setSpeakerphoneOn(_preferSpeaker);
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

    // Create and set local SDP offer. Tune Opus parameters strictly once
    // before setLocalDescription (only when Opus is actually offered).
    callbacks.onConnectionPhase(WebRtcConnectionPhase.creatingOffer);
    final rawOffer = await pc.createOffer(<String, dynamic>{
      'offerToReceiveAudio': 1,
      'offerToReceiveVideo': 0,
    });
    final offerSdp = rawOffer.sdp;
    RTCSessionDescription offerToSet = rawOffer;
    if (opusConfig != null && offerSdp != null && offerSdp.isNotEmpty) {
      final optimized = optimizeAudioSdp(offerSdp, opusConfig);
      if (optimized.opusFound) {
        offerToSet = RTCSessionDescription(optimized.sdp, rawOffer.type);
      }
    }
    await pc.setLocalDescription(offerToSet);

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
    final sdp = localDescription?.sdp ?? offerToSet.sdp;
    if (sdp == null || sdp.trim().isEmpty) {
      throw StateError('Offre SDP locale vide.');
    }
    return sdp;
  }

  Future<void> _configurePreSessionAudio({required bool preferSpeaker}) async {
    if (kIsWeb) {
      WebAudioHelper.preparePlayAndRecord();
      return;
    }
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        await Helper.setAndroidAudioConfiguration(
          AndroidAudioConfiguration(
            manageAudioFocus: true,
            androidAudioMode: AndroidAudioMode.inCommunication,
            androidAudioFocusMode: AndroidAudioFocusMode.gain,
            androidAudioStreamType: AndroidAudioStreamType.voiceCall,
            androidAudioAttributesUsageType:
                AndroidAudioAttributesUsageType.voiceCommunication,
            androidAudioAttributesContentType:
                AndroidAudioAttributesContentType.speech,
            forceHandleAudioRouting: true,
          ),
        );
      } else if (defaultTargetPlatform == TargetPlatform.iOS) {
        await Helper.setAppleAudioConfiguration(
          AppleAudioConfiguration(
            appleAudioCategory: AppleAudioCategory.playAndRecord,
            appleAudioCategoryOptions: {
              if (preferSpeaker) AppleAudioCategoryOption.defaultToSpeaker,
              AppleAudioCategoryOption.allowBluetooth,
              AppleAudioCategoryOption.allowBluetoothA2DP,
              AppleAudioCategoryOption.allowAirPlay,
            },
            appleAudioMode: preferSpeaker
                ? AppleAudioMode.videoChat
                : AppleAudioMode.voiceChat,
          ),
        );
      }
      if (defaultTargetPlatform != TargetPlatform.android) {
        await PlatformAudioRoute.configureVoiceRoute(
          preferSpeaker: preferSpeaker,
          requestFocus: false,
        );
      }
    } catch (e) {
      debugPrint('WebRTC pre-session audio config failed (${e.runtimeType})');
    }
  }

  @override
  Future<void> applyAnswer(String sdpAnswer) async {
    final pc = _peerConnection;
    if (_closed || pc == null) {
      throw StateError('RTCPeerConnection fermée.');
    }
    _negotiatedCodecFromSdp = extractPreferredAudioCodec(sdpAnswer);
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
  Future<bool> setMaxAudioBitrate(int maxBitrateBps) async {
    final pc = _peerConnection;
    if (_closed || pc == null || maxBitrateBps <= 0) return false;
    try {
      final senders = await pc.getSenders();
      for (final sender in senders) {
        if (sender.track?.kind != 'audio') continue;
        final params = sender.parameters;
        final encodings = params.encodings;
        if (encodings == null || encodings.isEmpty) {
          params.encodings = [
            RTCRtpEncoding(active: true, maxBitrate: maxBitrateBps),
          ];
        } else {
          for (final encoding in encodings) {
            encoding.maxBitrate = maxBitrateBps;
          }
        }
        return await sender.setParameters(params);
      }
      return false;
    } catch (e) {
      debugPrint('WebRTC setMaxAudioBitrate failed (${e.runtimeType})');
      return false;
    }
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    _preferSpeaker = enabled;
    if (kIsWeb) return;
    try {
      if (enabled) {
        await Helper.setSpeakerphoneOnButPreferBluetooth();
      } else {
        await Helper.setSpeakerphoneOn(false);
      }
      await PlatformAudioRoute.configureVoiceRoute(
        preferSpeaker: enabled,
        requestFocus: false,
      );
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
      int? packetsSent;
      int? packetsReceived;
      int? packetsLost;
      int? retransmittedPacketsSent;
      double? maxJitterMs;
      double? roundTripTimeMs;
      int? targetBitrateBps;
      String? activeCodecId;
      final codecsById = <String, Map<dynamic, dynamic>>{};

      for (final report in reports) {
        final values = report.values;
        if (report.type == 'codec') {
          codecsById[report.id] = values;
          continue;
        }
        if (report.type == 'candidate-pair') {
          final state = values['state']?.toString();
          final nominated = values['nominated'] == true;
          if (state == 'succeeded' || nominated) {
            final rttSec = _asDouble(values['currentRoundTripTime']);
            if (rttSec != null && rttSec >= 0) {
              roundTripTimeMs = rttSec * 1000.0;
            }
          }
          continue;
        }
        final kind = values['kind'] ?? values['mediaType'];
        if (kind != 'audio') continue;

        if (report.type == 'outbound-rtp') {
          bytesSent += _asInt(values['bytesSent']);
          if (values['packetsSent'] != null) {
            packetsSent = (packetsSent ?? 0) + _asInt(values['packetsSent']);
          }
          if (values['retransmittedPacketsSent'] != null) {
            retransmittedPacketsSent =
                (retransmittedPacketsSent ?? 0) +
                _asInt(values['retransmittedPacketsSent']);
          }
          final target = _asDouble(values['targetBitrate']);
          if (target != null && target > 0) {
            targetBitrateBps = target.round();
          }
          final codecId = values['codecId']?.toString();
          if (codecId != null && codecId.isNotEmpty) {
            activeCodecId = codecId;
          }
        } else if (report.type == 'inbound-rtp') {
          bytesReceived += _asInt(values['bytesReceived']);
          if (values['packetsReceived'] != null) {
            packetsReceived =
                (packetsReceived ?? 0) + _asInt(values['packetsReceived']);
          }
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
          if (activeCodecId == null) {
            final codecId = values['codecId']?.toString();
            if (codecId != null && codecId.isNotEmpty) {
              activeCodecId = codecId;
            }
          }
        } else if (report.type == 'remote-inbound-rtp' &&
            roundTripTimeMs == null) {
          final rttSec = _asDouble(values['roundTripTime']);
          if (rttSec != null && rttSec >= 0) {
            roundTripTimeMs = rttSec * 1000.0;
          }
        }
      }

      final codecMap = activeCodecId == null ? null : codecsById[activeCodecId];
      final sdpCodec = _negotiatedCodecFromSdp;
      final codecMimeType =
          codecMap?['mimeType']?.toString() ??
          (sdpCodec == null ? null : 'audio/${sdpCodec.codecName}');
      final codecClockRate = codecMap?['clockRate'] != null
          ? _asInt(codecMap!['clockRate'])
          : sdpCodec?.clockRate;
      final codecChannels = codecMap?['channels'] != null
          ? _asInt(codecMap!['channels'])
          : sdpCodec?.channels;
      final codecFmtp =
          codecMap?['sdpFmtpLine']?.toString() ?? sdpCodec?.fmtp;

      return WebRtcMediaStats(
        bytesSent: bytesSent,
        bytesReceived: bytesReceived,
        packetsSent: packetsSent,
        packetsReceived: packetsReceived,
        packetsLost: packetsLost,
        retransmittedPacketsSent: retransmittedPacketsSent,
        jitterMs: maxJitterMs,
        roundTripTimeMs: roundTripTimeMs,
        codecMimeType: codecMimeType,
        codecClockRate: codecClockRate,
        codecChannels: codecChannels,
        codecSdpFmtpLine: codecFmtp,
        targetBitrateBps: targetBitrateBps,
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
    final renderer = _remoteAudioRenderer;
    _remoteAudioRenderer = null;
    if (renderer != null) {
      try {
        renderer.srcObject = null;
      } catch (_) {}
      try {
        await renderer.dispose();
      } catch (_) {}
    }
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

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await Helper.clearAndroidCommunicationDevice();
      } catch (_) {}
    }
    await PlatformAudioRoute.clearVoiceRoute();
    WebAudioHelper.resetAudioSession();
  }

  Future<void> _attachRemoteAudio({
    required MediaStream? stream,
    required MediaStreamTrack track,
    required GeminiWebRtcEngineCallbacks callbacks,
  }) async {
    if (_closed) return;
    var target = stream;
    if (target == null) {
      target = await createLocalMediaStream('remote-audio');
      await target.addTrack(track);
      if (_closed) {
        await _disposeStream(target);
        return;
      }
    }
    _remoteStream = target;
    // On Flutter Web, `flutter_webrtc` creates/plays the hidden `<audio>` DOM
    // element when a MediaStream is bound to `RTCVideoRenderer.srcObject`.
    final renderer = _remoteAudioRenderer;
    if (kIsWeb && renderer != null) {
      renderer.muted = false;
      renderer.srcObject = target;
      unawaited(renderer.setVolume(1.0));
    }
    // Re-enforce speakerphone/Bluetooth routing as soon as remote audio starts
    // (AudioSwitchManager / AVAudioSession re-activates inside onTrack).
    await setSpeakerphoneOn(_preferSpeaker);
    callbacks.onRemoteAudioPhase(MediaTrackPhase.active);
    if (!_reportedFirstRemoteAudio) {
      _reportedFirstRemoteAudio = true;
      callbacks.onFirstRemoteAudio();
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

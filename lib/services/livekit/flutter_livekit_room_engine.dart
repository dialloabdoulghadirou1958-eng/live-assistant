import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:livekit_client/livekit_client.dart' as lk;

import '../network_profile.dart';
import '../platform_audio_route.dart';
import '../webrtc/gemini_connection_state.dart';
import 'livekit_room_engine.dart';

/// Production [LiveKitRoomEngine] backed by official `livekit_client` (`2.16.0`).
///
/// Audio isolation guarantees:
/// - Does NOT open `record` (`AudioRecorder`) or `SoLoud`: LiveKit WebRTC/Opus
///   owns both microphone capture (`AudioCaptureOptions`) and remote audio
///   track playout (`RemoteAudioTrack`).
/// - Does NOT send raw PCM over WebSocket.
/// - Queries actual `AudioSenderStats` / `AudioReceiverStats` to observe codec,
///   RTP bytes sent/received, jitter, RTT, and packet loss.
class FlutterLiveKitRoomEngine implements LiveKitRoomEngine {
  FlutterLiveKitRoomEngine({
    Future<void> Function(bool speaker)? onConfigureAndroidVoiceRoute,
    Future<void> Function()? onClearAndroidVoiceRoute,
  }) : _configureVoiceRoute =
           onConfigureAndroidVoiceRoute ?? _defaultConfigureVoiceRoute,
       _clearVoiceRoute =
           onClearAndroidVoiceRoute ?? PlatformAudioRoute.clearVoiceRoute;

  final Future<void> Function(bool speaker) _configureVoiceRoute;
  final Future<void> Function() _clearVoiceRoute;

  static Future<void> _defaultConfigureVoiceRoute(bool speaker) =>
      PlatformAudioRoute.configureVoiceRoute(
        preferSpeaker: speaker,
        requestFocus: false,
      );

  final _events = StreamController<LiveKitEngineEvent>.broadcast();
  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _roomListener;
  static const String _agentStateAttrKey = 'lk.agent.state';

  bool _transcriptionRegistered = false;
  bool _agentErrorRegistered = false;
  bool _disconnecting = false;
  bool _disposed = false;

  int? _prevBytesSent;
  DateTime? _prevSentAt;
  int? _prevBytesReceived;
  DateTime? _prevReceivedAt;

  @override
  Stream<LiveKitEngineEvent> get events => _events.stream;

  void _emit(LiveKitEngineEvent event) {
    if (!_disposed && !_events.isClosed) {
      _events.add(event);
    }
  }

  lk.CachingTokenSource? _cachedTokenSource;
  String? _cachedTokenServerId;

  @override
  Future<LiveKitTokenResult> fetchToken(
    LiveKitSessionConnectRequest request,
  ) async {
    final devServerId = request.devTokenServerId.trim();
    if (devServerId.isEmpty) {
      throw StateError(
        'ID du LiveKit Development Token Server manquant. Renseignez-le dans les paramètres.',
      );
    }

    final agentMetadata = jsonEncode(request.toAgentMetadataJson());
    final deployment = request.agentDeployment?.trim();
    final tokenOptions = lk.TokenRequestOptions(
      roomName: request.roomName,
      participantIdentity: request.participantIdentity,
      participantName: request.participantName,
      agentName: request.agentName,
      agentMetadata: agentMetadata,
      // Leave null/empty to target LiveKit Cloud's existing production deployment.
      agentDeployment: (deployment == null || deployment.isEmpty)
          ? null
          : deployment,
    );

    if (_cachedTokenSource == null || _cachedTokenServerId != devServerId) {
      _cachedTokenServerId = devServerId;
      _cachedTokenSource = lk.DevelopmentTokenSource(id: devServerId).cached();
    }

    final lk.TokenSourceResponse response;
    try {
      response = await _cachedTokenSource!.fetch(tokenOptions);
    } on lk.TokenSourceHttpException catch (e) {
      await _cachedTokenSource?.invalidate();
      throw StateError(_describeTokenHttpError(e.statusCode));
    }

    if (!response.hasValidToken()) {
      await _cachedTokenSource?.invalidate();
      throw StateError(
        'Jeton LiveKit reçu invalide ou expiré. Vérifiez le Token Server ID.',
      );
    }

    return LiveKitTokenResult(
      serverUrl: response.serverUrl,
      participantToken: response.participantToken,
      roomName: response.roomName,
      participantName: response.participantName,
    );
  }

  static String _describeTokenHttpError(int statusCode) {
    if (statusCode == 400) {
      return 'Requête de jeton refusée par LiveKit Cloud (HTTP 400). Vérifiez les paramètres de session.';
    }
    if (statusCode == 401 || statusCode == 403) {
      return 'Token Server ID refusé par LiveKit Cloud (HTTP $statusCode). Vérifiez que le Development Token Server est activé.';
    }
    if (statusCode == 404) {
      return 'Development Token Server introuvable sur LiveKit Cloud (HTTP 404). Vérifiez le Token Server ID.';
    }
    if (statusCode == 429) {
      return 'Limite de requêtes du Development Token Server atteinte (HTTP 429). Réessayez dans quelques instants.';
    }
    if (statusCode >= 500) {
      return 'Development Token Server LiveKit temporairement indisponible (HTTP $statusCode).';
    }
    return 'Échec de récupération du jeton LiveKit (HTTP $statusCode).';
  }

  @override
  Future<void> connect({
    required LiveKitTokenResult token,
    required LiveKitSessionConnectRequest request,
  }) async {
    await disconnect();
    if (_disposed) return;

    final opus = request.dataProfile.opusConfig;
    final roomOptions = lk.RoomOptions(
      adaptiveStream: false,
      dynacast: false,
      stopLocalTrackOnUnpublish: true,
      defaultAudioCaptureOptions: lk.AudioCaptureOptions(
        echoCancellation: request.useVoiceProcessing,
        noiseSuppression: request.useVoiceProcessing,
        autoGainControl: request.useVoiceProcessing,
        stopAudioCaptureOnMute: false,
      ),
      defaultAudioPublishOptions: lk.AudioPublishOptions(
        dtx: opus.useDtx,
        red: true,
        encoding: lk.AudioEncoding(maxBitrate: opus.maxAverageBitrateBps),
      ),
      defaultAudioOutputOptions: lk.AudioOutputOptions(
        speakerOn: request.speakerphoneEnabled,
      ),
    );

    final room = lk.Room(roomOptions: roomOptions);
    _room = room;
    _prevBytesSent = null;
    _prevSentAt = null;
    _prevBytesReceived = null;
    _prevReceivedAt = null;

    _attachListeners(room);
    _registerTextStreams(room);

    await lk.AudioManager.instance.setSpeakerOutputPreferred(
      request.speakerphoneEnabled,
    );

    await room.connect(
      token.serverUrl,
      token.participantToken,
      connectOptions: const lk.ConnectOptions(autoSubscribe: true),
      fastConnectOptions: lk.FastConnectOptions(
        microphone: lk.TrackOption(enabled: request.enableMicrophone),
      ),
    );

    if (_disposed || _room != room) {
      await _cleanupRoom(room);
      return;
    }

    // Ensure local microphone publication completes if fastConnect deferred it.
    if (request.enableMicrophone &&
        room.localParticipant?.isMicrophoneEnabled() != true) {
      await room.localParticipant?.setMicrophoneEnabled(true);
    }

    await _configureVoiceRoute(request.speakerphoneEnabled);
    _emit(const LiveKitRoomConnected());

    if (request.enableMicrophone &&
        (room.localParticipant?.audioTrackPublications.isNotEmpty ?? false)) {
      _emit(const LiveKitMicPublished());
    }
    _emitInitialAgentState(room);
  }

  void _attachListeners(lk.Room room) {
    final listener = room.createListener();
    _roomListener = listener;

    listener.listen((event) {
      if (_disposed || _room != room) return;

      if (event is lk.RoomConnectedEvent) {
        _emit(const LiveKitRoomConnected());
      } else if (event is lk.RoomReconnectingEvent) {
        _emit(const LiveKitRoomReconnecting());
      } else if (event is lk.RoomAttemptReconnectEvent) {
        _emit(
          LiveKitRoomReconnecting(
            attempt: event.attempt,
            maxAttempts: event.maxAttemptsRetry,
          ),
        );
      } else if (event is lk.RoomReconnectedEvent) {
        _emit(const LiveKitRoomReconnected());
      } else if (event is lk.RoomDisconnectedEvent) {
        final reason = event.reason;
        final permanent =
            reason == lk.DisconnectReason.joinFailure ||
            reason == lk.DisconnectReason.duplicateIdentity ||
            reason == lk.DisconnectReason.participantRemoved ||
            reason == lk.DisconnectReason.roomDeleted ||
            reason == lk.DisconnectReason.reconnectAttemptsExceeded;
        _emit(
          LiveKitRoomDisconnected(
            reason: reason?.name,
            isPermanent: permanent,
          ),
        );
      } else if (event is lk.LocalTrackPublishedEvent) {
        if (event.publication.kind == lk.TrackType.AUDIO) {
          _emit(const LiveKitMicPublished());
        }
      } else if (event is lk.TrackSubscribedEvent) {
        if (event.track is lk.RemoteAudioTrack) {
          _emit(const LiveKitRemoteAudioSubscribed());
        }
      } else if (event is lk.TrackUnsubscribedEvent) {
        if (event.track is lk.RemoteAudioTrack) {
          _emit(const LiveKitRemoteAudioUnsubscribed());
        }
      } else if (event is lk.ParticipantAttributesChanged) {
        if (event.participant is lk.RemoteParticipant) {
          final rawState = event.attributes[_agentStateAttrKey];
          final parsed = _parseAgentState(rawState);
          if (parsed != null) {
            _emit(LiveKitAgentStateChanged(parsed));
          }
        }
      } else if (event is lk.ActiveSpeakersChangedEvent) {
        final userSpeaking = event.speakers.any(
          (p) => p == room.localParticipant,
        );
        final agentSpeaking = event.speakers.any(
          (p) => p is lk.RemoteParticipant,
        );
        _emit(LiveKitSpeakingUpdated(isUser: true, speaking: userSpeaking));
        _emit(LiveKitSpeakingUpdated(isUser: false, speaking: agentSpeaking));
      }
    });
  }

  void _emitInitialAgentState(lk.Room room) {
    final agent = room.agentParticipants.firstOrNull;
    if (agent == null) return;
    final rawState = agent.attributes[_agentStateAttrKey];
    final parsed = _parseAgentState(rawState);
    if (parsed != null) {
      _emit(LiveKitAgentStateChanged(parsed));
    }
    for (final pub in agent.audioTrackPublications) {
      if (pub.subscribed && pub.track is lk.RemoteAudioTrack) {
        _emit(const LiveKitRemoteAudioSubscribed());
        break;
      }
    }
  }

  static LiveKitAgentState? _parseAgentState(String? raw) => switch (raw) {
    'idle' => LiveKitAgentState.idle,
    'initializing' => LiveKitAgentState.initializing,
    'listening' => LiveKitAgentState.listening,
    'thinking' => LiveKitAgentState.thinking,
    'speaking' => LiveKitAgentState.speaking,
    _ => null,
  };

  void _registerTextStreams(lk.Room room) {
    if (!_transcriptionRegistered) {
      try {
        room.registerTextStreamHandler('lk.transcription', (
          lk.TextStreamReader reader,
          String participantIdentity,
        ) {
          final localIdentity = room.localParticipant?.identity;
          final isUser =
              localIdentity != null && participantIdentity == localIdentity;
          final attrs = reader.info?.attributes ?? const <String, String>{};
          final segmentId =
              attrs['lk.segment_id'] ??
              reader.info?.id ??
              DateTime.now().microsecondsSinceEpoch.toString();
          final isFinalRaw = (attrs['lk.transcription_final'] ?? '')
              .toLowerCase();
          final isFinal = isFinalRaw == 'true' || isFinalRaw == '1';
          var acc = '';
          reader.listen(
            (chunk) {
              if (chunk.content.isEmpty) return;
              final piece = utf8.decode(chunk.content, allowMalformed: true);
              if (piece.isEmpty) return;
              if (isUser) {
                // LiveKit user STT resends full text per update.
                acc = piece;
                _emit(
                  LiveKitTranscriptChunk(
                    segmentId: segmentId,
                    isUser: true,
                    text: acc,
                    isFinal: isFinal,
                    isIncrementalAppend: false,
                  ),
                );
              } else {
                // Agent transcript chunks append incrementally.
                acc += piece;
                _emit(
                  LiveKitTranscriptChunk(
                    segmentId: segmentId,
                    isUser: false,
                    text: piece,
                    isFinal: isFinal,
                    isIncrementalAppend: true,
                  ),
                );
              }
            },
            onError: (Object err) {
              debugPrint('LiveKit transcription stream error (${err.runtimeType})');
            },
            cancelOnError: true,
          );
        });
        _transcriptionRegistered = true;
      } catch (e) {
        debugPrint('LiveKit transcription handler skip (${e.runtimeType})');
      }
    }

    if (!_agentErrorRegistered) {
      try {
        room.registerTextStreamHandler('lk.agent.error', (
          lk.TextStreamReader reader,
          String _,
        ) {
          final buf = StringBuffer();
          reader.listen(
            (chunk) {
              if (chunk.content.isNotEmpty) {
                buf.write(utf8.decode(chunk.content, allowMalformed: true));
              }
            },
            onDone: () {
              final raw = buf.toString().trim();
              if (raw.isEmpty) return;
              try {
                final decoded = jsonDecode(raw);
                if (decoded is Map<String, dynamic>) {
                  _emit(
                    LiveKitAgentErrorReceived(
                      code: (decoded['code'] ?? 'AGENT_ERROR').toString(),
                      message: sanitizeSensitiveMessage(
                        (decoded['message'] ?? 'Erreur agent LiveKit.')
                            .toString(),
                      ),
                    ),
                  );
                  return;
                }
              } catch (_) {
                // Plain text fallback.
              }
              _emit(
                LiveKitAgentErrorReceived(
                  code: 'AGENT_ERROR',
                  message: sanitizeSensitiveMessage(raw),
                ),
              );
            },
            cancelOnError: true,
          );
        });
        _agentErrorRegistered = true;
      } catch (e) {
        debugPrint('LiveKit agent error handler skip (${e.runtimeType})');
      }
    }
  }

  @override
  Future<void> setMicrophoneEnabled(bool enabled) async {
    final local = _room?.localParticipant;
    if (local == null) return;
    await local.setMicrophoneEnabled(enabled);
  }

  @override
  Future<void> setSpeakerphoneOn(bool enabled) async {
    await lk.AudioManager.instance.setSpeakerOutputPreferred(enabled);
    if (_room != null) {
      await _configureVoiceRoute(enabled);
    }
  }

  @override
  Future<void> sendText(String text) async {
    final local = _room?.localParticipant;
    if (local == null) {
      throw StateError('LiveKit non connecté.');
    }
    await local.sendText(
      text,
      options: lk.SendTextOptions(topic: 'lk.chat'),
    );
  }

  @override
  Future<LiveKitRtpStatsSnapshot?> collectRtpStats() async {
    final room = _room;
    if (room == null) return null;

    lk.LocalAudioTrack? localTrack;
    for (final pub in room.localParticipant?.audioTrackPublications ?? const []) {
      if (pub.track is lk.LocalAudioTrack) {
        localTrack = pub.track as lk.LocalAudioTrack;
        break;
      }
    }

    lk.RemoteAudioTrack? remoteTrack;
    for (final remote in room.remoteParticipants.values) {
      for (final pub in remote.audioTrackPublications) {
        if (pub.track is lk.RemoteAudioTrack) {
          remoteTrack = pub.track as lk.RemoteAudioTrack;
          break;
        }
      }
      if (remoteTrack != null) break;
    }

    final senderStats = await _safeGetSenderStats(localTrack);
    final receiverStats = await _safeGetReceiverStats(remoteTrack);

    if (senderStats == null && receiverStats == null) {
      return null;
    }

    final now = DateTime.now();
    final bytesSent = senderStats?.bytesSent?.toInt();
    final bytesReceived = receiverStats?.bytesReceived?.toInt();

    double? sendBitrateBps;
    if (bytesSent != null) {
      if (_prevBytesSent != null && _prevSentAt != null) {
        final dtMs = now.difference(_prevSentAt!).inMilliseconds;
        final delta = bytesSent - _prevBytesSent!;
        if (dtMs > 0 && delta >= 0) {
          sendBitrateBps = (delta * 8 * 1000) / dtMs;
        }
      }
      _prevBytesSent = bytesSent;
      _prevSentAt = now;
    }

    double? recvBitrateBps;
    if (bytesReceived != null) {
      if (_prevBytesReceived != null && _prevReceivedAt != null) {
        final dtMs = now.difference(_prevReceivedAt!).inMilliseconds;
        final delta = bytesReceived - _prevBytesReceived!;
        if (dtMs > 0 && delta >= 0) {
          recvBitrateBps = (delta * 8 * 1000) / dtMs;
        }
      }
      _prevBytesReceived = bytesReceived;
      _prevReceivedAt = now;
    }

    final rawJitter = receiverStats?.jitter ?? senderStats?.jitter;
    final jitterMs = rawJitter == null
        ? null
        : (rawJitter < 10 ? (rawJitter * 1000).round() : rawJitter.round());
    final rawRtt = senderStats?.roundTripTime;
    final rttMs = rawRtt == null
        ? null
        : (rawRtt < 10 ? (rawRtt * 1000).round() : rawRtt.round());

    final codec = receiverStats?.mimeType ?? senderStats?.mimeType;
    final clockRate = (receiverStats?.clockRate ?? senderStats?.clockRate)
        ?.round();
    final channels = (receiverStats?.channels ?? senderStats?.channels)
        ?.round();

    return LiveKitRtpStatsSnapshot(
      bytesSent: bytesSent,
      bytesReceived: bytesReceived,
      packetsSent: senderStats?.packetsSent?.toInt(),
      packetsReceived: receiverStats?.packetsReceived?.toInt(),
      packetsLost:
          (receiverStats?.packetsLost ?? senderStats?.packetsLost)?.toInt(),
      jitterMs: jitterMs,
      roundTripTimeMs: rttMs,
      negotiatedCodec: codec,
      clockRateHz: clockRate,
      channels: channels,
      observedSendBitrateBps: sendBitrateBps,
      observedRecvBitrateBps: recvBitrateBps,
    );
  }

  Future<dynamic> _safeGetSenderStats(lk.LocalAudioTrack? track) async {
    if (track == null) return null;
    try {
      return await track.getSenderStats();
    } catch (_) {
      return null;
    }
  }

  Future<dynamic> _safeGetReceiverStats(lk.RemoteAudioTrack? track) async {
    if (track == null) return null;
    try {
      return await track.getReceiverStats();
    } catch (_) {
      return null;
    }
  }

  Future<void> _cleanupRoom(lk.Room room) async {
    if (_transcriptionRegistered) {
      try {
        room.unregisterTextStreamHandler('lk.transcription');
      } catch (_) {}
      _transcriptionRegistered = false;
    }
    if (_agentErrorRegistered) {
      try {
        room.unregisterTextStreamHandler('lk.agent.error');
      } catch (_) {}
      _agentErrorRegistered = false;
    }
    try {
      await _roomListener?.dispose();
    } catch (_) {}
    _roomListener = null;

    try {
      await room.localParticipant?.setMicrophoneEnabled(false);
    } catch (_) {}
    try {
      await room.disconnect();
    } catch (_) {}
    try {
      await room.dispose();
    } catch (_) {}
  }

  @override
  Future<void> disconnect() async {
    if (_disconnecting) return;
    final room = _room;
    if (room == null) return;
    _disconnecting = true;
    _room = null;
    _prevBytesSent = null;
    _prevSentAt = null;
    _prevBytesReceived = null;
    _prevReceivedAt = null;
    try {
      await _cleanupRoom(room);
      await _clearVoiceRoute();
    } finally {
      _disconnecting = false;
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await disconnect();
    await _events.close();
  }
}

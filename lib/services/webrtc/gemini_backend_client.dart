import 'gemini_connection_state.dart';

/// Swappable backend contract used by [GeminiWebRTCTransport].
///
/// The default implementation is [LocalGeminiBackend] (embedded in-process Dart
/// service for personal/dev builds). In production multi-user deployments, swap
/// it for [RemoteGeminiBackend] pointing at a trusted HTTPS server so the
/// master Gemini API key never leaves server infrastructure.
abstract interface class GeminiBackendClient {
  /// Human-readable label shown in the non-sensitive diagnostics panel.
  String get backendKindLabel;

  /// Current backend lifecycle state.
  BackendStatus get status;

  /// Ensures backend resources are initialized (idempotent).
  Future<void> start();

  /// Stops backend work without permanently disposing reusable resources.
  Future<void> stop();

  /// Creates an interaction (`store: false`) and mints a short-lived
  /// interaction-scoped ephemeral token.
  Future<GeminiSessionBootstrap> createSession(GeminiSessionRequest request);

  /// Mints a fresh ephemeral token for an existing [interactionId] when
  /// reconnecting after expiry.
  Future<GeminiEphemeralToken> refreshToken({
    required String interactionId,
    Duration ttl = const Duration(minutes: 15),
  });

  /// Best-effort revocation of an ephemeral token during session teardown.
  Future<bool> revokeToken(GeminiEphemeralToken token);

  /// Permanently frees all backend resources.
  Future<void> dispose();
}

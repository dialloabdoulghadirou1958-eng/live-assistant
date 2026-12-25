import 'package:flutter/foundation.dart';

/// Strict, exclusive Gemini Live model catalog supported over LiveKit Cloud.
///
/// Only two models are allowed on the LiveKit Cloud transport via the official
/// `livekit-plugins-google` plugin (`vertexai=False`, Gemini Developer API):
/// 1. `gemini-4-live`
/// 2. `gemini-3.8-live`
///
/// Any other identifier (including `google/...` Inference IDs, `gemini-live-1`,
/// `gemini-live-duplex-1`, or `gemini-2.5-*`) is strictly rejected with zero
/// silent fallback.
@immutable
class LiveKitGeminiModelSpec {
  const LiveKitGeminiModelSpec({
    required this.id,
    required this.displayName,
    required this.description,
    required this.supportsContextUpdate,
    required this.supportsBackgroundReasoning,
  });

  final String id;
  final String displayName;
  final String description;
  final bool supportsContextUpdate;
  final bool supportsBackgroundReasoning;
}

abstract final class LiveKitModelCatalog {
  static const String defaultModel = 'gemini-4-live';
  static const String defaultAgentName = 'live-assistant-gemini';

  static const LiveKitGeminiModelSpec gemini4Live = LiveKitGeminiModelSpec(
    id: 'gemini-4-live',
    displayName: 'Gemini 4 Live',
    description:
        'LiveKit Cloud · Gemini Developer API (mise à jour de contexte dynamique)',
    supportsContextUpdate: true,
    supportsBackgroundReasoning: true,
  );

  static const LiveKitGeminiModelSpec gemini38Live = LiveKitGeminiModelSpec(
    id: 'gemini-3.8-live',
    displayName: 'Gemini 3.8 Live',
    description:
        'LiveKit Cloud · Gemini Developer API (audio natif temps réel)',
    supportsContextUpdate: false,
    supportsBackgroundReasoning: false,
  );

  static const List<LiveKitGeminiModelSpec> models = <LiveKitGeminiModelSpec>[
    gemini4Live,
    gemini38Live,
  ];

  static const Set<String> allowedModelIds = <String>{
    'gemini-4-live',
    'gemini-3.8-live',
  };

  static bool isAllowed(String? modelId) {
    if (modelId == null) return false;
    return allowedModelIds.contains(modelId.trim());
  }

  /// Validates [modelId] strictly against [allowedModelIds].
  /// Throws [ArgumentError] on any other model identifier without fallback.
  static String validateOrThrow(String modelId) {
    final trimmed = modelId.trim();
    if (!allowedModelIds.contains(trimmed)) {
      throw ArgumentError.value(
        modelId,
        'modelId',
        'Modèle LiveKit non autorisé. Modèles exclusifs : gemini-4-live, gemini-3.8-live.',
      );
    }
    return trimmed;
  }

  static LiveKitGeminiModelSpec? specFor(String modelId) {
    final trimmed = modelId.trim();
    for (final spec in models) {
      if (spec.id == trimmed) return spec;
    }
    return null;
  }
}

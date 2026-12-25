import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'network_profile.dart';
import 'secure_store.dart';
import 'webrtc/gemini_connection_state.dart' show LiveTransportMode;

/// Non-sensitive user preferences (voice, language, theme, system
/// instruction). Kept separate from the API key, which lives in
/// [SecureStore] and never leaves this layer.
class UserSettings extends ChangeNotifier {
  UserSettings({required SecureStore secureStore, this.onApiKeyChanged})
    : secureStore_ = secureStore;

  static const _apiKeyKey = 'gemini_api_key';
  static const _voiceKey = 'gemini_voice';
  static const _languageKey = 'gemini_language';
  static const _themeModeKey = 'app_theme_mode';
  static const _systemInstructionKey = 'gemini_system_instruction';
  static const _modelKey = 'gemini_live_model';
  static const _transportModeKey = 'gemini_transport_mode';
  static const _speakerphoneKey = 'audio_speakerphone_enabled';
  static const _webBrowserSpeakerFixKey = 'audio_web_browser_speaker_fix';
  static const _dataProfileKey = 'network_data_profile';

  /// Optional development-only API key supplied externally via
  /// `--dart-define=GEMINI_DEV_API_KEY=...` (never hardcoded in source).
  static const String devApiKeyFromEnvironment = String.fromEnvironment(
    'GEMINI_DEV_API_KEY',
  );

  /// Optional remote HTTPS backend base URL supplied via
  /// `--dart-define=GEMINI_BACKEND_URL=https://.../api/live`.
  static const String remoteBackendUrlFromEnvironment = String.fromEnvironment(
    'GEMINI_BACKEND_URL',
  );

  /// Default live model, per Google's Live API documentation.
  static const String defaultModel = 'gemini-4-live';

  /// Default system instruction required by the product spec.
  static const String defaultSystemInstruction =
      'Tu es mon assistant personnel. Tu communiques naturellement en '
      'français. Tu es intelligent, clair, précis et pédagogique. Tu adaptes '
      'tes réponses à la situation. Tu écoutes attentivement et me laisses '
      "t'interrompre. Tu ne prétends jamais avoir réalisé une action que tu "
      "n'as pas effectuée. Lorsque tu ignores une information, tu le dis "
      'honnêtement.';

  static const knownVoices = <String, String>{
    'Puck': 'Vif et enjoué',
    'Charon': 'Grave et informatif',
    'Kore': 'Chaleureux et apaisant',
    'Fenrir': 'Autoritaire et clair',
    'Aoede': 'Mélodieux et doux',
    'Leda': 'Jeune et lumineux',
    'Orus': 'Posé et assuré',
    'Zephyr': 'Net et amical',
    'Fola': 'Naturel et expressif (défaut Live)',
  };

  /// Selectable Live models. [defaultModel] is the primary model; the two
  /// others are optional secondary models the user can switch to in the
  /// settings screen.
  static const knownModels = <String, String>{
    defaultModel: 'WebSocket · modèle principal temps réel',
    'gemini-live-1': 'WebRTC & WS · réactivité maximale (GA)',
    'gemini-live-duplex-1': 'WebRTC v1beta · full-duplex audio continu',
    'gemini-3.8-live-extended-thinking': 'WebSocket · raisonnement approfondi',
  };

  static const _legacyModelMigrations = <String, String>{
    'gemini-live-3.8-thinking': 'gemini-3.8-live-extended-thinking',
  };

  final SecureStore secureStore_;

  /// Optional callback invoked after the key changes (used to rebuild the
  /// Gemini client eagerly).
  final void Function(String? apiKey)? onApiKeyChanged;

  String? _apiKey;
  bool _loaded = false;
  bool _testingKey = false;
  bool? _lastKeyTestSucceeded;
  String _voice = 'Puck';
  String _language = 'fr-FR';
  String _model = defaultModel;
  LiveTransportMode _transportMode = LiveTransportMode.websocket;
  ThemeMode _themeMode = ThemeMode.dark;
  String _systemInstruction = defaultSystemInstruction;
  bool _speakerphoneEnabled = true;
  bool _webBrowserSpeakerFix = true;
  NetworkDataProfile _dataProfile = NetworkDataProfile.balanced;
  bool _serverBackendConfigured = false;
  Uri? _serverBackendBaseUri;

  String? get apiKey => _apiKey;

  /// Effective key for local dev/personal usage: secure-storage key first,
  /// otherwise optional external `--dart-define=GEMINI_DEV_API_KEY=...`.
  String? get effectiveApiKey {
    final stored = _apiKey?.trim();
    if (stored != null && stored.isNotEmpty) return stored;
    final env = devApiKeyFromEnvironment.trim();
    return env.isEmpty ? null : env;
  }

  /// True when an external HTTPS backend URL is configured via dart-define.
  bool get hasRemoteBackend =>
      remoteBackendUrlFromEnvironment.trim().isNotEmpty;

  /// True when the hosting server exposes `/api/live/*` configured with
  /// `process.env.GEMINI_API_KEY` (zero browser-side API key exposure).
  bool get serverBackendConfigured => _serverBackendConfigured;

  /// Same-origin backend base URI (e.g. `https://<host>/api/live`) on Web.
  Uri? get serverBackendBaseUri => _serverBackendBaseUri;

  /// True when the app can start Live sessions immediately (either via the
  /// server backend, a dart-define backend URL, or a stored personal key).
  bool get isReady =>
      _serverBackendConfigured || hasRemoteBackend || hasApiKey;

  bool get hasApiKey => effectiveApiKey != null && effectiveApiKey!.isNotEmpty;
  bool get loaded => _loaded;
  bool get testingKey => _testingKey;
  bool? get lastKeyTestSucceeded => _lastKeyTestSucceeded;
  String get voice => _voice;
  String get language => _language;
  String get model => _model;
  LiveTransportMode get transportMode => _transportMode;
  ThemeMode get themeMode => _themeMode;
  String get systemInstruction => _systemInstruction;
  bool get speakerphoneEnabled => _speakerphoneEnabled;
  bool get webBrowserSpeakerFix => _webBrowserSpeakerFix;
  NetworkDataProfile get dataProfile => _dataProfile;

  static const languages = <String, String>{
    'fr-FR': 'Français (France)',
    'fr-CA': 'Français (Canada)',
    'en-US': 'English (US)',
    'en-GB': 'English (UK)',
    'es-ES': 'Español',
    'de-DE': 'Deutsch',
    'it-IT': 'Italiano',
  };

  Future<void> load() async {
    _apiKey = await secureStore_.read(_apiKeyKey);
    _voice = (await secureStore_.read(_voiceKey)) ?? _voice;
    _language = (await secureStore_.read(_languageKey)) ?? _language;
    final rawModel = await secureStore_.read(_modelKey);
    final migratedModel = rawModel == null
        ? null
        : (_legacyModelMigrations[rawModel] ?? rawModel);
    _model = (migratedModel != null && knownModels.containsKey(migratedModel))
        ? migratedModel
        : defaultModel;
    if (migratedModel != null && migratedModel != rawModel) {
      await secureStore_.write(_modelKey, _model);
    }
    final rawTransport = await secureStore_.read(_transportModeKey);
    _transportMode = LiveTransportMode.values.firstWhere(
      (m) => m.name == rawTransport,
      orElse: () => LiveTransportMode.websocket,
    );
    final theme = await secureStore_.read(_themeModeKey);
    _themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == theme,
      orElse: () => ThemeMode.dark,
    );
    _systemInstruction =
        (await secureStore_.read(_systemInstructionKey)) ??
        defaultSystemInstruction;
    final rawSpeaker = await secureStore_.read(_speakerphoneKey);
    if (rawSpeaker != null) {
      _speakerphoneEnabled = rawSpeaker != 'false';
    }
    final rawWebFix = await secureStore_.read(_webBrowserSpeakerFixKey);
    if (rawWebFix != null) {
      _webBrowserSpeakerFix = rawWebFix != 'false';
    }
    final rawDataProfile = await secureStore_.read(_dataProfileKey);
    _dataProfile = NetworkDataProfile.values.firstWhere(
      (p) => p.name == rawDataProfile,
      orElse: () => NetworkDataProfile.balanced,
    );
    if (kIsWeb) {
      await _probeServerBackend();
    }
    _loaded = true;
    notifyListeners();
  }

  Future<void> _probeServerBackend() async {
    final base = Uri.base.replace(path: '/api/live', query: '', fragment: '');
    _serverBackendBaseUri = base;
    try {
      final statusUri = base.replace(path: '/api/live/status');
      final response = await http
          .get(statusUri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 4));
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          _serverBackendConfigured = decoded['configured'] == true;
        }
      }
    } on Exception {
      // Static-only hosting fallback; keeps existing manual key setup screen.
      _serverBackendConfigured = false;
    }
  }

  Future<void> setApiKey(String? key) async {
    key = key?.trim();
    if (key == null || key.isEmpty) {
      await secureStore_.delete(_apiKeyKey);
      _apiKey = null;
    } else {
      await secureStore_.write(_apiKeyKey, key);
      _apiKey = key;
    }
    _lastKeyTestSucceeded = null;
    notifyListeners();
    onApiKeyChanged?.call(_apiKey);
  }

  Future<bool> testApiKey(String key) async {
    _testingKey = true;
    _lastKeyTestSucceeded = null;
    notifyListeners();
    try {
      final ok = await GeminiKeyValidator.validate(key.trim());
      _lastKeyTestSucceeded = ok;
      return ok;
    } finally {
      _testingKey = false;
      notifyListeners();
    }
  }

  Future<void> setVoice(String voice) async {
    _voice = voice;
    await secureStore_.write(_voiceKey, voice);
    notifyListeners();
  }

  Future<void> setLanguage(String language) async {
    _language = language;
    await secureStore_.write(_languageKey, language);
    notifyListeners();
  }

  /// Persists the live model. Unknown ids fall back to [defaultModel] so a
  /// stale stored value can never break the next connection.
  Future<void> setModel(String value) async {
    final next = knownModels.containsKey(value) ? value : defaultModel;
    if (next == _model) return;
    _model = next;
    await secureStore_.write(_modelKey, next);
    notifyListeners();
  }

  /// Persists the preferred real-time transport (`webrtc` or `websocket`).
  Future<void> setTransportMode(LiveTransportMode mode) async {
    if (_transportMode == mode) return;
    _transportMode = mode;
    await secureStore_.write(_transportModeKey, mode.name);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    await secureStore_.write(_themeModeKey, mode.name);
    notifyListeners();
  }

  Future<void> setSystemInstruction(String value) async {
    _systemInstruction = value.trim().isEmpty
        ? defaultSystemInstruction
        : value.trim();
    await secureStore_.write(_systemInstructionKey, _systemInstruction);
    notifyListeners();
  }

  /// Persists whether hands-free loudspeaker routing is preferred over the
  /// earpiece (Bluetooth/wired headsets still take priority when connected).
  Future<void> setSpeakerphoneEnabled(bool enabled) async {
    if (_speakerphoneEnabled == enabled) return;
    _speakerphoneEnabled = enabled;
    await secureStore_.write(_speakerphoneKey, enabled.toString());
    notifyListeners();
  }

  /// Persists Chrome Android loudspeaker media-mode workaround (disables
  /// browser `echoCancellation` VoIP earpiece lock and enables echo gating).
  Future<void> setWebBrowserSpeakerFix(bool enabled) async {
    if (_webBrowserSpeakerFix == enabled) return;
    _webBrowserSpeakerFix = enabled;
    await secureStore_.write(_webBrowserSpeakerFixKey, enabled.toString());
    notifyListeners();
  }

  /// Persists network data efficiency profile (`dataSaver`, `balanced`,
  /// `highQuality`) shared across WebRTC and WebSocket.
  Future<void> setDataProfile(NetworkDataProfile profile) async {
    if (_dataProfile == profile) return;
    _dataProfile = profile;
    await secureStore_.write(_dataProfileKey, profile.name);
    notifyListeners();
  }
}

/// Validates a Gemini API key with a REAL request against the Generative
/// Language API (list models). On Web, always routes through the server proxy
/// (`/api/live/validate`) so the browser never calls Google APIs directly.
class GeminiKeyValidator {
  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  static Future<bool> validate(String apiKey) async {
    try {
      if (kIsWeb) {
        final proxyUri = Uri.base.replace(
          path: '/api/live/validate',
          query: '',
          fragment: '',
        );
        final response = await http
            .post(
              proxyUri,
              headers: {
                'Content-Type': 'application/json',
                'Accept': 'application/json',
              },
              body: jsonEncode({'apiKey': apiKey}),
            )
            .timeout(const Duration(seconds: 15));
        if (response.statusCode != 200) return false;
        final decoded = jsonDecode(response.body);
        return decoded is Map<String, dynamic> && decoded['ok'] == true;
      }
      // Header transport (not ?key=... in the URL) so the key never
      // lands in request logs or exception messages.
      final response = await http
          .get(Uri.parse(_endpoint), headers: {'x-goog-api-key': apiKey})
          .timeout(const Duration(seconds: 15));
      return response.statusCode == 200;
    } on Exception {
      return false;
    }
  }
}

import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'secure_store.dart';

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

  /// Google's current stable production model. Requires a paid-tier key.
  /// Free-tier users can select gemini-4-live in Settings.
  static const String defaultModel = 'gemini-live-1';

  /// Default system instruction required by the product spec.
  static const String defaultSystemInstruction =
      'Tu es mon assistant personnel. Tu communiques naturellement en '
      'français. Tu es intelligent, clair, précis et pédagogique. Tu adaptes '
      'tes réponses à la situation. Tu écoutes attentivement et me laisses '
      "t'interrompre. Tu ne prétends jamais avoir réalisé une action que tu "
      "n'as pas effectuée. Lorsque tu ignores une information, tu le dis "
      'honnêtement.';

  /// Voices confirmed by Google's current Gemini Live 1 Bidi examples.
  static const liveOneVoices = <String, String>{
    'Fola': 'Voix recommandée · multilingue',
  };

  /// Voice presets retained for the Free-tier Gemini 4 Live fallback.
  static const geminiFourVoices = <String, String>{
    'Puck': 'Vif et enjoué',
    'Charon': 'Grave et informatif',
    'Kore': 'Chaleureux et apaisant',
    'Fenrir': 'Autoritaire et clair',
    'Aoede': 'Mélodieux et doux',
    'Leda': 'Jeune et lumineux',
    'Orus': 'Posé et assuré',
    'Zephyr': 'Net et amical',
  };

  /// Presets exposed by the selected model, so the UI cannot offer a voice
  /// that is not documented for that model.
  Map<String, String> get availableVoices =>
      _model == 'gemini-4-live' ? geminiFourVoices : liveOneVoices;

  String get defaultVoice =>
      _model == 'gemini-4-live' ? 'Puck' : 'Fola';

  /// Models available on the app's existing BidiGenerateContent transport.
  static const knownModels = <String, String>{
    defaultModel: 'Stable · recommandé · clé API payante',
    'gemini-4-live': 'Accès gratuit · compatibilité legacy',
  };

  final SecureStore secureStore_;

  /// Optional callback invoked after the key changes (used to rebuild the
  /// Gemini client eagerly).
  final void Function(String? apiKey)? onApiKeyChanged;

  String? _apiKey;
  bool _loaded = false;
  bool _testingKey = false;
  bool? _lastKeyTestSucceeded;
  String _voice = 'Fola';
  String _language = 'fr-FR';
  String _model = defaultModel;
  ThemeMode _themeMode = ThemeMode.system;
  String _systemInstruction = defaultSystemInstruction;

  String? get apiKey => _apiKey;
  bool get hasApiKey => _apiKey != null && _apiKey!.trim().isNotEmpty;
  bool get loaded => _loaded;
  bool get testingKey => _testingKey;
  bool? get lastKeyTestSucceeded => _lastKeyTestSucceeded;
  String get voice => _voice;
  String get language => _language;
  String get model => _model;
  ThemeMode get themeMode => _themeMode;
  String get systemInstruction => _systemInstruction;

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
    _language = (await secureStore_.read(_languageKey)) ?? _language;
    final storedModel = await secureStore_.read(_modelKey);
    // Keep users of the retired 3.8 model on the Free-tier fallback rather
    // than unexpectedly moving them to a paid model during upgrade.
    _model = switch (storedModel) {
      'gemini-3.8-live' => 'gemini-4-live',
      final value when value != null && knownModels.containsKey(value) => value,
      _ => defaultModel,
    };
    final storedVoice = await secureStore_.read(_voiceKey);
    _voice = storedVoice != null && availableVoices.containsKey(storedVoice)
        ? storedVoice
        : defaultVoice;
    final theme = await secureStore_.read(_themeModeKey);
    _themeMode = ThemeMode.values.firstWhere(
      (m) => m.name == theme,
      orElse: () => ThemeMode.system,
    );
    _systemInstruction =
        (await secureStore_.read(_systemInstructionKey)) ??
        defaultSystemInstruction;
    _loaded = true;
    notifyListeners();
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
    final next = availableVoices.containsKey(voice) ? voice : defaultVoice;
    if (next == _voice) return;
    _voice = next;
    await secureStore_.write(_voiceKey, next);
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
    if (!availableVoices.containsKey(_voice)) {
      _voice = defaultVoice;
      await secureStore_.write(_voiceKey, _voice);
    }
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
}

/// Validates a Gemini API key with a REAL request against the official
/// Generative Language API (list models). No fake checks: a key is valid
/// only if Google answers 200.
class GeminiKeyValidator {
  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  static Future<bool> validate(String apiKey) async {
    try {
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

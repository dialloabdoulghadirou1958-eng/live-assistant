import 'package:gemini_live/gemini_live.dart';

import 'user_settings.dart';

/// Default Gemini Live model used for voice conversations over the Live API
/// (`BidiGenerateContent`). The user can switch to a secondary model
/// (`gemini-live-1`, `gemini-3.8-live-extended-thinking`) in the settings
/// screen; [UserSettings.model] always carries the effective choice.
const String geminiLiveModel = UserSettings.defaultModel;

/// Builds the `BidiGenerateContent` setup for [UserSettings.model].
///
/// Pure and testable: no audio, no network, no callbacks wiring beyond the
/// [callbacks] handed in by the session manager.
///
/// Voice encoding note: the package's `SpeechConfig.fromVoice()` sets the
/// voice at three levels simultaneously (`speechConfig.voice`,
/// `voiceConfig.voice` and `voiceConfig.prebuiltVoiceConfig`). The API
/// models those as a oneof, so sending all of them kills the session
/// (close code 1007). We therefore build the config manually with the
/// single canonical field, `prebuilt_voice_config.voice_name`, and put
/// the requested language in `speechConfig.language_code` (omitting it
/// defaults prebuilt voices to en-US conditioning).
///
/// Continuity note:
/// - `sessionResumption` asks the server to emit resumption handles so
///   `GeminiLiveSessionController` can recover from abnormal closes and
///   `GoAway` notices without losing recent conversation state.
/// - `contextWindowCompression` with an empty [SlidingWindow] delegates the
///   target window size to the server, preventing long voice sessions from
///   hitting the model context limit.
LiveConnectParameters buildLiveConnectParameters({
  required UserSettings settings,
  required LiveCallbacks callbacks,
}) {
  return LiveConnectParameters(
    model: settings.model,
    config: GenerationConfig(
      responseModalities: [Modality.AUDIO],
      speechConfig: SpeechConfig(
        languageCode: settings.language,
        voiceConfig: VoiceConfig(
          prebuiltVoiceConfig: PrebuiltVoiceConfig(voiceName: settings.voice),
        ),
      ),
    ),
    // Empty configs match the official docs examples: enabling the
    // transcription streams is enough; language conditioning for the
    // spoken output goes through speechConfig.languageCode above.
    inputAudioTranscription: AudioTranscriptionConfig(),
    outputAudioTranscription: AudioTranscriptionConfig(),
    sessionResumption: SessionResumptionConfig(),
    contextWindowCompression: ContextWindowCompressionConfig(
      slidingWindow: SlidingWindow(),
    ),
    systemInstruction: settings.systemInstruction,
    callbacks: callbacks,
  );
}

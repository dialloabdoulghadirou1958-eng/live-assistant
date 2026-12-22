import 'package:gemini_live/gemini_live.dart';

import 'user_settings.dart';

/// Default production dialogue model for the Live API over
/// `BidiGenerateContent`. The settings screen also keeps `gemini-4-live` as
/// a compatibility option; [UserSettings.model] is the effective choice.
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
LiveConnectParameters buildLiveConnectParameters({
  required UserSettings settings,
  required LiveCallbacks callbacks,
}) {
  return LiveConnectParameters(
    model: settings.model,
    // Preserve conversation context across temporary network drops.
    // Transparent mode lets the SDK identify buffered messages to replay.
    sessionResumption: SessionResumptionConfig(transparent: true),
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
    systemInstruction: settings.systemInstruction,
    callbacks: callbacks,
  );
}

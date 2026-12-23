import 'package:flutter/foundation.dart';

/// Speaker of a transcript entry.
enum TranscriptRole { user, model }

/// A single transcript line, accumulated progressively from streamed
/// transcription chunks (either user input or model output).
@immutable
class TranscriptEntry {
  final int id;
  final TranscriptRole role;
  final String text;
  final DateTime timestamp;

  const TranscriptEntry({
    required this.id,
    required this.role,
    required this.text,
    required this.timestamp,
  });

  TranscriptEntry copyWith({String? text}) => TranscriptEntry(
    id: id,
    role: role,
    text: text ?? this.text,
    timestamp: timestamp,
  );
}

/// High-level visual state of the live session.
enum LiveSessionUiState {
  disconnected,
  connecting,
  listening,
  thinking,
  modelSpeaking,
  reconnecting,
  error,
}

import 'package:flutter/foundation.dart';
import 'package:gemini_live/gemini_live.dart' show LiveTranscriptItem;

/// Single persisted turn inside a saved [ConversationRecord].
@immutable
class ConversationMessage {
  const ConversationMessage({
    required this.role,
    required this.text,
    required this.timestamp,
  });

  factory ConversationMessage.fromLiveTranscriptItem(LiveTranscriptItem item) =>
      ConversationMessage(
        role: item.role,
        text: item.text,
        timestamp: item.timestamp,
      );

  factory ConversationMessage.fromJson(Map<String, dynamic> json) {
    final rawRole = (json['role'] ?? 'model').toString().trim().toLowerCase();
    final role = rawRole == 'user' ? 'user' : 'model';
    final text = (json['text'] ?? '').toString();
    final tsRaw = json['timestamp']?.toString();
    final timestamp =
        (tsRaw != null ? DateTime.tryParse(tsRaw) : null) ?? DateTime.now();
    return ConversationMessage(role: role, text: text, timestamp: timestamp);
  }

  final String role;
  final String text;
  final DateTime timestamp;

  bool get isUser => role == 'user';

  LiveTranscriptItem toLiveTranscriptItem() =>
      LiveTranscriptItem(role: role, text: text, timestamp: timestamp);

  Map<String, dynamic> toJson() => {
    'role': role,
    'text': text,
    'timestamp': timestamp.toUtc().toIso8601String(),
  };

  @override
  bool operator ==(Object other) =>
      other is ConversationMessage &&
      other.role == role &&
      other.text == text &&
      other.timestamp.microsecondsSinceEpoch ==
          timestamp.microsecondsSinceEpoch;

  @override
  int get hashCode => Object.hash(role, text, timestamp.microsecondsSinceEpoch);
}

/// Archived or active conversation session persisted locally on device.
@immutable
class ConversationRecord {
  const ConversationRecord({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.model,
    required this.transport,
    required this.messages,
  });

  factory ConversationRecord.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'];
    final messages = <ConversationMessage>[];
    if (rawMessages is List) {
      for (final entry in rawMessages) {
        if (entry is Map<String, dynamic>) {
          final msg = ConversationMessage.fromJson(entry);
          if (msg.text.trim().isNotEmpty) {
            messages.add(msg);
          }
        }
      }
    }
    final createdAt =
        DateTime.tryParse((json['createdAt'] ?? '').toString()) ??
        DateTime.now();
    final updatedAt =
        DateTime.tryParse((json['updatedAt'] ?? '').toString()) ?? createdAt;
    final rawTitle = (json['title'] ?? '').toString().trim();
    return ConversationRecord(
      id: (json['id'] ?? '').toString(),
      title: rawTitle.isEmpty ? deriveTitle(messages) : rawTitle,
      createdAt: createdAt,
      updatedAt: updatedAt,
      model: (json['model'] ?? '').toString(),
      transport: (json['transport'] ?? 'websocket').toString(),
      messages: List.unmodifiable(messages),
    );
  }

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String model;
  final String transport;
  final List<ConversationMessage> messages;

  int get exchangeCount => messages.length;

  String get preview {
    for (var i = messages.length - 1; i >= 0; i--) {
      final cleaned = messages[i].text.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isNotEmpty) return cleaned;
    }
    return '';
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'updatedAt': updatedAt.toUtc().toIso8601String(),
    'model': model,
    'transport': transport,
    'messages': [for (final m in messages) m.toJson()],
  };

  /// Derives a concise, readable conversation title from its opening exchange.
  static String deriveTitle(List<ConversationMessage> messages) {
    ConversationMessage? candidate;
    for (final m in messages) {
      if (m.isUser && m.text.trim().isNotEmpty) {
        candidate = m;
        break;
      }
    }
    candidate ??= messages.cast<ConversationMessage?>().firstWhere(
      (m) => m != null && m.text.trim().isNotEmpty,
      orElse: () => null,
    );
    if (candidate == null) return 'Conversation vocale';
    final normalized = candidate.text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return 'Conversation vocale';
    const maxLen = 52;
    if (normalized.length <= maxLen) return normalized;
    return '${normalized.substring(0, maxLen - 1).trimRight()}…';
  }
}

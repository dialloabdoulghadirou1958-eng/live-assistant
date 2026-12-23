import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../models/conversation_record.dart';
import 'secure_store.dart';

/// Persists recent voice/text conversations locally on the device using
/// [SecureStore] (Android Keystore, iOS Keychain, Web local storage) with
/// bounded storage size and zero external backend dependency.
class ConversationHistoryStore extends ChangeNotifier {
  ConversationHistoryStore({this.secureStore});

  static const _storageKey = 'gemini_conversation_history_v1';
  static const int maxRecords = 30;
  static const int maxEncodedBytes = 120000;

  final SecureStore? secureStore;
  final List<ConversationRecord> _records = [];
  bool _loaded = false;
  bool _disposed = false;

  List<ConversationRecord> get records => List.unmodifiable(_records);
  bool get loaded => _loaded;
  bool get isEmpty => _records.isEmpty;
  int get length => _records.length;

  Future<void> load() async {
    final store = secureStore;
    if (store == null) {
      _loaded = true;
      return;
    }
    try {
      final raw = await store.read(_storageKey);
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          _records.clear();
          for (final item in decoded) {
            if (item is Map<String, dynamic>) {
              final record = ConversationRecord.fromJson(item);
              if (record.id.isNotEmpty && record.messages.isNotEmpty) {
                _records.add(record);
              }
            }
          }
          _sortAndTrim();
        }
      }
    } catch (_) {
      // Never block startup on corrupt history JSON.
    } finally {
      _loaded = true;
      if (!_disposed) notifyListeners();
    }
  }

  /// Inserts or updates a conversation record in place by [ConversationRecord.id].
  /// Empty conversations are ignored so blank taps never pollute history.
  Future<void> saveRecord(
    ConversationRecord record, {
    bool persist = true,
  }) async {
    if (record.id.trim().isEmpty || record.messages.isEmpty) return;
    final idx = _records.indexWhere((r) => r.id == record.id);
    if (idx >= 0) {
      _records[idx] = record;
    } else {
      _records.insert(0, record);
    }
    _sortAndTrim();
    if (!_disposed) notifyListeners();
    if (persist) {
      await flush();
    }
  }

  /// Persists the current in-memory list to [SecureStore], trimming oldest
  /// conversations if the encoded JSON approaches keychain/storage limits.
  Future<void> flush() async {
    final store = secureStore;
    if (store == null) return;
    if (_records.isEmpty) {
      await store.delete(_storageKey);
      return;
    }
    _sortAndTrim();
    var encoded = jsonEncode([for (final r in _records) r.toJson()]);
    var trimmed = false;
    while (encoded.length > maxEncodedBytes && _records.length > 1) {
      _records.removeLast();
      trimmed = true;
      encoded = jsonEncode([for (final r in _records) r.toJson()]);
    }
    await store.write(_storageKey, encoded);
    if (trimmed && !_disposed) notifyListeners();
  }

  Future<void> deleteRecord(String id) async {
    final before = _records.length;
    _records.removeWhere((r) => r.id == id);
    if (_records.length == before) return;
    if (!_disposed) notifyListeners();
    await flush();
  }

  Future<void> clearAll() async {
    final hadAny = _records.isNotEmpty;
    _records.clear();
    if (hadAny && !_disposed) notifyListeners();
    await secureStore?.delete(_storageKey);
  }

  void _sortAndTrim() {
    _records.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (_records.length > maxRecords) {
      _records.removeRange(maxRecords, _records.length);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

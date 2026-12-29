import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/firebase_providers.dart';
import 'chat_archive.dart';

/// One message parsed from a WhatsApp or ChitChat text export.
class ImportedMessage {
  const ImportedMessage({
    required this.at,
    required this.sender,
    required this.text,
  });
  final DateTime at;
  final String sender;
  final String text;
}

/// Parse a WhatsApp text-export line into [ImportedMessage].
/// Handles the two common formats:
///   `12/31/22, 09:00 - Alice: Hello`
///   `31/12/2022, 09:00:00 - Alice: Hello`
ImportedMessage? _parseWhatsApp(String line) {
  final m = RegExp(
    r'^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4}),? (\d{1,2}):(\d{2})(?::\d{2})? ?(?:AM|PM|am|pm)? ?[-–] ([^:]+): (.+)',
  ).firstMatch(line);
  if (m == null) return null;
  try {
    final d = int.parse(m.group(1)!);
    final mo = int.parse(m.group(2)!);
    int yr = int.parse(m.group(3)!);
    if (yr < 100) yr += 2000;
    final hr = int.parse(m.group(4)!);
    final min = int.parse(m.group(5)!);
    return ImportedMessage(
      at: DateTime(yr, mo, d, hr, min),
      sender: m.group(6)!.trim(),
      text: m.group(7)!.trim(),
    );
  } catch (_) {
    return null;
  }
}

/// Parse a text export file and return the messages.
/// Supports WhatsApp `.txt` exports. The first line of a WhatsApp export is a
/// "Messages and calls are end-to-end encrypted" notice — skip it.
/// Multi-line messages (continuation lines) are appended to the previous one.
List<ImportedMessage> parseExportFile(String content) {
  final lines = content
      .replaceAll('\r\n', '\n')
      .replaceAll('\r', '\n')
      .split('\n');
  final out = <ImportedMessage>[];
  for (final line in lines) {
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    // Try to parse as a new message.
    final msg = _parseWhatsApp(trimmed);
    if (msg != null) {
      // Skip WhatsApp system messages (no colon content, or media omitted).
      if (msg.text == '<Media omitted>' ||
          msg.text == 'This message was deleted' ||
          msg.sender.isEmpty)
        continue;
      out.add(msg);
    } else if (out.isNotEmpty) {
      // Continuation of the previous message.
      final prev = out.last;
      out[out.length - 1] = ImportedMessage(
        at: prev.at,
        sender: prev.sender,
        text: '${prev.text}\n$trimmed',
      );
    }
  }
  return out;
}

/// Import service: picks a file, parses it, then stores the messages into the
/// local keep-chats archive ([ChatArchive]) so they appear in the chat history.
/// They are stored on this phone only; nothing goes to the server.
class MessageImportService {
  MessageImportService(this._archive);
  final ChatArchive _archive;

  /// Returns the number of messages imported, or throws.
  Future<int> importFromFile({
    required String uid,
    required String chatId,
    required void Function(double) onProgress,
  }) async {
    // Let the user pick a .txt file.
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['txt'],
    );
    if (result == null || result.isEmpty) return 0;
    final path = result.first.path;
    if (path == null) throw const AppException('Could not read the file.');

    onProgress(0.1);
    final content = await File(path).readAsString();
    onProgress(0.3);
    final messages = parseExportFile(content);
    if (messages.isEmpty)
      throw const AppException(
        'No messages found in this file. Make sure it is a WhatsApp text export.',
      );

    // Make sure keep-chats is on so the imported messages stay.
    if (!_archive.enabled(uid)) await _archive.setEnabled(uid, true);

    // Write as kept-chats rows in batches of 500.
    final total = messages.length;
    int done = 0;
    const batch = 500;
    for (var i = 0; i < total; i += batch) {
      final chunk = messages.sublist(i, (i + batch).clamp(0, total));
      final rows = [
        for (final m in chunk)
          (
            id: 'imp_${m.at.millisecondsSinceEpoch}_${m.sender.hashCode.abs()}',
            sort: m.at.millisecondsSinceEpoch,
            data: <String, dynamic>{
              'senderId': m.sender,
              'type': 'text',
              'text': m.text,
              'createdAt': Timestamp.fromDate(m.at),
              'imported': true,
            },
          ),
      ];
      _archive.recordRaw(uid, ChatArchive.coll(chatId), rows);
      done += chunk.length;
      onProgress(0.3 + 0.7 * done / total);
    }
    return total;
  }
}

final messageImportProvider = Provider<MessageImportService>(
  (ref) => MessageImportService(ref.watch(chatArchiveProvider)),
);

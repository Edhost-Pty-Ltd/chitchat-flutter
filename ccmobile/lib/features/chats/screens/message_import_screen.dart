import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/message_import.dart';
import '../domain/chat_models.dart';

/// Message import screen: lets the user pick a WhatsApp text export and import
/// it into the current chat. The messages appear in the chat history (keep-chats).
class MessageImportScreen extends ConsumerStatefulWidget {
  const MessageImportScreen({super.key, required this.chat});
  final ChatInfo chat;

  @override
  ConsumerState<MessageImportScreen> createState() =>
      _MessageImportScreenState();
}

class _MessageImportScreenState extends ConsumerState<MessageImportScreen> {
  bool _importing = false;
  double _progress = 0;
  int? _imported;

  Future<void> _pickAndImport() async {
    final uid = ref.read(currentUidProvider);
    if (uid == null) return;
    setState(() {
      _importing = true;
      _progress = 0;
      _imported = null;
    });
    try {
      final count = await ref
          .read(messageImportProvider)
          .importFromFile(
            uid: uid,
            chatId: widget.chat.id,
            onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          );
      if (!mounted) return;
      setState(() => _imported = count);
      showSnack(
        context,
        'Imported $count ${count == 1 ? 'message' : 'messages'}.',
      );
    } catch (e) {
      if (!mounted) return;
      showError(context, e);
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import messages')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          const Text(
            'Import messages from a WhatsApp chat export',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: Gap.lg),
          const Text(
            'You can import messages from a WhatsApp text export file (.txt). '
            'The messages will appear in this chat history and stay on this phone only.',
            style: TextStyle(fontSize: 15, height: 1.4),
          ),
          const SizedBox(height: Gap.lg),
          const Text(
            'How to export from WhatsApp:',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: Gap.md),
          _buildStep('1', 'Open the WhatsApp chat you want to export'),
          _buildStep(
            '2',
            'Tap the three dots (⋮) or the contact name at the top',
          ),
          _buildStep('3', 'Tap "More" → "Export chat"'),
          _buildStep('4', 'Choose "Without media" (text only)'),
          _buildStep('5', 'Save the .txt file to your device'),
          const SizedBox(height: Gap.xl),
          if (_importing)
            Column(
              children: [
                LinearProgressIndicator(value: _progress),
                const SizedBox(height: Gap.md),
                Text(
                  _progress < 0.3 ? 'Reading file...' : 'Importing messages...',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            )
          else
            FilledButton.icon(
              onPressed: _pickAndImport,
              icon: const Icon(Icons.upload_file),
              label: const Text('Pick a file to import'),
            ),
          if (_imported != null) ...[
            const SizedBox(height: Gap.lg),
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(Gap.lg),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle,
                      color: Theme.of(context).colorScheme.primary,
                      size: 32,
                    ),
                    const SizedBox(width: Gap.md),
                    Expanded(
                      child: Text(
                        'Imported $_imported ${_imported == 1 ? 'message' : 'messages'}. '
                        'They appear at the top of this chat history.',
                        style: TextStyle(
                          color: Theme.of(context)
                              .colorScheme
                              .onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: Gap.xl),
          Text(
            'Note: Photos, videos, and voice notes are not imported (WhatsApp text exports do not include them). '
            'Only text messages and their timestamps are transferred.',
            style: TextStyle(
              fontSize: 13,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep(String number, String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              shape: BoxShape.circle,
            ),
            child: Text(
              number,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ),
          const SizedBox(width: Gap.md),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 15, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}

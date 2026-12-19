import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/state_views.dart';
import '../providers/chat_providers.dart';
import '../widgets/chat_tile.dart';

/// Pick up to 5 chats to forward to; pops with the chat ids.
class ForwardScreen extends ConsumerStatefulWidget {
  const ForwardScreen({super.key, this.excludeChatId});
  final String? excludeChatId;
  @override
  ConsumerState<ForwardScreen> createState() => _ForwardScreenState();
}

class _ForwardScreenState extends ConsumerState<ForwardScreen> {
  final _selected = <String>{};
  String _query = '';
  static const _max = 5;

  @override
  Widget build(BuildContext context) {
    final inbox = ref.watch(inboxProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_selected.isEmpty ? 'Forward to...' : '${_selected.length} selected'),
        actions: [
          TextButton.icon(
            onPressed: _selected.isEmpty ? null : () => Navigator.pop(context, _selected.toList()),
            icon: const Icon(Icons.send_rounded),
            label: const Text('Send'),
          ),
        ],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search'),
            onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
          ),
        ),
        Expanded(
          child: AsyncValueView(
            value: inbox,
            data: (list) {
              final chats = list.where((e) => e.chatId != widget.excludeChatId && !e.removed).toList();
              return Consumer(builder: (context, ref, _) {
                final filtered = chats.where((e) => _query.isEmpty || chatTitle(ref, e).title.toLowerCase().contains(_query)).toList();
                if (filtered.isEmpty) return const EmptyState(icon: Icons.search_off, title: 'No chats found');
                return ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (ctx, i) {
                    final e = filtered[i];
                    final t = chatTitle(ref, e);
                    final checked = _selected.contains(e.chatId);
                    return CheckboxListTile.adaptive(
                      value: checked,
                      secondary: Avatar(name: t.title, photoPath: t.photoPath, isGroup: e.isGroup, size: 44),
                      title: Text(t.title),
                      onChanged: (v) => setState(() {
                        if (v == true && _selected.length < _max) {
                          _selected.add(e.chatId);
                        } else {
                          _selected.remove(e.chatId);
                        }
                      }),
                    );
                  },
                );
              });
            },
          ),
        ),
      ]),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/highlight_text.dart';
import '../../business/data/business_repository.dart';
import '../../contacts/data/contacts_repository.dart';
import '../providers/chat_providers.dart';
import 'chat_tile.dart' show chatTitle;
import '../../../core/widgets/app_sheet.dart';

/// Same id the functions give a direct chat (directChatId), so a contact
/// you have not written to yet can be put in a label: their chat shows
/// under it once it starts.
String directChatIdFor(String a, String b) => 'd_${([a, b]..sort()).join('_')}';

/// New label (or [label] to edit): a name and the people and groups in it.
Future<void> openLabelEditor(BuildContext context, {ChatLabel? label}) => showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _LabelEditor(label: label),
    );

class _Pick {
  const _Pick({required this.chatId, required this.title, this.photoPath, this.subtitle = '', this.group = false});
  final String chatId;
  final String title;
  final String? photoPath;
  final String subtitle;
  final bool group;
}

class _LabelEditor extends ConsumerStatefulWidget {
  const _LabelEditor({this.label});
  final ChatLabel? label;
  @override
  ConsumerState<_LabelEditor> createState() => _LabelEditorState();
}

class _LabelEditorState extends ConsumerState<_LabelEditor> {
  late final _name = TextEditingController(text: widget.label?.title ?? '');
  late final Set<String> _chosen = {...?widget.label?.chatIds};
  String _query = '';
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final uid = ref.read(currentUidProvider);
    final title = _name.text.trim();
    if (uid == null || title.isEmpty) return;
    setState(() => _saving = true);
    try {
      await ref.read(businessRepositoryProvider).saveLabel(uid, id: widget.label?.id, title: title, chatIds: _chosen.toList());
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final uid = ref.read(currentUidProvider);
    final label = widget.label;
    if (uid == null || label == null) return;
    final ok = await confirm(context, title: 'Delete "${label.title}"?', message: 'The chats stay; only the label goes.', confirmLabel: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    await ref.read(businessRepositoryProvider).deleteLabel(uid, label.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider) ?? '';
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final inbox = ref.watch(inboxProvider).value ?? const [];
    final contacts = ref.watch(contactsProvider).value;
    // Chats first (newest first), then contacts on the app not written to yet.
    final picks = <_Pick>[
      for (final e in inbox.where((e) => !e.removed))
        () {
          final t = chatTitle(ref, e);
          return _Pick(chatId: e.chatId, title: t.title, photoPath: t.photoPath, group: e.isGroup, subtitle: e.isGroup ? 'Group' : '');
        }(),
    ];
    final inChats = {for (final e in inbox) ?e.otherUid};
    final others = [...?contacts?.onApp.where((c) => c.uid != me && !inChats.contains(c.uid))]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final c in others) {
      picks.add(_Pick(chatId: directChatIdFor(me, c.uid!), title: c.name, photoPath: c.photoPath, subtitle: prettyPhone(c.phone)));
    }
    final q = _query.toLowerCase();
    final shown = q.isEmpty ? picks : picks.where((p) => p.title.toLowerCase().contains(q) || p.subtitle.toLowerCase().contains(q)).toList();
    final valid = _name.text.trim().isNotEmpty && !_saving;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.9),
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF151B26) : Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: theme.dividerColor, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
            child: Row(children: [
              IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
              Expanded(
                child: Text(widget.label == null ? 'New label' : 'Edit label',
                    textAlign: TextAlign.center, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ),
              TextButton(
                onPressed: valid ? _save : null,
                child: _saving
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: TextField(
              controller: _name,
              autofocus: widget.label == null,
              maxLength: 40,
              textCapitalization: TextCapitalization.words,
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
              decoration: InputDecoration(
                hintText: 'Label name (e.g. Family, Work)',
                counterText: '',
                prefixIcon: Icon(Icons.label_rounded, color: brand.primary),
                filled: true,
                fillColor: brand.primary.withValues(alpha: dark ? 0.12 : 0.06),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: Row(children: [
              Text('Add people', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w800)),
              const Spacer(),
              if (_chosen.isNotEmpty)
                Text('${_chosen.length} chosen', style: TextStyle(color: brand.primary, fontWeight: FontWeight.w700)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 6),
            child: TextField(
              onChanged: (v) => setState(() => _query = v.trim()),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Search',
                prefixIcon: const Icon(Icons.search_rounded),
                filled: true,
                fillColor: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
              ),
            ),
          ),
          Flexible(
            child: ListView.builder(
              padding: const EdgeInsets.only(bottom: 12),
              itemCount: shown.length,
              itemBuilder: (_, i) {
                final p = shown[i];
                final on = _chosen.contains(p.chatId);
                return ListTile(
                  leading: Avatar(name: p.title, photoPath: p.photoPath, size: 44, isGroup: p.group),
                  title: HighlightText(p.title, query: _query, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: p.subtitle.isEmpty ? null : HighlightText(p.subtitle, query: _query),
                  trailing: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 160),
                    child: Icon(
                      on ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
                      key: ValueKey(on),
                      color: on ? brand.primary : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  onTap: () => setState(() => on ? _chosen.remove(p.chatId) : _chosen.add(p.chatId)),
                );
              },
            ),
          ),
          if (widget.label != null)
            SafeArea(
              top: false,
              child: TextButton.icon(
                onPressed: _delete,
                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFFE53935)),
                label: const Text('Delete label', style: TextStyle(color: Color(0xFFE53935), fontWeight: FontWeight.w700)),
              ),
            ),
        ]),
      ),
    );
  }
}

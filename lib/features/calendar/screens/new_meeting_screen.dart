import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../data/meeting_repository.dart';

/// "Organize Meeting" (RN CalenderScreen NewMeetingSheet). The function
/// invites each participant with a card in your direct chat with them.
class NewMeetingScreen extends ConsumerStatefulWidget {
  const NewMeetingScreen({super.key, this.initialParticipants = const [], this.initialTitle, this.chatId});

  /// Prefilled from a group chat's "Schedule call".
  final List<String> initialParticipants;
  final String? initialTitle;

  /// The invitation card goes to this group chat.
  final String? chatId;

  @override
  ConsumerState<NewMeetingScreen> createState() => _NewMeetingScreenState();
}

class _NewMeetingScreenState extends ConsumerState<NewMeetingScreen> {
  late final _title = TextEditingController(text: widget.initialTitle ?? '');
  final _place = TextEditingController();
  final _address = TextEditingController();
  final _notes = TextEditingController();
  late DateTime _start = () {
    final n = DateTime.now().add(const Duration(hours: 1));
    return DateTime(n.year, n.month, n.day, n.hour);
  }();
  late DateTime _end = _start.add(const Duration(hours: 1));
  String _venue = 'online';
  late List<String> _participants = widget.initialParticipants;
  bool _saving = false;

  @override
  void dispose() {
    _title.dispose();
    _place.dispose();
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<DateTime?> _pickDateTime(DateTime initial) => pickDateTime(context, initial: initial);

  String _duration() {
    final d = _end.difference(_start);
    if (d.inMinutes <= 0) return 'End must be after start';
    final h = d.inHours;
    final m = d.inMinutes % 60;
    return [if (h > 0) '$h hr', if (m > 0) '$m min'].join(' ');
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return;
    if (!_end.isAfter(_start)) {
      showSnack(context, 'End time must be after start time.', error: true);
      return;
    }
    if (_participants.isEmpty) {
      showSnack(context, 'Pick at least one participant.', error: true);
      return;
    }
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    try {
      final id = await ref.read(meetingRepositoryProvider).create(
            title: title,
            invitees: _participants,
            startsAt: _start,
            endsAt: _end,
            type: _venue,
            locationName: _venue == 'in-person' ? _place.text.trim() : null,
            locationAddress: _venue == 'in-person' ? _address.text.trim() : null,
            notes: _notes.text.trim(),
            chatId: widget.chatId,
          );
      router.pushReplacement(Routes.meeting(id));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final names = ref.watch(contactsProvider).value?.namesByUid ?? const {};
    final f = DateFormat.yMMMEd().add_jm();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Organize meeting'),
        actions: [
          TextButton(
            onPressed: _saving || _title.text.trim().isEmpty ? null : _save,
            child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2)) : const Text('Save'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          TextField(
            controller: _title,
            maxLength: 200,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Meeting title', hintText: 'E.g. Technical Architecture Review'),
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: const Text('Start'),
            subtitle: Text(f.format(_start)),
            onTap: () async {
              final v = await _pickDateTime(_start);
              if (v == null) return;
              setState(() {
                final length = _end.difference(_start);
                _start = v;
                _end = v.add(length.inMinutes > 0 ? length : const Duration(hours: 1));
              });
            },
          ),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: const Text('End'),
            subtitle: Text(f.format(_end)),
            onTap: () async {
              final v = await _pickDateTime(_end);
              if (v != null) setState(() => _end = v);
            },
          ),
          ListTile(contentPadding: EdgeInsets.zero, leading: const Icon(Icons.hourglass_bottom), title: Text('Duration: ${_duration()}')),
          Gap.h8,
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'online', icon: Icon(Icons.videocam_outlined), label: Text('Virtual')),
              ButtonSegment(value: 'in-person', icon: Icon(Icons.location_on_outlined), label: Text('In person')),
            ],
            selected: {_venue},
            onSelectionChanged: (s) => setState(() => _venue = s.first),
          ),
          Gap.h8,
          if (_venue == 'online')
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.link),
              title: Text('Joined in the app'),
              subtitle: Text('Invitees get a card with a Join button that opens the meeting room in ChitChat.'),
            )
          else ...[
            TextField(controller: _place, maxLength: 200, decoration: const InputDecoration(labelText: 'Place', hintText: 'e.g. Head office, boardroom 2')),
            TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Address (optional)')),
            const Text('Invitees can also join the meeting room in the app if they cannot attend in person.'),
          ],
          Gap.h16,
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.people_outline),
            title: Text(_participants.isEmpty ? 'Participants' : '${_participants.length} participant${_participants.length == 1 ? '' : 's'}'),
            subtitle: Text(
              _participants.isEmpty ? 'Tap to pick from your contacts' : _participants.take(4).map((u) => (names[u] ?? 'Contact').split(' ').first).join(', ') + (_participants.length > 4 ? ' +${_participants.length - 4} more' : ''),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () async {
              final picked = await pickContacts(context, title: 'Participants', initial: _participants);
              if (picked != null) setState(() => _participants = picked);
            },
          ),
          TextField(controller: _notes, maxLength: 2000, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          Gap.h8,
          const ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.notifications_active_outlined),
            title: Text('Reminders'),
            subtitle: Text("Each participant's phone reminds them 1 hr, 30 min, 15 min and 10 min before the start, once the app has received the invite."),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../chats/screens/location_picker_screen.dart';
import '../../chats/widgets/location_card.dart';
import '../data/meeting_repository.dart';
import '../data/repeat_rule.dart';
import '../widgets/repeat_picker.dart';
import '../widgets/meeting_share.dart';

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

  /// Start now (instant meeting): the server sets the start; the length stays.
  bool _instant = false;

  /// Guests from the web with the access code, through the waiting room.
  bool _guests = false;

  /// How the meeting repeats (null: once).
  RepeatRule? _repeat;
  /// The meeting place picked on the map (null: typed in only).
  double? _lat;
  double? _lng;

  Future<void> _pickPlace() async {
    const picker = LocationPickerScreen(
      title: 'Meeting place',
      useLabel: 'Use this place',
      currentLabel: 'Use where I am now',
    );
    final p = usesModalSheets(context)
        ? await showModalScreen<PickedPlace>(context, picker)
        : await Navigator.of(context).push<PickedPlace>(
            MaterialPageRoute(fullscreenDialog: true, builder: (_) => picker),
          );
    if (p == null || !mounted) return;
    setState(() {
      _place.text = p.name;
      _address.text = p.address == p.name ? '' : p.address;
      _lat = p.lat;
      _lng = p.lng;
    });
  }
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
    final online = _venue == 'online';
    if (_participants.isEmpty && !(online && (_guests || _instant)) && widget.chatId == null) {
      showSnack(context, 'Pick at least one participant, or allow guests.', error: true);
      return;
    }
    // Repeating: the first meeting is the first chosen day at this time.
    final repeat = _instant && online ? null : _repeat;
    var start = _start;
    var end = _end;
    if (repeat != null) {
      final first = repeat.firstFrom(_start);
      if (first == null) {
        showSnack(context, 'No meeting falls before the end date.', error: true);
        return;
      }
      end = first.add(_end.difference(_start));
      start = first;
    }
    setState(() => _saving = true);
    final router = GoRouter.of(context);
    try {
      final id = await ref.read(meetingRepositoryProvider).create(
            title: title,
            invitees: _participants,
            startsAt: start,
            endsAt: end,
            type: _venue,
            locationName: _venue == 'in-person' ? _place.text.trim() : null,
            locationAddress: _venue == 'in-person' ? _address.text.trim() : null,
            lat: _venue == 'in-person' ? _lat : null,
            lng: _venue == 'in-person' ? _lng : null,
            notes: _notes.text.trim(),
            chatId: widget.chatId,
            guestAccess: online && _guests,
            instant: online && _instant,
            repeat: repeat,
          );
      router.pushReplacement(Routes.meeting(id));
      // Start now: the meeting opens in the browser straight away.
      if (_venue == 'online' && _instant && mounted) await openMeetingInBrowser(context, ref, id);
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
          if (_venue == 'online')
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.bolt_outlined),
              value: _instant,
              title: const Text('Start now'),
              subtitle: Text('Starts as soon as you save and lasts ${_duration()}.'),
              onChanged: (v) => setState(() => _instant = v),
            ),
          if (!(_instant && _venue == 'online'))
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
          if (!(_instant && _venue == 'online')) ...[
            Gap.h8,
            RepeatPicker(value: _repeat, start: _start, onChanged: (r) => setState(() => _repeat = r)),
            Gap.h16,
          ] else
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
          if (_venue == 'online') ...[
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.link),
              title: Text('Runs in the web browser'),
              subtitle: Text('Invitees get a card with a Join button that opens the meeting in their browser, signed in with their ChitChat account.'),
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.person_add_alt_outlined),
              value: _guests,
              title: const Text('Allow guests'),
              subtitle: const Text('People without ChitChat can ask to join from the web with the access code. You admit them from the waiting room.'),
              onChanged: (v) => setState(() => _guests = v),
            ),
          ]
          else ...[
            if (_lat != null && _lng != null) ...[
              LocationCard(
                lat: _lat!,
                lng: _lng!,
                name: _place.text.trim().isEmpty ? 'Meeting place' : _place.text.trim(),
                address: _address.text.trim(),
                width: double.infinity,
                mapHeight: 160,
              ),
              Row(children: [
                TextButton.icon(
                  onPressed: _pickPlace,
                  icon: const Icon(Icons.edit_location_alt_outlined),
                  label: const Text('Change'),
                ),
                TextButton.icon(
                  onPressed: () => setState(() {
                    _lat = null;
                    _lng = null;
                  }),
                  icon: const Icon(Icons.location_off_outlined),
                  label: const Text('Remove map pin'),
                ),
              ]),
            ] else
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OutlinedButton.icon(
                  onPressed: _pickPlace,
                  icon: const Icon(Icons.map_outlined),
                  label: const Text('Choose on map'),
                ),
              ),
            TextField(controller: _place, maxLength: 200, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Place', hintText: 'e.g. Head office, boardroom 2')),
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
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.notifications_active_outlined),
            title: const Text('Reminders'),
            subtitle: Text(
              'ChitChat Calendar reminds you and every participant 1 hr, 30, 15, 10, 5 and 2 min before, and when it starts'
              '${_repeat != null && !(_instant && _venue == 'online') ? ', for every meeting in the series.' : '.'}',
            ),
          ),
        ],
      ),
    );
  }
}

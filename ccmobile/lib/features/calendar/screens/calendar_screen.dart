import 'package:share_plus/share_plus.dart';
import 'package:flutter/services.dart';
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/swipe_delete.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../data/meeting_repository.dart';
import '../widgets/meeting_share.dart';
import '../../../core/widgets/app_sheet.dart';

bool _sameDay(DateTime a, DateTime b) => a.year == b.year && a.month == b.month && a.day == b.day;

/// The Calendar tab (RN CalenderScreen): month view with the selected day's
/// meetings and reminders, a Past list, and a "+" for meetings / reminders.
class CalendarScreen extends ConsumerStatefulWidget {
  const CalendarScreen({super.key});

  @override
  ConsumerState<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends ConsumerState<CalendarScreen> {
  DateTime _selected = DateTime.now();
  DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);
  String _query = '';
  bool _searching = false;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    // Keeps LIVE badges and past/upcoming splits current.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final meetings = ref.watch(meetingsProvider);
    final reminders = ref.watch(remindersProvider);
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: _searching
              ? TextField(
                  autofocus: true,
                  decoration: const InputDecoration(hintText: 'Search meetings', filled: false, border: InputBorder.none),
                  onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
                )
              : const Text('Calendar'),
          actions: [
            Builder(
              builder: (c) => IconButton(
                tooltip: 'New',
                icon: const Icon(Icons.add_rounded),
                onPressed: () {
                  GlassAnchor.set(anchorOf(c));
                  _add();
                },
              ),
            ),
            IconButton(
              tooltip: _searching ? 'Close search' : 'Search',
              icon: Icon(_searching ? Icons.close : Icons.search),
              onPressed: () => setState(() {
                _searching = !_searching;
                _query = '';
              }),
            ),
          ],
          bottom: const TabBar(tabs: [Tab(text: 'Upcoming'), Tab(text: 'Past')]),
        ),
        body: AsyncValueView(
          value: meetings,
          onRetry: () => ref.invalidate(meetingsProvider),
          data: (all) {
            final filtered = _query.isEmpty ? all : all.where((m) => m.title.toLowerCase().contains(_query)).toList();
            return TabBarView(children: [
              _searching && _query.isNotEmpty
                  ? _MeetingList(meetings: filtered.where((m) => !m.isPast()).toList(), empty: 'No upcoming meetings match')
                  : _upcoming(filtered, reminders),
              _past(filtered),
            ]);
          },
        ),
      ),
    );
  }

  Widget _upcoming(List<Meeting> all, List<Reminder> reminders) {
    final dayMeetings = all.where((m) => _sameDay(m.startsAt, _selected)).toList();
    final dayReminders = reminders.where((r) => _sameDay(r.at, _selected)).toList()..sort((a, b) => a.at.compareTo(b.at));
    final marked = {
      for (final m in all) DateTime(m.startsAt.year, m.startsAt.month, m.startsAt.day),
      for (final r in reminders) DateTime(r.at.year, r.at.month, r.at.day),
    };
    final today = DateTime.now();
    return ListView(
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        _MonthGrid(
          month: _month,
          selected: _selected,
          marked: marked,
          onMonth: (m) => setState(() => _month = m),
          onDay: (d) => setState(() {
            _selected = d;
            _month = DateTime(d.year, d.month);
          }),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.xs),
          child: Row(children: [
            Expanded(
              child: Text(
                _sameDay(_selected, today) ? 'Today' : DateFormat.yMMMMEEEEd().format(_selected),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (!_sameDay(_selected, today))
              TextButton(
                onPressed: () => setState(() {
                  _selected = today;
                  _month = DateTime(today.year, today.month);
                }),
                child: const Text('Today'),
              ),
          ]),
        ),
        if (dayMeetings.isEmpty && dayReminders.isEmpty)
          const Padding(
            padding: EdgeInsets.all(Gap.xl),
            child: Column(children: [
              Icon(Icons.event_outlined, size: 36),
              Gap.h8,
              Text('No meetings or reminders on this day'),
            ]),
          ),
        for (final m in dayMeetings) _MeetingTile(meeting: m),
        for (final r in dayReminders)
          SwipeToDelete(
            key: ValueKey(r.id),
            onDelete: () => ref.read(remindersProvider.notifier).remove(r.id),
            child: ListTile(
              leading: const CircleAvatar(backgroundColor: Color(0x26F59E0B), child: Icon(Icons.notifications, color: AppColors.warning)),
              title: Text(r.title),
              subtitle: Text('${DateFormat.jm().format(r.at)}${r.note.isNotEmpty ? ' · ${r.note}' : ''}'),
            ),
          ),
      ],
    );
  }

  Widget _past(List<Meeting> all) {
    final past = all.where((m) => m.isPast() && m.startsAt.year == _month.year && m.startsAt.month == _month.month).toList().reversed.toList();
    return Column(children: [
      _MonthNav(month: _month, onMonth: (m) => setState(() => _month = m)),
      Expanded(child: _MeetingList(meetings: past, empty: 'No meetings in ${DateFormat.yMMMM().format(_month)}')),
    ]);
  }

  Future<void> _add() async {
    final choice = await showChoiceSheet<String>(
      context,
      choices: const [
        Choice('meeting', 'New meeting', icon: Icons.groups_outlined),
        Choice('reminder', 'New reminder', icon: Icons.notifications_outlined),
      ],
    );
    if (!mounted) return;
    if (choice == 'meeting') context.push(Routes.newMeeting);
    if (choice == 'reminder') await _newReminder();
  }

  Future<void> _newReminder() async {
    final result = await showAppSheet<({String title, String note, DateTime at})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _ReminderSheet(),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(remindersProvider.notifier).add(title: result.title, note: result.note, at: result.at);
      if (mounted) showSnack(context, 'Reminder set for ${DateFormat.MMMd().add_jm().format(result.at)}');
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }
}

class _MeetingList extends StatelessWidget {
  const _MeetingList({required this.meetings, required this.empty});

  final List<Meeting> meetings;
  final String empty;

  @override
  Widget build(BuildContext context) => meetings.isEmpty
      ? EmptyState(icon: Icons.event_outlined, title: empty)
      : ListView(padding: const EdgeInsets.only(bottom: 96), children: [for (final m in meetings) _MeetingTile(meeting: m)]);
}

class _MeetingTile extends ConsumerWidget {
  const _MeetingTile({required this.meeting});

  final Meeting meeting;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(currentUidProvider);
    final live = meeting.isLive();
    final past = meeting.isPast();
    final time = DateFormat.jm();
    return Opacity(
      opacity: past ? 0.55 : 1,
      child: ListTile(
        leading: Container(width: 4, height: 40, color: live ? AppColors.success : Theme.of(context).colorScheme.primary),
        title: Row(children: [
          Flexible(child: Text(meeting.title, maxLines: 1, overflow: TextOverflow.ellipsis)),
          if (meeting.repeats && !meeting.seriesStopped) ...[
            Gap.w4,
            Tooltip(message: meeting.repeatLabel ?? 'Repeats', child: Icon(Icons.event_repeat_rounded, size: 16, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
          if (live) ...[Gap.w8, const _Badge('LIVE', AppColors.success)],
          if (meeting.organizerId == me) ...[Gap.w8, _Badge('Organizer', Theme.of(context).colorScheme.primary)],
        ]),
        subtitle: Text(
          '${DateFormat.MMMd().format(meeting.startsAt)} · ${time.format(meeting.startsAt)} – ${time.format(meeting.endsAt)}'
          '${meeting.inPerson && meeting.locationName != null ? ' · ${meeting.locationName}' : ''}',
        ),
        trailing: live && !meeting.inPerson ? FilledButton(onPressed: () => openMeetingInBrowser(context, ref, meeting.id), child: const Text('Join')) : null,
        onTap: () => context.push(Routes.meeting(meeting.id)),
        onLongPress: () => _menu(context, ref, me),
      ),
    );
  }

  Future<void> _menu(BuildContext context, WidgetRef ref, String? me) async {
    final v = await showChoiceSheet<String>(context, anchor: anchorOf(context), choices: [
      Choice('open', 'Open', icon: Icons.open_in_new_rounded),
      if (meeting.isLive() && !meeting.inPerson) const Choice('join', 'Join in browser', icon: Icons.open_in_browser_rounded),
      if (!meeting.inPerson) const Choice('copy', 'Copy invitation', icon: Icons.link_rounded),
      if (!meeting.inPerson) const Choice('share', 'Share invite', icon: Icons.ios_share_rounded),
      if (meeting.organizerId == me && !meeting.isPast()) const Choice('end', 'End meeting', icon: Icons.stop_circle_outlined, destructive: true),
    ]);
    if (!context.mounted || v == null) return;
    switch (v) {
      case 'open':
        context.push(Routes.meeting(meeting.id));
      case 'join':
        await openMeetingInBrowser(context, ref, meeting.id);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: meeting.invitation));
        if (context.mounted) showSnack(context, 'Link copied');
      case 'share':
        await SharePlus.instance.share(ShareParams(text: meeting.invitation));
      case 'end':
        if (await confirm(context, title: 'End meeting for everyone?', confirmLabel: 'End', destructive: true) && context.mounted) {
          await runWithProgress(context, () => ref.read(functionsApiProvider).endMeeting(meeting.id));
        }
    }
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.text, this.color);

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
        child: Text(text, style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      );
}

class _MonthNav extends StatelessWidget {
  const _MonthNav({required this.month, required this.onMonth});

  final DateTime month;
  final ValueChanged<DateTime> onMonth;

  @override
  Widget build(BuildContext context) => Row(children: [
        IconButton(tooltip: 'Previous month', icon: const Icon(Icons.chevron_left), onPressed: () => onMonth(DateTime(month.year, month.month - 1))),
        Expanded(child: Text(DateFormat.yMMMM().format(month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(tooltip: 'Next month', icon: const Icon(Icons.chevron_right), onPressed: () => onMonth(DateTime(month.year, month.month + 1))),
      ]);
}

/// Monday-first month grid with dots on days that have events.
class _MonthGrid extends StatelessWidget {
  const _MonthGrid({required this.month, required this.selected, required this.marked, required this.onMonth, required this.onDay});

  final DateTime month;
  final DateTime selected;
  final Set<DateTime> marked;
  final ValueChanged<DateTime> onMonth;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final first = DateTime(month.year, month.month);
    final lead = first.weekday - 1; // Monday = 0
    final days = DateTime(month.year, month.month + 1, 0).day;
    final cells = [for (var i = 0; i < lead; i++) null, for (var d = 1; d <= days; d++) DateTime(month.year, month.month, d)];
    while (cells.length % 7 != 0) {
      cells.add(null);
    }
    final today = DateTime.now();
    return Card(
      margin: const EdgeInsets.fromLTRB(Gap.lg, Gap.md, Gap.lg, 0),
      child: Padding(
        padding: const EdgeInsets.all(Gap.sm),
        child: Column(children: [
          _MonthNav(month: month, onMonth: onMonth),
          Row(children: [
            for (final l in const ['M', 'T', 'W', 'T', 'F', 'S', 'S'])
              Expanded(child: Center(child: Text(l, style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600)))),
          ]),
          Gap.h4,
          for (var row = 0; row < cells.length / 7; row++)
            Row(children: [
              for (final day in cells.sublist(row * 7, row * 7 + 7))
                Expanded(
                  child: day == null
                      ? const SizedBox(height: 44)
                      : InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => onDay(day),
                          child: SizedBox(
                            height: 44,
                            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                              Container(
                                width: 32,
                                height: 32,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: _sameDay(day, selected) ? scheme.primary : null,
                                  border: _sameDay(day, today) && !_sameDay(day, selected) ? Border.all(color: scheme.primary, width: 1.5) : null,
                                ),
                                child: Text(
                                  '${day.day}',
                                  style: TextStyle(color: _sameDay(day, selected) ? scheme.onPrimary : (_sameDay(day, today) ? scheme.primary : null)),
                                ),
                              ),
                              Container(
                                width: 5,
                                height: 5,
                                margin: const EdgeInsets.only(top: 2),
                                decoration: BoxDecoration(shape: BoxShape.circle, color: marked.contains(day) ? scheme.primary : Colors.transparent),
                              ),
                            ]),
                          ),
                        ),
                ),
            ]),
        ]),
      ),
    );
  }
}

const _presets = [('In 30 min', 30), ('In 1 hour', 60), ('In 3 hours', 180), ('Tomorrow 9 AM', -1)];

class _ReminderSheet extends StatefulWidget {
  const _ReminderSheet();

  @override
  State<_ReminderSheet> createState() => _ReminderSheetState();
}

class _ReminderSheetState extends State<_ReminderSheet> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  DateTime _at = () {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, n.hour + 1);
  }();

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime _preset(int minutes) {
    if (minutes > 0) return DateTime.now().add(Duration(minutes: minutes));
    final n = DateTime.now().add(const Duration(days: 1));
    return DateTime(n.year, n.month, n.day, 9);
  }

  Future<void> _pick() async {
    final v = await pickDateTime(context, initial: _at, first: DateTime.now());
    if (v != null && mounted) setState(() => _at = v);
  }

  @override
  Widget build(BuildContext context) {
    final valid = _title.text.trim().isNotEmpty && _at.isAfter(DateTime.now());
    return Padding(
      padding: EdgeInsets.only(left: Gap.lg, right: Gap.lg, bottom: MediaQuery.of(context).viewInsets.bottom + Gap.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('New reminder', style: Theme.of(context).textTheme.titleLarge),
          const Text('A personal reminder on this phone'),
          Gap.h16,
          TextField(
            controller: _title,
            autofocus: true,
            maxLength: 120,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(labelText: 'Reminder', hintText: 'e.g. Fetch child from school'),
          ),
          TextField(controller: _note, maxLength: 300, maxLines: 2, decoration: const InputDecoration(labelText: 'Note (optional)', hintText: 'Add any notes…')),
          Wrap(spacing: Gap.sm, children: [
            for (final (label, minutes) in _presets) ActionChip(label: Text(label), onPressed: () => setState(() => _at = _preset(minutes))),
          ]),
          Gap.h8,
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.schedule),
            title: Text(DateFormat.yMMMEd().add_jm().format(_at)),
            trailing: const Icon(Icons.edit_outlined),
            onTap: _pick,
          ),
          if (!_at.isAfter(DateTime.now()))
            Text('The time is in the past. Pick a future time.', style: TextStyle(color: Theme.of(context).colorScheme.error)),
          Gap.h8,
          FilledButton(
            onPressed: valid ? () => Navigator.pop(context, (title: _title.text.trim(), note: _note.text.trim(), at: _at)) : null,
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }
}

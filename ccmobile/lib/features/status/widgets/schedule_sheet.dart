import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';

/// Earliest and latest time a status can be scheduled for (the latest is
/// the limit in firestore.rules).
const kMinScheduleLead = Duration(minutes: 2);
const kMaxScheduleLead = Duration(days: 30);

/// "Today, 18:30", "Tomorrow, 08:00" or "Mon 3 Jun, 09:00".
String scheduleLabel(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  final today = DateTime(n.year, n.month, n.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = day.difference(today).inDays;
  final time = DateFormat.Hm().format(at);
  if (diff == 0) return 'Today, $time';
  if (diff == 1) return 'Tomorrow, $time';
  return '${DateFormat('EEE d MMM').format(at)}, $time';
}

/// Why [at] cannot be used, or null when it can.
String? scheduleProblem(DateTime at, {DateTime? now}) {
  final n = now ?? DateTime.now();
  if (at.isBefore(n.add(kMinScheduleLead))) return 'Pick a time at least 2 minutes from now.';
  if (at.isAfter(n.add(kMaxScheduleLead))) return 'You can schedule up to 30 days ahead.';
  return null;
}

/// Quick picks that are still in the future: in an hour, this evening
/// (18:00), tomorrow morning (08:00).
List<({String label, DateTime at})> quickScheduleTimes({DateTime? now}) {
  final n = now ?? DateTime.now();
  final out = <({String label, DateTime at})>[
    (label: 'In 1 hour', at: DateTime(n.year, n.month, n.day, n.hour + 1, n.minute)),
  ];
  final evening = DateTime(n.year, n.month, n.day, 18);
  if (evening.isAfter(n.add(const Duration(hours: 1, minutes: 5)))) out.add((label: 'This evening', at: evening));
  out.add((label: 'Tomorrow morning', at: DateTime(n.year, n.month, n.day + 1, 8)));
  return out;
}

/// "Post later": pick when the status goes up (it then stays 24 hours).
/// Returns the chosen time, or null.
Future<DateTime?> showScheduleSheet(BuildContext context, {DateTime? initial, String confirmLabel = 'Schedule'}) =>
    showAppSheet<DateTime>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ScheduleSheet(initial: initial, confirmLabel: confirmLabel),
    );

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({this.initial, required this.confirmLabel});
  final DateTime? initial;
  final String confirmLabel;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
  late DateTime _at = widget.initial ?? quickScheduleTimes().first.at;

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _at.isBefore(now) ? now : _at,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(kMaxScheduleLead),
    );
    if (d == null || !mounted) return;
    setState(() => _at = DateTime(d.year, d.month, d.day, _at.hour, _at.minute));
  }

  Future<void> _pickTime() async {
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_at));
    if (t == null || !mounted) return;
    setState(() => _at = DateTime(_at.year, _at.month, _at.day, t.hour, t.minute));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final problem = scheduleProblem(_at);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Post later', style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            Gap.h4,
            Text(
              'Your status goes up at this time and stays for 24 hours.',
              style: theme.textTheme.bodySmall,
              textAlign: TextAlign.center,
            ),
            Gap.h16,
            Container(
              padding: const EdgeInsets.symmetric(horizontal: Gap.lg, vertical: Gap.lg),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(Radii.lg),
                border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
              ),
              child: Row(children: [
                Icon(Icons.schedule_rounded, color: scheme.primary),
                Gap.w12,
                Expanded(
                  child: Text(
                    scheduleLabel(_at),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ]),
            ),
            Gap.h12,
            Wrap(spacing: Gap.sm, runSpacing: Gap.sm, children: [
              for (final q in quickScheduleTimes())
                ActionChip(label: Text(q.label), onPressed: () => setState(() => _at = q.at)),
            ]),
            Gap.h12,
            Row(children: [
              Expanded(
                child: OutlinedButton.icon(onPressed: _pickDate, icon: const Icon(Icons.calendar_today_outlined, size: 18), label: const Text('Date')),
              ),
              Gap.w12,
              Expanded(
                child: OutlinedButton.icon(onPressed: _pickTime, icon: const Icon(Icons.access_time_rounded, size: 18), label: const Text('Time')),
              ),
            ]),
            if (problem != null) ...[
              Gap.h8,
              Text(problem, style: TextStyle(color: scheme.error, fontSize: 13), textAlign: TextAlign.center),
            ],
            Gap.h16,
            FilledButton(
              onPressed: problem == null ? () => Navigator.pop(context, _at) : null,
              child: Text(widget.confirmLabel),
            ),
          ],
        ),
      ),
    );
  }
}

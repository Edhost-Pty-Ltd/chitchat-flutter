import 'dart:async';
import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/utils/formatters.dart';
import '../../profile/providers/display_name.dart';

/// A ChitChat Calendar card (functions calendar_bot.ts postCalendarCard):
/// a personal reminder (kind reminder) or a task list's progress before it
/// ends (kind tasks), with a live countdown.
class ReminderCard extends ConsumerStatefulWidget {
  const ReminderCard({super.key, required this.card});
  final Map<String, dynamic> card;
  @override
  ConsumerState<ReminderCard> createState() => _ReminderCardState();
}

class _ReminderCardState extends ConsumerState<ReminderCard> {
  Timer? _tick;

  DateTime? get _at {
    final v = widget.card['startsAt'];
    return v is num ? DateTime.fromMillisecondsSinceEpoch(v.toInt()) : null;
  }

  @override
  void initState() {
    super.initState();
    final at = _at;
    // Ticks only while it counts down (the last day).
    if (at != null && at.isAfter(DateTime.now()) && at.difference(DateTime.now()) < const Duration(hours: 24)) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        if (!DateTime.now().isBefore(at)) _tick?.cancel();
        setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  static String _hms(Duration d) {
    if (d.inDays >= 1) return '${d.inDays}d ${d.inHours.remainder(24)}h';
    final h = d.inHours.toString().padLeft(2, '0');
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.card;
    final brand = ref.watch(brandProvider);
    final me = ref.watch(currentUidProvider) ?? '';
    final dark = Theme.of(context).brightness == Brightness.dark;
    final tasks = c['kind'] == 'tasks';
    final title = (c['title'] as String?)?.trim().isNotEmpty == true ? c['title'] as String : (tasks ? 'Tasks' : 'Reminder');
    final note = (c['note'] as String?)?.trim() ?? '';
    final at = _at;
    final now = DateTime.now();
    final left = at?.difference(now) ?? Duration.zero;
    final over = at == null || !now.isBefore(at);
    final minutes = (c['minutes'] as num?)?.toInt();
    final done = (c['done'] as num?)?.toInt() ?? 0;
    final total = (c['total'] as num?)?.toInt() ?? 0;
    final pct = total == 0 ? 0.0 : done / total;
    final doneItems = [for (final i in (c['doneItems'] as List?) ?? const []) '$i'];
    final leftItems = [for (final i in (c['leftItems'] as List?) ?? const []) '$i'];
    final createdBy = c['createdBy'] as String?;
    final chatId = c['chatId'] as String?;
    final mine = createdBy == me;
    final from = createdBy == null || mine ? null : ref.watch(displayNameProvider(createdBy));

    final g1 = brand.primary;
    final g2 = Color.lerp(brand.primary, brand.accent, 0.85)!;
    final surface = dark ? const Color(0xFF1B2230) : Colors.white;
    final ink = dark ? Colors.white : const Color(0xFF101828);
    final soft = dark ? Colors.white60 : const Color(0xFF667085);
    const red = Color(0xFFE53935);

    final pill = minutes == 0 || over
        ? "🔔 Time's up"
        : '⏰ ${minutes != null && minutes < 60 ? 'In $minutes min' : 'In ${_hms(left)}'}';
    final kindLine = tasks ? (mine ? 'Your task list' : 'Task list · from ${from ?? 'someone'}') : 'Personal reminder';

    Widget chip(String text, bool isDone) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: isDone ? g1.withValues(alpha: 0.10) : (dark ? Colors.white10 : const Color(0xFFF2F4F7)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(isDone ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded, size: 14, color: isDone ? g1 : soft),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: isDone ? soft : ink,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  decoration: isDone ? TextDecoration.lineThrough : null,
                  decorationColor: soft,
                ),
              ),
            ),
          ]),
        );

    return Container(
      width: math.min(290.0, MediaQuery.sizeOf(context).width * 0.74),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: g1.withValues(alpha: dark ? 0.25 : 0.18), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        // ── Header ──
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 16),
          decoration: BoxDecoration(gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [g1, g2])),
          child: Stack(children: [
            Positioned(
              right: -30,
              top: -40,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 18)),
              ),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 50,
                height: 50,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 8, offset: Offset(0, 3))],
                ),
                child: Icon(tasks ? Icons.checklist_rounded : Icons.alarm_rounded, color: g1, size: 27),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
                    child: Text(pill, style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(height: 6),
                  Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 4),
                  Text(kindLine, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
          ]),
        ),
        // ── Body ──
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // Countdown.
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
              decoration: BoxDecoration(color: (over ? red : g1).withValues(alpha: dark ? 0.16 : 0.07), borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(over ? Icons.notifications_active_rounded : Icons.hourglass_top_rounded, size: 16, color: over ? red : g1),
                  const SizedBox(width: 6),
                  Text(
                    over ? (tasks ? 'Ended' : "It's time") : (tasks ? 'Ends in' : 'Due in'),
                    style: TextStyle(color: soft, fontSize: 13),
                  ),
                  const Spacer(),
                  if (!over)
                    Text(
                      _hms(left),
                      style: TextStyle(color: ink, fontSize: 18, fontWeight: FontWeight.w900, fontFeatures: const [FontFeature.tabularFigures()]),
                    ),
                ]),
                if (!over && left < const Duration(hours: 1)) ...[
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: (1 - left.inSeconds / 3600).clamp(0.0, 1.0),
                      minHeight: 5,
                      backgroundColor: g1.withValues(alpha: 0.12),
                      color: left < const Duration(minutes: 5) ? red : g1,
                    ),
                  ),
                ],
              ]),
            ),
            if (at != null) ...[
              const SizedBox(height: 10),
              Row(children: [
                Icon(Icons.schedule_rounded, size: 16, color: g1),
                const SizedBox(width: 8),
                Text('${daySeparator(at)} · ${timeOfDay(at)}', style: TextStyle(color: ink, fontSize: 13.5, fontWeight: FontWeight.w500)),
              ]),
            ],
            if (note.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Icon(Icons.sticky_note_2_outlined, size: 16, color: g1),
                const SizedBox(width: 8),
                Expanded(child: Text(note, style: TextStyle(color: ink, fontSize: 13.5, height: 1.3))),
              ]),
            ],
            if (tasks) ...[
              const SizedBox(height: 12),
              Row(children: [
                Text('$done of $total done', style: TextStyle(color: ink, fontWeight: FontWeight.w700, fontSize: 13.5)),
                const Spacer(),
                Text('${(pct * 100).round()}%', style: TextStyle(color: g1, fontWeight: FontWeight.w900, fontSize: 13.5)),
              ]),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: pct, minHeight: 6, color: g1, backgroundColor: g1.withValues(alpha: 0.12)),
              ),
              if (leftItems.isNotEmpty || doneItems.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final t in leftItems.take(8)) chip(t, false),
                  for (final t in doneItems.take(8)) chip(t, true),
                ]),
              ],
              if (chatId != null) ...[
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: DecoratedBox(
                    decoration: BoxDecoration(gradient: LinearGradient(colors: [g1, g2]), borderRadius: BorderRadius.circular(12)),
                    child: TextButton.icon(
                      style: TextButton.styleFrom(foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                      onPressed: () => context.push(Routes.chat(chatId)),
                      icon: const Icon(Icons.checklist_rounded, size: 18),
                      label: Text(over ? 'Open chat' : 'Open tasks', style: const TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
              ],
            ],
          ]),
        ),
      ]),
    );
  }
}

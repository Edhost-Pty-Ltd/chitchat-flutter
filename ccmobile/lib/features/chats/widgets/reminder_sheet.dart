import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/chat_models.dart';

/// The reminder colours: violet into indigo, like a calendar alarm.
const _violet = Color(0xFF8B5CF6);
const _indigo = Color(0xFF6366F1);

String _when(DateTime at) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final time = DateFormat.jm().format(at);
  if (day == today) return 'Today · $time';
  if (day == today.add(const Duration(days: 1))) return 'Tomorrow · $time';
  if (day.difference(today).inDays < 7) return '${DateFormat.EEEE().format(at)} · $time';
  return '${DateFormat.MMMEd().format(at)} · $time';
}

String _countdown(DateTime at) {
  final d = at.difference(DateTime.now());
  if (d.isNegative) return 'Done';
  if (d.inMinutes < 1) return 'Now';
  if (d.inMinutes < 60) return 'in ${d.inMinutes} min';
  if (d.inHours < 24) {
    final m = d.inMinutes.remainder(60);
    return m == 0 ? 'in ${d.inHours} h' : 'in ${d.inHours} h ${m} min';
  }
  final days = (d.inHours / 24).round();
  return days == 1 ? 'in 1 day' : 'in $days days';
}

// ─────────────────────────────────────────────────────────────────────────────
// Create
// ─────────────────────────────────────────────────────────────────────────────

/// "+" → Reminder: what, when, and who gets reminded. Pops with the result.
class ReminderSheet extends StatefulWidget {
  const ReminderSheet({super.key, required this.isGroup});
  final bool isGroup;

  @override
  State<ReminderSheet> createState() => _ReminderSheetState();
}

class _Preset {
  const _Preset(this.label, this.icon, this.at);
  final String label;
  final IconData icon;
  final DateTime at;
}

class _ReminderSheetState extends State<ReminderSheet> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  late final List<_Preset> _presets = _buildPresets();
  DateTime? _at;
  int? _preset;
  bool _everyone = true;

  static List<_Preset> _buildPresets() {
    final now = DateTime.now();
    DateTime at(DateTime d, int h) => DateTime(d.year, d.month, d.day, h);
    final tomorrow = now.add(const Duration(days: 1));
    final evening = at(now, 18);
    final monday = now.add(Duration(days: (DateTime.monday - now.weekday + 7) % 7 == 0 ? 7 : (DateTime.monday - now.weekday + 7) % 7));
    final inHour = now.add(const Duration(hours: 1));
    return [
      _Preset('In 1 hour', Ionicons.timerOutline, DateTime(inHour.year, inHour.month, inHour.day, inHour.hour, inHour.minute)),
      if (evening.isAfter(now.add(const Duration(minutes: 30)))) _Preset('This evening', Ionicons.moonOutline, evening),
      _Preset('Tomorrow morning', Ionicons.sunnyOutline, at(tomorrow, 9)),
      _Preset('Next Monday', Ionicons.calendarOutline, at(monday, 9)),
    ];
  }

  @override
  void initState() {
    super.initState();
    _preset = 0;
    _at = _presets.first.at;
    _title.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final start = _at ?? now.add(const Duration(hours: 1));
    final day = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
    if (time == null || !mounted) return;
    final at = DateTime(day.year, day.month, day.day, time.hour, time.minute);
    if (!at.isAfter(DateTime.now())) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('Pick a time in the future')));
      return;
    }
    setState(() {
      _at = at;
      _preset = null;
    });
  }

  bool get _ready => _title.text.trim().isNotEmpty && (_at?.isAfter(DateTime.now()) ?? false);

  void _save() {
    if (!_ready) return;
    HapticFeedback.mediumImpact();
    Navigator.pop(context, (title: _title.text.trim(), note: _note.text.trim(), at: _at!, everyone: _everyone));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final card = dark ? const Color(0xFF1E1F24) : Colors.white;
    final field = dark ? const Color(0xFF2A2B31) : const Color(0xFFF3F2F7);
    final muted = theme.colorScheme.onSurfaceVariant;
    final bottom = MediaQuery.viewInsetsOf(context).bottom;

    InputDecoration deco(String hint, IconData icon) => InputDecoration(
          hintText: hint,
          prefixIcon: Icon(icon, size: 20, color: muted),
          filled: true,
          fillColor: field,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: const BorderSide(color: _violet, width: 1.5),
          ),
        );

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: Container(
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(24),
        ),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 38,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(color: muted.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(2)),
                ),
              ),
              // Header
              Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(colors: [_violet, _indigo], begin: Alignment.topLeft, end: Alignment.bottomRight),
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [BoxShadow(color: _violet.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6))],
                  ),
                  child: const Icon(Ionicons.alarm, color: Colors.white, size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('New reminder', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                    Text(
                      _everyone
                          ? (widget.isGroup ? 'Everyone in this group gets reminded' : 'You both get reminded')
                          : 'Only you get reminded',
                      style: TextStyle(color: muted, fontSize: 13),
                    ),
                  ]),
                ),
              ]),
              const SizedBox(height: 20),
              TextField(
                controller: _title,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                maxLength: 200,
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _save(),
                decoration: deco('What should we remember?', Ionicons.createOutline).copyWith(counterText: ''),
              ),
              const SizedBox(height: 18),
              Text('WHEN', style: TextStyle(color: muted, fontSize: 11.5, fontWeight: FontWeight.w700, letterSpacing: 1)),
              const SizedBox(height: 10),
              Wrap(spacing: 8, runSpacing: 8, children: [
                for (var i = 0; i < _presets.length; i++)
                  _Chip(
                    label: _presets[i].label,
                    icon: _presets[i].icon,
                    selected: _preset == i,
                    onTap: () => setState(() {
                      _preset = i;
                      _at = _presets[i].at;
                    }),
                  ),
                _Chip(
                  label: _preset == null && _at != null ? DateFormat.MMMd().add_jm().format(_at!) : 'Pick date & time',
                  icon: Ionicons.calendarNumberOutline,
                  selected: _preset == null && _at != null,
                  onTap: _pickCustom,
                ),
              ]),
              const SizedBox(height: 16),
              if (_at != null) _WhenPreview(at: _at!),
              const SizedBox(height: 16),
              TextField(
                controller: _note,
                minLines: 1,
                maxLines: 3,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: deco('Add a note (optional)', Ionicons.documentTextOutline).copyWith(counterText: ''),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
                decoration: BoxDecoration(color: field, borderRadius: BorderRadius.circular(14)),
                child: Row(children: [
                  Icon(_everyone ? Ionicons.peopleOutline : Ionicons.personOutline, size: 20, color: muted),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      widget.isGroup ? 'Remind everyone in this group' : 'Remind both of us',
                      style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                    ),
                  ),
                  Switch.adaptive(
                    value: _everyone,
                    activeTrackColor: _violet,
                    onChanged: (v) => setState(() => _everyone = v),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: _ready ? const LinearGradient(colors: [_violet, _indigo]) : null,
                  color: _ready ? null : muted.withValues(alpha: 0.25),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _ready ? _save : null,
                    child: const SizedBox(
                      height: 52,
                      child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                        Icon(Ionicons.notificationsOutline, color: Colors.white, size: 20),
                        SizedBox(width: 8),
                        Text('Set reminder', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFF2A2B31) : const Color(0xFFF3F2F7);
    final fg = selected ? Colors.white : Theme.of(context).colorScheme.onSurface;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            gradient: selected ? const LinearGradient(colors: [_violet, _indigo]) : null,
            color: selected ? null : base,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 6),
            Text(label, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
      ),
    );
  }
}

/// The chosen time, big, with how long until it.
class _WhenPreview extends StatelessWidget {
  const _WhenPreview({required this.at});
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        gradient: LinearGradient(
          colors: [_violet.withValues(alpha: 0.14), _indigo.withValues(alpha: 0.08)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        border: Border.all(color: _violet.withValues(alpha: 0.25)),
      ),
      child: Row(children: [
        _DateBadge(at: at),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_when(at), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('Reminder ${_countdown(at)}', style: const TextStyle(color: _violet, fontSize: 13, fontWeight: FontWeight.w600)),
          ]),
        ),
      ]),
    );
  }
}

/// Calendar-page badge: month on a coloured strip, the day underneath.
class _DateBadge extends StatelessWidget {
  const _DateBadge({required this.at, this.muted = false});
  final DateTime at;
  final bool muted;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: 48,
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF2A2B31) : Colors.white,
        borderRadius: BorderRadius.circular(10),
        boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 2),
          decoration: BoxDecoration(
            gradient: muted ? null : const LinearGradient(colors: [_violet, _indigo]),
            color: muted ? Colors.grey : null,
          ),
          child: Text(
            DateFormat.MMM().format(at).toUpperCase(),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.8),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Text('${at.day}', style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.1)),
        ),
      ]),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Card in the chat
// ─────────────────────────────────────────────────────────────────────────────

/// The reminder in the chat: a gradient header with a live countdown, the
/// title, the date and time, the note, and who gets reminded.
class ChatReminderCard extends StatefulWidget {
  const ChatReminderCard({super.key, required this.message, required this.isMine});
  final ChatMessage message;
  final bool isMine;

  @override
  State<ChatReminderCard> createState() => _ChatReminderCardState();
}

class _ChatReminderCardState extends State<ChatReminderCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // The countdown stays current while the chat is open.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.message.reminder ?? const <String, dynamic>{};
    final rawAt = r['at'];
    final at = rawAt is Timestamp ? rawAt.toDate() : (rawAt is DateTime ? rawAt : null);
    final title = (r['title'] as String?)?.trim().isNotEmpty == true ? r['title'] as String : 'Reminder';
    final note = (r['note'] as String?)?.trim() ?? '';
    final everyone = r['everyone'] != false;
    final done = at == null || at.isBefore(DateTime.now());
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final body = dark ? const Color(0xFF1E1F24) : Colors.white;
    final muted = theme.colorScheme.onSurfaceVariant;
    final gradient = done
        ? LinearGradient(colors: [Colors.grey.shade600, Colors.grey.shade500])
        : const LinearGradient(colors: [_violet, _indigo], begin: Alignment.topLeft, end: Alignment.bottomRight);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 290, minWidth: 240),
      child: Container(
        decoration: BoxDecoration(
          color: body,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: (done ? Colors.black : _violet).withValues(alpha: dark ? 0.35 : 0.18),
              blurRadius: 18,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Header band
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            decoration: BoxDecoration(gradient: gradient),
            child: Row(children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), shape: BoxShape.circle),
                child: Icon(done ? Ionicons.checkmarkDone : Ionicons.alarm, color: Colors.white, size: 18),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'REMINDER',
                  style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.22), borderRadius: BorderRadius.circular(20)),
                child: Text(
                  at == null ? '—' : _countdown(at),
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ]),
          ),
          // Body
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (at != null) ...[_DateBadge(at: at, muted: done), const SizedBox(width: 12)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(
                    title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      height: 1.25,
                      decoration: done ? TextDecoration.lineThrough : null,
                      decorationColor: muted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  if (at != null)
                    Row(children: [
                      Icon(Ionicons.timeOutline, size: 14, color: done ? muted : _violet),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          _when(at),
                          style: TextStyle(color: done ? muted : _violet, fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ]),
                  if (note.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(note, style: TextStyle(color: muted, fontSize: 13, height: 1.35)),
                  ],
                ]),
              ),
            ]),
          ),
          Divider(height: 1, color: muted.withValues(alpha: 0.15)),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 10),
            child: Row(children: [
              Icon(everyone ? Ionicons.peopleOutline : Ionicons.personOutline, size: 14, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  done
                      ? 'Reminder finished'
                      : everyone
                          ? 'ChitChat Calendar will remind everyone'
                          : (widget.isMine ? 'ChitChat Calendar will remind you' : 'Only the sender gets reminded'),
                  style: TextStyle(color: muted, fontSize: 12),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

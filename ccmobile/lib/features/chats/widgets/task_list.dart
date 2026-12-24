import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart' show Timestamp;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../profile/providers/display_name.dart';
import '../data/chat_repository.dart';
import '../domain/chat_models.dart';
import '../providers/chat_providers.dart';
import '../../../core/widgets/app_sheet.dart';

// ─── Task lists ───────────────────────────────────────────────────────────────
// A message of type tasks (functions/src/tasks/tasks.service.ts): a checklist
// anyone in the chat ticks, pinned at the top of the chat until it ends.

/// Typed text with this many commas is offered as a task list.
const kTaskCommaHint = 3;

bool looksLikeTaskList(String text) => ','.allMatches(text).length >= kTaskCommaHint;

/// "Paballo go to shopping, Kgaogelo wants cake, socks, water" -> a title and
/// the items. A long first part is the title and its last word the first item
/// ("... wants cake" -> "cake"); "Title: a, b" splits at the colon. The
/// person checks and edits it before it is sent.
({String title, List<String> items}) parseTaskText(String text) {
  var parts = text.split(RegExp(r'[,\n;]')).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
  var title = '';
  if (parts.isNotEmpty) {
    final first = parts.first;
    final colon = first.indexOf(':');
    if (colon > 0) {
      title = first.substring(0, colon).trim();
      final rest = first.substring(colon + 1).trim();
      parts = [if (rest.isNotEmpty) rest, ...parts.skip(1)];
    } else {
      final words = first.split(RegExp(r'\s+'));
      if (words.length >= 4) {
        title = words.sublist(0, words.length - 1).join(' ');
        parts = [words.last, ...parts.skip(1)];
      }
    }
  }
  final items = [
    for (final p in parts)
      // "..., and powder milk" -> "powder milk"
      p.replaceFirst(RegExp(r'^(and|&)\s+', caseSensitive: false), '').replaceAll(RegExp(r'[.!]+$'), '').trim(),
  ].where((p) => p.isNotEmpty).take(50).toList();
  return (title: title, items: items);
}

/// How long a list stays pinned, the choices in the editor.
const kTaskDurations = <(String, Duration)>[
  ('30 min', Duration(minutes: 30)),
  ('1 hour', Duration(hours: 1)),
  ('3 hours', Duration(hours: 3)),
  ('6 hours', Duration(hours: 6)),
  ('12 hours', Duration(hours: 12)),
  ('1 day', Duration(days: 1)),
  ('3 days', Duration(days: 3)),
  ('1 week', Duration(days: 7)),
];

String taskTimeLeft(Duration d) {
  if (d.isNegative) return 'Ended';
  if (d.inDays >= 1) return '${d.inDays}d ${d.inHours.remainder(24)}h left';
  final h = d.inHours.toString().padLeft(2, '0');
  final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
  final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
  return '$h:$m:$s left';
}

/// The list's parts, read from a message.
class TaskListData {
  TaskListData(this.message)
      : title = (message.tasks?['title'] as String?)?.trim().isNotEmpty == true ? (message.tasks!['title'] as String).trim() : 'Tasks',
        items = [
          for (final i in (message.tasks?['items'] as List?) ?? const [])
            if (i is Map) (id: '${i['id']}', text: '${i['text'] ?? ''}'),
        ],
        expiresAt = switch (message.tasks?['expiresAt']) {
          final Timestamp t => t.toDate(),
          final DateTime d => d,
          _ => null,
        };
  final ChatMessage message;
  final String title;
  final List<({String id, String text})> items;
  final DateTime? expiresAt;

  /// itemId -> who ticked it.
  String? doneBy(String id) {
    final v = message.taskDone[id];
    return v is Map ? v['by'] as String? : null;
  }

  bool ended([DateTime? now]) => expiresAt == null || !(now ?? DateTime.now()).isBefore(expiresAt!);
  int get doneCount => items.where((i) => doneBy(i.id) != null).length;
}

// ─── Editor ───────────────────────────────────────────────────────────────────

/// Check, split and add tasks, and choose how long the list stays pinned.
/// True when a list was sent.
Future<bool> openTaskListEditor(BuildContext context, WidgetRef ref, String chatId, {String text = ''}) async {
  final draft = text.trim().isEmpty ? (title: '', items: <String>[]) : parseTaskText(text);
  final result = await showAppSheet<({String title, List<String> items, Duration duration})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _TaskListSheet(title: draft.title, items: draft.items),
  );
  if (result == null) return false;
  final uid = ref.read(currentUidProvider);
  if (uid == null) return false;
  try {
    await ref.read(chatRepositoryProvider).sendTaskList(
          chatId,
          uid,
          title: result.title.isEmpty ? 'Tasks' : result.title,
          items: result.items,
          expiresAt: DateTime.now().add(result.duration),
        );
    return true;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

class _TaskListSheet extends ConsumerStatefulWidget {
  const _TaskListSheet({required this.title, required this.items});
  final String title;
  final List<String> items;
  @override
  ConsumerState<_TaskListSheet> createState() => _TaskListSheetState();
}

class _TaskListSheetState extends ConsumerState<_TaskListSheet> {
  late final _title = TextEditingController(text: widget.title);
  late final List<TextEditingController> _items = [
    for (final i in widget.items) TextEditingController(text: i),
    if (widget.items.isEmpty) TextEditingController(),
  ];
  final List<FocusNode> _focus = [];
  int _duration = 2; // 3 hours

  @override
  void initState() {
    super.initState();
    _focus.addAll(_items.map((_) => FocusNode()));
  }

  @override
  void dispose() {
    _title.dispose();
    for (final c in _items) {
      c.dispose();
    }
    for (final f in _focus) {
      f.dispose();
    }
    super.dispose();
  }

  void _add({int? at, String text = ''}) {
    if (_items.length >= 50) return;
    final i = at ?? _items.length;
    setState(() {
      _items.insert(i, TextEditingController(text: text));
      _focus.insert(i, FocusNode());
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _focus[i].requestFocus());
  }

  void _remove(int i) {
    setState(() {
      _items.removeAt(i).dispose();
      _focus.removeAt(i).dispose();
      if (_items.isEmpty) {
        _items.add(TextEditingController());
        _focus.add(FocusNode());
      }
    });
  }

  /// A comma typed in a task splits it in two (one word or phrase each).
  void _changed(int i, String v) {
    if (!v.contains(',')) {
      setState(() {});
      return;
    }
    final parts = v.split(',').map((p) => p.trim()).toList();
    _items[i].text = parts.first;
    var at = i + 1;
    for (final p in parts.skip(1).where((p) => p.isNotEmpty)) {
      if (_items.length >= 50) break;
      _items.insert(at, TextEditingController(text: p));
      _focus.insert(at, FocusNode());
      at++;
    }
    // Typed "milk," at the end: a fresh row for the next one.
    if (parts.last.isEmpty) {
      _add(at: at);
    } else {
      setState(() {});
    }
  }

  List<String> get _clean => _items.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList();

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final g1 = brand.primary;
    final g2 = Color.lerp(brand.primary, brand.accent, 0.85)!;
    final items = _clean;
    final ends = DateTime.now().add(kTaskDurations[_duration].$2);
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
              margin: const EdgeInsets.only(top: 10, bottom: 6),
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: theme.dividerColor, borderRadius: BorderRadius.circular(2)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 12, 4),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(gradient: LinearGradient(colors: [g1, g2]), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.checklist_rounded, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('New task list', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
                  Text('Type a comma to split a task in two', style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
                ]),
              ),
              IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.pop(context)),
            ]),
          ),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
              children: [
                TextField(
                  controller: _title,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 17),
                  decoration: const InputDecoration(hintText: 'Title (e.g. Shopping)', counterText: '', border: InputBorder.none),
                ),
                const Divider(height: 1),
                const SizedBox(height: 8),
                for (var i = 0; i < _items.length; i++)
                  Padding(
                    key: ObjectKey(_items[i]),
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(children: [
                      Icon(Icons.radio_button_unchecked_rounded, size: 22, color: g1.withValues(alpha: 0.6)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: _items[i],
                          focusNode: _focus[i],
                          maxLength: 200,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.next,
                          onChanged: (v) => _changed(i, v),
                          onSubmitted: (_) => _add(at: i + 1),
                          decoration: InputDecoration(
                            hintText: 'Task ${i + 1}',
                            counterText: '',
                            isDense: true,
                            filled: true,
                            fillColor: g1.withValues(alpha: dark ? 0.12 : 0.05),
                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: 'Remove',
                        icon: Icon(Icons.remove_circle_outline_rounded, color: theme.colorScheme.onSurfaceVariant),
                        onPressed: () => _remove(i),
                      ),
                    ]),
                  ),
                if (_items.length < 50)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: _add,
                      icon: Icon(Icons.add_circle_rounded, color: g1),
                      label: Text('Add task', style: TextStyle(color: g1, fontWeight: FontWeight.w700)),
                    ),
                  ),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(Icons.push_pin_rounded, size: 17, color: g1),
                  const SizedBox(width: 6),
                  Text('Pinned in the chat for', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                ]),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (var i = 0; i < kTaskDurations.length; i++)
                    ChoiceChip(
                      label: Text(kTaskDurations[i].$1),
                      selected: _duration == i,
                      showCheckmark: false,
                      selectedColor: g1,
                      labelStyle: TextStyle(color: _duration == i ? Colors.white : null, fontWeight: FontWeight.w600),
                      onSelected: (_) => setState(() => _duration = i),
                    ),
                ]),
                const SizedBox(height: 8),
                Text(
                  'Until ${daySeparator(ends)} · ${timeOfDay(ends)}. Everyone in the chat can tick tasks; you hear when they do, and they get reminders of what is left.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                height: 50,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: items.isEmpty ? null : LinearGradient(colors: [g1, g2]),
                    color: items.isEmpty ? theme.disabledColor.withValues(alpha: 0.12) : null,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TextButton.icon(
                    style: TextButton.styleFrom(foregroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                    onPressed: items.isEmpty
                        ? null
                        : () => Navigator.pop(context, (title: _title.text.trim(), items: items, duration: kTaskDurations[_duration].$2)),
                    icon: const Icon(Icons.send_rounded, size: 19),
                    label: Text(
                      items.isEmpty ? 'Add a task' : 'Send ${items.length} task${items.length == 1 ? '' : 's'}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─── The card in the chat ─────────────────────────────────────────────────────

/// Ticks one item: shown at once, then saved by toggleTask (which tells the
/// others). Shared by the bubble and the pinned bar's sheet.
class _Ticks extends Notifier<Map<String, bool>> {
  @override
  Map<String, bool> build() => const {};
  Future<void> toggle(BuildContext context, ChatMessage m, String itemId, bool done) async {
    final key = '${m.id}/$itemId';
    state = {...state, key: done};
    HapticFeedback.selectionClick();
    try {
      await ref.read(functionsApiProvider).toggleTask(m.chatId, m.id, itemId, done: done);
    } catch (e) {
      if (context.mounted) showError(context, e);
      state = {...state}..remove(key);
      return;
    }
    // Saved: the message's own update is on its way; drop the override a
    // moment later so the tick does not flicker.
    await Future<void>.delayed(const Duration(seconds: 2));
    if (state[key] == done) state = {...state}..remove(key);
  }
}

final _ticksProvider = NotifierProvider<_Ticks, Map<String, bool>>(_Ticks.new);

/// The task list bubble: tickable items, how many are done and the time left.
class TaskListCard extends ConsumerStatefulWidget {
  const TaskListCard({super.key, required this.message, this.expanded = false});
  final ChatMessage message;
  /// In the pinned bar's sheet: full width.
  final bool expanded;
  @override
  ConsumerState<TaskListCard> createState() => _TaskListCardState();
}

class _TaskListCardState extends ConsumerState<TaskListCard> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      final data = TaskListData(widget.message);
      if (data.ended()) _tick?.cancel();
      setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    final data = TaskListData(m);
    final brand = ref.watch(brandProvider);
    final me = ref.watch(currentUidProvider) ?? '';
    final ticks = ref.watch(_ticksProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final g1 = brand.primary;
    final g2 = Color.lerp(brand.primary, brand.accent, 0.85)!;
    final surface = dark ? const Color(0xFF1B2230) : Colors.white;
    final ink = dark ? Colors.white : const Color(0xFF101828);
    final soft = dark ? Colors.white60 : const Color(0xFF667085);
    final now = DateTime.now();
    final ended = data.ended(now);
    bool isDone(String id) => ticks['${m.id}/$id'] ?? (data.doneBy(id) != null);
    final total = data.items.length;
    final done = data.items.where((i) => isDone(i.id)).length;
    final pct = total == 0 ? 0.0 : done / total;
    final left = data.expiresAt?.difference(now) ?? Duration.zero;
    final width = widget.expanded ? double.infinity : math.min(300.0, MediaQuery.sizeOf(context).width * 0.76);
    final from = m.senderId == me ? 'You' : ref.watch(displayNameProvider(m.senderId));

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [BoxShadow(color: g1.withValues(alpha: dark ? 0.25 : 0.16), blurRadius: 18, offset: const Offset(0, 8))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        // ── Header: title, who it is from, time left, progress ring ──
        Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: ended ? [const Color(0xFF667085), const Color(0xFF475467)] : [g1, g2],
            ),
          ),
          child: Stack(children: [
            Positioned(
              right: -34,
              top: -44,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.10), width: 18)),
              ),
            ),
            Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.2), borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(ended ? Icons.lock_clock_rounded : Icons.timer_outlined, size: 12.5, color: Colors.white),
                      const SizedBox(width: 4),
                      Text(
                        ended ? 'Ended' : taskTimeLeft(left),
                        style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 7),
                  Text(data.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800, height: 1.2)),
                  const SizedBox(height: 3),
                  Text('Task list · from $from', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12.5, fontWeight: FontWeight.w600)),
                ]),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 52,
                height: 52,
                child: Stack(alignment: Alignment.center, children: [
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: pct),
                    duration: const Duration(milliseconds: 450),
                    curve: Curves.easeOutCubic,
                    builder: (_, v, _) => CircularProgressIndicator(
                      value: v,
                      strokeWidth: 5,
                      strokeCap: StrokeCap.round,
                      color: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.22),
                    ),
                  ),
                  Text('${(pct * 100).round()}%', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 13)),
                ]),
              ),
            ]),
          ]),
        ),
        // ── Items ──
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 10, 4),
          child: Column(children: [
            for (final item in data.items)
              _TaskRow(
                text: item.text,
                done: isDone(item.id),
                by: data.doneBy(item.id),
                me: me,
                accent: g1,
                ink: ink,
                soft: soft,
                enabled: !ended && !m.pending,
                onTap: () => ref.read(_ticksProvider.notifier).toggle(context, m, item.id, !isDone(item.id)),
              ),
          ]),
        ),
        // ── Footer ──
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: pct),
                duration: const Duration(milliseconds: 450),
                curve: Curves.easeOutCubic,
                builder: (_, v, _) => LinearProgressIndicator(value: v, minHeight: 6, color: g1, backgroundColor: g1.withValues(alpha: 0.12)),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              done == total && total > 0 ? 'All $total done 🎉' : '$done of $total done',
              style: TextStyle(color: soft, fontSize: 12.5, fontWeight: FontWeight.w600),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _TaskRow extends ConsumerWidget {
  const _TaskRow({
    required this.text,
    required this.done,
    required this.by,
    required this.me,
    required this.accent,
    required this.ink,
    required this.soft,
    required this.enabled,
    required this.onTap,
  });
  final String text;
  final bool done;
  final String? by;
  final String me;
  final Color accent, ink, soft;
  final bool enabled;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final who = by == null ? null : (by == me ? 'You' : ref.watch(displayNameProvider(by!)));
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 7),
        child: Row(children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOut,
            width: 22,
            height: 22,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? accent : Colors.transparent,
              border: Border.all(color: done ? accent : soft.withValues(alpha: 0.6), width: 2),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              transitionBuilder: (c, a) => ScaleTransition(scale: a, child: c),
              child: done ? const Icon(Icons.check_rounded, key: ValueKey(true), size: 15, color: Colors.white) : const SizedBox(key: ValueKey(false)),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 200),
              style: TextStyle(
                color: done ? soft : ink,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
                decoration: done ? TextDecoration.lineThrough : TextDecoration.none,
                decorationColor: soft,
              ),
              child: Text(text),
            ),
          ),
          if (done && who != null && who.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: Text(who, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: accent, fontSize: 11.5, fontWeight: FontWeight.w700)),
            ),
        ]),
      ),
    );
  }
}

/// "Paballo completed cake and socks · 2/7 done (29%)": a note in the chat
/// when someone ticks items (sent as them by the server).
class TaskUpdateNotice extends ConsumerWidget {
  const TaskUpdateNotice({super.key, required this.message});
  final ChatMessage message;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = message;
    final theme = Theme.of(context);
    final brand = ref.watch(brandProvider);
    final me = ref.watch(currentUidProvider) ?? '';
    final r = m.taskRef ?? const {};
    final items = [for (final i in (r['items'] as List?) ?? const []) '$i'];
    final done = (r['done'] as num?)?.toInt() ?? 0;
    final total = (r['total'] as num?)?.toInt() ?? 0;
    final who = m.senderId == me ? 'You' : ref.watch(displayNameProvider(m.senderId));
    final what = items.isEmpty
        ? 'tasks'
        : items.length <= 4
            ? (items.length == 1 ? items.first : '${items.sublist(0, items.length - 1).join(', ')} and ${items.last}')
            : '${items.take(4).join(', ')} and ${items.length - 4} more';
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 6, horizontal: 28),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface.withValues(alpha: 0.95),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: brand.primary.withValues(alpha: 0.18)),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.task_alt_rounded, size: 16, color: brand.primary),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(children: [
                TextSpan(text: who, style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: ' completed $what'),
                if (total > 0)
                  TextSpan(
                    text: ' · $done/$total${done == total ? ' 🎉' : ''}',
                    style: TextStyle(color: brand.primary, fontWeight: FontWeight.w700),
                  ),
              ]),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
          ),
        ]),
      ),
    );
  }
}

// ─── Pinned at the top of the chat ────────────────────────────────────────────

/// Task lists that have not ended, under the chat header (WhatsApp's pinned
/// bar). Gone by itself when the time runs out. Tap: the lists, tickable.
class ActiveTasksBar extends ConsumerStatefulWidget {
  const ActiveTasksBar({super.key, required this.chatId});
  final String chatId;
  @override
  ConsumerState<ActiveTasksBar> createState() => _ActiveTasksBarState();
}

class _ActiveTasksBarState extends ConsumerState<ActiveTasksBar> {
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(currentUidProvider) ?? '';
    final now = DateTime.now();
    final lists = [
      for (final m in ref.watch(activeTasksProvider(widget.chatId)).value ?? const <ChatMessage>[])
        if (!m.deletedFor.contains(me)) TaskListData(m),
    ].where((d) => !d.ended(now)).toList();
    final brand = ref.watch(brandProvider);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return AnimatedSize(
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: lists.isEmpty
          ? const SizedBox(width: double.infinity)
          : Material(
              color: dark ? const Color(0xFF151B26) : Colors.white,
              elevation: 0.5,
              child: InkWell(
                onTap: () => _open(context),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                  child: Builder(builder: (context) {
                    final d = lists.first;
                    final total = d.items.length;
                    final done = d.doneCount;
                    final pct = total == 0 ? 0.0 : done / total;
                    final left = d.expiresAt!.difference(now);
                    final urgent = left < const Duration(minutes: 30);
                    return Row(children: [
                      SizedBox(
                        width: 34,
                        height: 34,
                        child: Stack(alignment: Alignment.center, children: [
                          CircularProgressIndicator(
                            value: pct,
                            strokeWidth: 3.5,
                            strokeCap: StrokeCap.round,
                            color: brand.primary,
                            backgroundColor: brand.primary.withValues(alpha: 0.14),
                          ),
                          Icon(Icons.checklist_rounded, size: 17, color: brand.primary),
                        ]),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                          Text(d.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                          const SizedBox(height: 1),
                          Text.rich(
                            TextSpan(children: [
                              TextSpan(text: '$done/$total done · ${(pct * 100).round()}%  ·  '),
                              TextSpan(
                                text: taskTimeLeft(left),
                                style: TextStyle(
                                  color: urgent ? const Color(0xFFE53935) : brand.primary,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [FontFeature.tabularFigures()],
                                ),
                              ),
                            ]),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12.5),
                          ),
                        ]),
                      ),
                      if (lists.length > 1)
                        Container(
                          margin: const EdgeInsets.only(left: 6),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
                          child: Text('+${lists.length - 1}', style: TextStyle(color: brand.primary, fontWeight: FontWeight.w800, fontSize: 12)),
                        ),
                      Icon(Icons.push_pin_rounded, size: 17, color: theme.colorScheme.onSurfaceVariant),
                    ]);
                  }),
                ),
              ),
            ),
    );
  }

  void _open(BuildContext context) {
    showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => Consumer(builder: (context, ref, _) {
        final me = ref.watch(currentUidProvider) ?? '';
        final lists = [
          for (final m in ref.watch(activeTasksProvider(widget.chatId)).value ?? const <ChatMessage>[])
            if (!m.deletedFor.contains(me) && !TaskListData(m).ended()) m,
        ];
        final dark = Theme.of(context).brightness == Brightness.dark;
        return Container(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.85),
          decoration: BoxDecoration(
            color: dark ? const Color(0xFF0F141C) : const Color(0xFFF4F5F7),
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 4),
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: Theme.of(context).dividerColor, borderRadius: BorderRadius.circular(2)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
              child: Row(children: [
                Text('Pinned task lists', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
              ]),
            ),
            Flexible(
              child: lists.isEmpty
                  ? const Padding(padding: EdgeInsets.all(32), child: Text('No task lists right now'))
                  : ListView.separated(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      itemCount: lists.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 14),
                      itemBuilder: (_, i) => TaskListCard(key: ValueKey(lists[i].id), message: lists[i], expanded: true),
                    ),
            ),
          ]),
        );
      }),
    );
  }
}

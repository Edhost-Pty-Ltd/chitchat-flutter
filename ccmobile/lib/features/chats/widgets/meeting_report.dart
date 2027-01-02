import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/firebase/functions_api.dart';
import '../../../core/widgets/dialogs.dart';

/// The report a meeting leaves in the organiser's "You" chat
/// (functions meeting_minutes.ts): a card in the chat, and a full report
/// with the labelled chat, attendance, polls and recordings.
class MeetingReport {
  MeetingReport(this.m);
  final Map<String, dynamic> m;

  String get meetingId => '${m['meetingId'] ?? ''}';
  String get title => '${m['title'] ?? 'Meeting'}';
  DateTime? _t(String k) => m[k] is num ? DateTime.fromMillisecondsSinceEpoch((m[k] as num).toInt()) : null;
  DateTime? get startedAt => _t('startedAt');
  DateTime? get endedAt => _t('endedAt');
  Duration get duration => Duration(milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0);
  int get messageCount => (m['messageCount'] as num?)?.toInt() ?? transcript.length;
  bool get truncated => m['truncated'] == true;

  List<Map<String, dynamic>> _list(String k) =>
      [for (final x in (m[k] as List? ?? const [])) if (x is Map) Map<String, dynamic>.from(x)];
  List<Map<String, dynamic>> get transcript => _list('transcript');
  List<Map<String, dynamic>> get attendees => _list('attendees');
  List<Map<String, dynamic>> get polls => _list('polls');
  List<Map<String, dynamic>> get recordings => _list('recordings');

  /// Plain text for Copy / Share: every line labelled with who sent it.
  String asText() {
    final hm = DateFormat.Hm();
    final b = StringBuffer()
      ..writeln('📋 $title')
      ..writeln(_when(this))
      ..writeln();
    for (final l in transcript) {
      final at = l['at'] is num ? hm.format(DateTime.fromMillisecondsSinceEpoch((l['at'] as num).toInt())) : '';
      final what = switch (l['k']) {
        'file' => '📎 ${l['t']} ${l['u'] ?? ''}',
        'sticker' => '[sticker]',
        'poll' => '📊 Poll: ${l['t']}',
        _ => '${l['t']}',
      };
      b.writeln('[$at] ${l['n']}: $what');
    }
    if (polls.isNotEmpty) {
      b.writeln('\n📊 Polls');
      for (final p in polls) {
        b.writeln('• ${p['question']}');
        for (final o in (p['options'] as List? ?? const [])) {
          final om = Map<String, dynamic>.from(o as Map);
          b.writeln('   ${om['label']}: ${om['votes']}');
        }
      }
    }
    if (attendees.isNotEmpty) {
      b.writeln('\n👥 Attendance');
      for (final a in attendees) {
        b.writeln('• ${a['name']}: ${_mins(a['totalMs'])} (${a['pct']}%)${a['consistent'] == true ? ' ✓ consistent' : ''}');
      }
    }
    return b.toString();
  }
}

String _mins(Object? ms) {
  final m = ((ms as num?)?.toInt() ?? 0) ~/ 60000;
  return m < 60 ? '$m min' : '${m ~/ 60} h ${m % 60} min';
}

String _when(MeetingReport r) {
  final s = r.startedAt;
  final e = r.endedAt;
  if (s == null) return '';
  final day = DateFormat('EEE d MMM').format(s);
  final hm = DateFormat.Hm();
  return '$day · ${hm.format(s)}${e != null ? '–${hm.format(e)}' : ''} · ${_mins(r.duration.inMilliseconds)}';
}

/// One colour per person, the same everywhere in the report.
Color _personColour(String key) {
  const palette = [
    Color(0xFF3B82F6), Color(0xFF22C55E), Color(0xFFF59E0B), Color(0xFFEC4899),
    Color(0xFF8B5CF6), Color(0xFF14B8A6), Color(0xFFEF4444), Color(0xFF0EA5E9),
  ];
  return palette[key.hashCode.abs() % palette.length];
}

String _initials(String name) {
  final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
}

// ── The card in the chat ─────────────────────────────────────────────────────

class MeetingReportCard extends StatelessWidget {
  const MeetingReportCard({super.key, required this.data});
  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final r = MeetingReport(data);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final preview = r.transcript.where((l) => l['k'] == 'text').toList();
    final last = preview.length > 3 ? preview.sublist(preview.length - 3) : preview;
    void open() => Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(builder: (_) => MeetingReportScreen(report: r)),
        );
    return SizedBox(
      width: 290,
      child: Material(
        color: theme.brightness == Brightness.dark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              decoration: const BoxDecoration(
                gradient: LinearGradient(colors: [Color(0xFF1E3A8A), Color(0xFF2563EB), Color(0xFF38BDF8)]),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Row(children: [
                  Icon(Icons.assignment_rounded, size: 14, color: Colors.white70),
                  SizedBox(width: 6),
                  Text('MEETING REPORT', style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w800, letterSpacing: 1)),
                ]),
                const SizedBox(height: 6),
                Text(r.title, maxLines: 2, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(_when(r), style: const TextStyle(color: Colors.white70, fontSize: 12)),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Wrap(spacing: 6, runSpacing: 6, children: [
                _StatChip(icon: Icons.groups_rounded, label: '${r.attendees.length} attended'),
                _StatChip(icon: Icons.chat_bubble_rounded, label: '${r.messageCount} messages'),
                if (r.polls.isNotEmpty) _StatChip(icon: Icons.bar_chart_rounded, label: '${r.polls.length} polls'),
                if (r.recordings.isNotEmpty) _StatChip(icon: Icons.videocam_rounded, label: '${r.recordings.length} recording'),
              ]),
            ),
            if (last.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
                child: Column(children: [for (final l in last) _PreviewLine(line: l)]),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: TextButton.icon(
                onPressed: open,
                icon: const Icon(Icons.open_in_full_rounded, size: 18),
                label: const Text('Open full report'),
                style: TextButton.styleFrom(foregroundColor: scheme.primary),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

class _StatChip extends StatelessWidget {
  const _StatChip({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: scheme.primary.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 13, color: scheme.primary),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: scheme.primary)),
      ]),
    );
  }
}

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.line});
  final Map<String, dynamic> line;

  @override
  Widget build(BuildContext context) {
    final name = '${line['n']}';
    final c = _personColour('${line['s']}');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        CircleAvatar(radius: 10, backgroundColor: c.withValues(alpha: 0.2),
            child: Text(_initials(name), style: TextStyle(fontSize: 8.5, color: c, fontWeight: FontWeight.w800))),
        const SizedBox(width: 6),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$name  ', style: TextStyle(color: c, fontWeight: FontWeight.w700, fontSize: 12.5)),
              TextSpan(text: '${line['t']}', style: const TextStyle(fontSize: 12.5)),
            ]),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ]),
    );
  }
}

// ── The full report ──────────────────────────────────────────────────────────

class MeetingReportScreen extends ConsumerWidget {
  const MeetingReportScreen({super.key, required this.report});
  final MeetingReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = report;
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
            Text(_when(r), style: Theme.of(context).textTheme.bodySmall),
          ]),
          actions: [
            IconButton(
              tooltip: 'Copy the report',
              icon: const Icon(Icons.copy_all_rounded),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: r.asText()));
                if (context.mounted) showSnack(context, 'Report copied');
              },
            ),
            IconButton(
              tooltip: 'Share the report',
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: () => SharePlus.instance.share(ShareParams(text: r.asText(), subject: r.title)),
            ),
          ],
          bottom: TabBar(isScrollable: true, tabAlignment: TabAlignment.start, tabs: [
            Tab(icon: const Icon(Icons.forum_rounded, size: 18), text: 'Chat (${r.transcript.length})'),
            Tab(icon: const Icon(Icons.groups_rounded, size: 18), text: 'Attendance (${r.attendees.length})'),
            Tab(icon: const Icon(Icons.bar_chart_rounded, size: 18), text: 'Polls (${r.polls.length})'),
            Tab(icon: const Icon(Icons.videocam_rounded, size: 18), text: 'Recordings (${r.recordings.length})'),
          ]),
        ),
        body: TabBarView(children: [
          _ChatTab(report: r),
          _AttendanceTab(report: r),
          _PollsTab(report: r),
          _RecordingsTab(report: r),
        ]),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty(this.icon, this.text);
  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 44, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(height: 10),
            Text(text, textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
      );
}

/// The meeting chat as bubbles: each person's name on top in their colour,
/// "You" on the right, files, stickers and polls kept.
class _ChatTab extends StatelessWidget {
  const _ChatTab({required this.report});
  final MeetingReport report;

  @override
  Widget build(BuildContext context) {
    final lines = report.transcript;
    if (lines.isEmpty) return const _Empty(Icons.forum_outlined, 'Nobody wrote in the meeting chat.');
    final hm = DateFormat.Hm();
    final scheme = Theme.of(context).colorScheme;
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      itemCount: lines.length + (report.truncated ? 1 : 0),
      itemBuilder: (context, i) {
        if (report.truncated && i == 0) {
          return const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text('Long chat: the earliest messages are not included.', textAlign: TextAlign.center, style: TextStyle(fontSize: 12)),
          );
        }
        final l = lines[i - (report.truncated ? 1 : 0)];
        final idx = i - (report.truncated ? 1 : 0);
        final prev = idx > 0 ? lines[idx - 1] : null;
        final sameSender = prev != null && prev['s'] == l['s'];
        final me = l['me'] == true;
        final name = '${l['n']}';
        final c = _personColour('${l['s']}');
        final at = l['at'] is num ? hm.format(DateTime.fromMillisecondsSinceEpoch((l['at'] as num).toInt())) : '';
        final bubbleColour = me ? scheme.primary : scheme.surfaceContainerHighest;
        final textColour = me ? scheme.onPrimary : scheme.onSurface;

        Widget content;
        switch (l['k']) {
          case 'sticker':
            content = ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.network('${l['u']}', width: 110, height: 110, fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Text('Sticker', style: TextStyle(color: textColour))),
            );
          case 'file':
            content = InkWell(
              onTap: () => launchUrl(Uri.parse('${l['u']}'), mode: LaunchMode.externalApplication),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(('${l['ft'] ?? ''}').startsWith('image/') ? Icons.image_rounded : Icons.insert_drive_file_rounded, color: textColour, size: 20),
                const SizedBox(width: 8),
                Flexible(child: Text('${l['t']}', style: TextStyle(color: textColour, decoration: TextDecoration.underline))),
              ]),
            );
          case 'poll':
            content = Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.bar_chart_rounded, color: textColour, size: 18),
              const SizedBox(width: 6),
              Flexible(child: Text('Poll: ${l['t']}', style: TextStyle(color: textColour, fontWeight: FontWeight.w600))),
            ]);
          default:
            content = SelectableText('${l['t']}', style: TextStyle(color: textColour, fontSize: 15));
        }

        return Padding(
          padding: EdgeInsets.only(top: sameSender ? 2 : 10),
          child: Row(
            mainAxisAlignment: me ? MainAxisAlignment.end : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (!me)
                SizedBox(
                  width: 30,
                  child: sameSender
                      ? null
                      : CircleAvatar(radius: 14, backgroundColor: c.withValues(alpha: 0.18),
                          child: Text(_initials(name), style: TextStyle(fontSize: 11, color: c, fontWeight: FontWeight.w800))),
                ),
              if (!me) const SizedBox(width: 6),
              Flexible(
                child: Column(crossAxisAlignment: me ? CrossAxisAlignment.end : CrossAxisAlignment.start, children: [
                  if (!sameSender)
                    Padding(
                      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 3),
                      child: Text(name, style: TextStyle(color: me ? scheme.primary : c, fontWeight: FontWeight.w700, fontSize: 12.5)),
                    ),
                  Container(
                    constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.72),
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
                    decoration: BoxDecoration(
                      color: l['k'] == 'sticker' ? Colors.transparent : bubbleColour,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.end, mainAxisSize: MainAxisSize.min, children: [
                      content,
                      const SizedBox(height: 2),
                      Text(at, style: TextStyle(fontSize: 10.5, color: l['k'] == 'sticker' ? scheme.onSurfaceVariant : textColour.withValues(alpha: 0.7))),
                    ]),
                  ),
                ]),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AttendanceTab extends StatelessWidget {
  const _AttendanceTab({required this.report});
  final MeetingReport report;

  @override
  Widget build(BuildContext context) {
    final people = report.attendees;
    if (people.isEmpty) return const _Empty(Icons.groups_outlined, 'No attendance was recorded for this meeting.');
    final scheme = Theme.of(context).colorScheme;
    final hm = DateFormat.Hm();
    final consistent = people.where((a) => a['consistent'] == true).length;
    final avg = people.fold<int>(0, (s, a) => s + ((a['totalMs'] as num?)?.toInt() ?? 0)) ~/ people.length;
    return ListView(padding: const EdgeInsets.all(12), children: [
      Row(children: [
        Expanded(child: _Stat(label: 'Attended', value: '${people.length}', icon: Icons.groups_rounded)),
        const SizedBox(width: 8),
        Expanded(child: _Stat(label: 'Average time', value: _mins(avg), icon: Icons.schedule_rounded)),
        const SizedBox(width: 8),
        Expanded(child: _Stat(label: 'Consistent', value: '$consistent', icon: Icons.verified_rounded, colour: const Color(0xFF22C55E))),
      ]),
      const SizedBox(height: 12),
      for (final a in people)
        Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                CircleAvatar(radius: 16, backgroundColor: _personColour('${a['name']}').withValues(alpha: 0.18),
                    child: Text(_initials('${a['name']}'), style: TextStyle(fontSize: 12, color: _personColour('${a['name']}'), fontWeight: FontWeight.w800))),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${a['name']}${a['kind'] == 'guest' ? '  · Guest' : ''}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        if (a['joinedAt'] is num) 'Joined ${hm.format(DateTime.fromMillisecondsSinceEpoch((a['joinedAt'] as num).toInt()))}',
                        _mins(a['totalMs']),
                        if ((a['drops'] as num? ?? 0) > 0) '${a['drops']} interruptions',
                        if ((a['handRaises'] as num? ?? 0) > 0) '✋ ${a['handRaises']}',
                      ].join(' · '),
                      style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                    ),
                  ]),
                ),
                Text('${a['pct']}%', style: TextStyle(fontWeight: FontWeight.w800, color: (a['pct'] as num? ?? 0) >= 90 ? const Color(0xFF22C55E) : scheme.onSurface)),
              ]),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(value: ((a['pct'] as num?) ?? 0) / 100, minHeight: 6,
                    color: (a['pct'] as num? ?? 0) >= 90 ? const Color(0xFF22C55E) : scheme.primary),
              ),
              if (a['consistent'] == true)
                const Padding(
                  padding: EdgeInsets.only(top: 6),
                  child: Row(children: [
                    Icon(Icons.verified_rounded, size: 14, color: Color(0xFF22C55E)),
                    SizedBox(width: 4),
                    Flexible(child: Text('Consistent: stayed without interruptions', style: TextStyle(fontSize: 12, color: Color(0xFF22C55E)))),
                  ]),
                ),
            ]),
          ),
        ),
    ]);
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.label, required this.value, required this.icon, this.colour});
  final String label;
  final String value;
  final IconData icon;
  final Color? colour;

  @override
  Widget build(BuildContext context) {
    final c = colour ?? Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: c.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 18, color: c),
        const SizedBox(height: 6),
        Text(value, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
        Text(label, style: const TextStyle(fontSize: 11.5)),
      ]),
    );
  }
}

class _PollsTab extends StatelessWidget {
  const _PollsTab({required this.report});
  final MeetingReport report;

  @override
  Widget build(BuildContext context) {
    final polls = report.polls;
    if (polls.isEmpty) return const _Empty(Icons.bar_chart_outlined, 'No polls were asked in this meeting.');
    final scheme = Theme.of(context).colorScheme;
    return ListView(padding: const EdgeInsets.all(12), children: [
      for (final p in polls)
        Card(
          margin: const EdgeInsets.only(bottom: 10),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(Icons.bar_chart_rounded, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(child: Text('${p['question']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15))),
              ]),
              const SizedBox(height: 4),
              Text('${p['total']} votes', style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 10),
              for (final o in (p['options'] as List? ?? const []))
                Builder(builder: (_) {
                  final om = Map<String, dynamic>.from(o as Map);
                  final total = (p['total'] as num?)?.toInt() ?? 0;
                  final votes = (om['votes'] as num?)?.toInt() ?? 0;
                  final pct = total == 0 ? 0 : (votes * 100 / total).round();
                  final win = (p['winner'] as List? ?? const []).contains(om['label']);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [
                        if (win) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.emoji_events_rounded, size: 16, color: Color(0xFFF59E0B))),
                        Expanded(child: Text('${om['label']}', style: TextStyle(fontWeight: win ? FontWeight.w800 : FontWeight.w500))),
                        Text('$votes · $pct%', style: const TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                      const SizedBox(height: 4),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: pct / 100, minHeight: 7, color: win ? const Color(0xFF22C55E) : scheme.primary),
                      ),
                    ]),
                  );
                }),
            ]),
          ),
        ),
    ]);
  }
}

class _RecordingsTab extends ConsumerStatefulWidget {
  const _RecordingsTab({required this.report});
  final MeetingReport report;

  @override
  ConsumerState<_RecordingsTab> createState() => _RecordingsTabState();
}

class _RecordingsTabState extends ConsumerState<_RecordingsTab> {
  List<Map<String, dynamic>>? _live;
  bool _loading = false;
  String? _error;

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await ref.read(functionsApiProvider).meetingRecordings(widget.report.meetingId);
      if (mounted) setState(() => _live = list);
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.report.recordings.isNotEmpty) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.report.recordings.isEmpty) return const _Empty(Icons.videocam_off_outlined, 'This meeting was not recorded.');
    final hm = DateFormat.Hm();
    final list = _live ?? widget.report.recordings;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        for (final r in list)
          Card(
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.movie_rounded)),
              title: Text('Recording ${r['startedAt'] is num ? hm.format(DateTime.fromMillisecondsSinceEpoch((r['startedAt'] as num).toInt())) : ''}'
                  '${r['stoppedAt'] is num ? '–${hm.format(DateTime.fromMillisecondsSinceEpoch((r['stoppedAt'] as num).toInt()))}' : ''}'),
              subtitle: Text(r['url'] != null ? 'Ready · tap to watch or download' : 'Processing · pull down to refresh'),
              trailing: r['url'] != null ? const Icon(Icons.download_rounded) : const Icon(Icons.hourglass_top_rounded),
              onTap: r['url'] == null ? _load : () => launchUrl(Uri.parse('${r['url']}'), mode: LaunchMode.externalApplication),
            ),
          ),
      ]),
    );
  }
}

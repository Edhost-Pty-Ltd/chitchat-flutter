import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';

/// A poll as the composer sheet returns it.
typedef PollDraft = ({
  String question,
  List<String> options,
  bool multiple,
  bool anonymous,
  bool ranked,
  DateTime? closesAt,
  DateTime? sendAt,
});

/// How long a poll stays open after it is posted (the chips in the sheet).
const kPollDurations = <({String label, Duration length})>[
  (label: '1 hour', length: Duration(hours: 1)),
  (label: '6 hours', length: Duration(hours: 6)),
  (label: '24 hours', length: Duration(hours: 24)),
  (label: '3 days', length: Duration(days: 3)),
  (label: '7 days', length: Duration(days: 7)),
];

final _when = DateFormat('EEE d MMM, HH:mm');

/// "Fri 3 Jan, 14:30".
String pollWhen(DateTime t) => _when.format(t);

/// "Create poll": question, options, and the extras: anonymous voting, ranked
/// choice, a closing time, and sending later.
class PollSheet extends StatefulWidget {
  const PollSheet({super.key});

  @override
  State<PollSheet> createState() => _PollSheetState();
}

class _PollSheetState extends State<PollSheet> {
  final _question = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];
  bool _multiple = false;
  bool _anonymous = false;
  bool _ranked = false;

  /// Closing time: a preset length after posting, or a fixed time ([_closeAt]).
  Duration? _closeAfter;
  DateTime? _closeAt;
  DateTime? _sendAt;

  @override
  void dispose() {
    _question.dispose();
    for (final c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  /// When the poll opens (now unless it is scheduled).
  DateTime get _opens => _sendAt ?? DateTime.now();

  DateTime? get _closes => _closeAfter != null ? _opens.add(_closeAfter!) : _closeAt;

  bool get _closesTooEarly => _closes != null && !_closes!.isAfter(_opens.add(const Duration(minutes: 1)));

  bool get _valid {
    final filled = _options.where((c) => c.text.trim().isNotEmpty).length;
    return _question.text.trim().isNotEmpty && filled >= 2 && !_closesTooEarly;
  }

  Future<void> _pickClose() async {
    final start = _opens.add(const Duration(hours: 24));
    final at = await pickDateTime(
      context,
      initial: start,
      first: _opens,
      last: _opens.add(const Duration(days: 30)),
    );
    if (at == null || !mounted) return;
    setState(() {
      _closeAt = at;
      _closeAfter = null;
    });
  }

  Future<void> _pickSend() async {
    final now = DateTime.now();
    final at = await pickDateTime(
      context,
      initial: (_sendAt ?? now).add(const Duration(hours: 1)),
      first: now,
      last: now.add(const Duration(days: 30)),
    );
    if (at == null || !mounted) return;
    if (!at.isAfter(now.add(const Duration(minutes: 1)))) {
      showSnack(context, 'Pick a time at least a minute from now', error: true);
      return;
    }
    setState(() => _sendAt = at);
  }

  void _submit() {
    if (!_valid) return;
    HapticFeedback.mediumImpact();
    Navigator.pop<PollDraft>(context, (
      question: _question.text.trim(),
      options: _options.map((c) => c.text.trim()).where((t) => t.isNotEmpty).toList(),
      multiple: _multiple && !_ranked,
      anonymous: _anonymous,
      ranked: _ranked,
      closesAt: _closes,
      sendAt: _sendAt,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: EdgeInsets.only(
        left: Gap.lg,
        right: Gap.lg,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Gap.lg,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Create poll', style: theme.textTheme.titleLarge),
            Gap.h16,
            TextField(
              controller: _question,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Question'),
              onChanged: (_) => setState(() {}),
            ),
            for (var i = 0; i < _options.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: Gap.sm),
                child: TextField(
                  controller: _options[i],
                  maxLength: 100,
                  decoration: InputDecoration(labelText: 'Option ${i + 1}', counterText: ''),
                  onChanged: (_) => setState(() {
                    if (i == _options.length - 1 && _options[i].text.isNotEmpty && _options.length < 12) {
                      _options.add(TextEditingController());
                    }
                  }),
                ),
              ),
            Gap.h8,
            _Group(
              children: [
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  secondary: const Icon(Icons.checklist_rounded),
                  title: const Text('Allow multiple answers'),
                  value: _multiple && !_ranked,
                  onChanged: _ranked ? null : (v) => setState(() => _multiple = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  secondary: const Icon(Icons.format_list_numbered_rounded),
                  title: const Text('Ranked choice'),
                  subtitle: const Text('Voters put the options in order. The winner is found by instant runoff.'),
                  value: _ranked,
                  onChanged: (v) => setState(() => _ranked = v),
                ),
                SwitchListTile.adaptive(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  secondary: const Icon(Icons.visibility_off_outlined),
                  title: const Text('Anonymous voting'),
                  subtitle: const Text('Nobody sees who voted for what, not even you.'),
                  value: _anonymous,
                  onChanged: (v) => setState(() => _anonymous = v),
                ),
              ],
            ),
            Gap.h12,
            _Group(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.md, Gap.md, Gap.md, Gap.sm),
                  child: Row(
                    children: [
                      Icon(Icons.timer_outlined, color: scheme.onSurfaceVariant),
                      Gap.w12,
                      Expanded(child: Text('Closes', style: theme.textTheme.bodyLarge)),
                      if (_closes != null)
                        Text(pollWhen(_closes!), style: TextStyle(color: _closesTooEarly ? scheme.error : scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.md),
                  child: Wrap(
                    spacing: Gap.sm,
                    runSpacing: Gap.xs,
                    children: [
                      ChoiceChip(
                        label: const Text('Never'),
                        selected: _closes == null,
                        onSelected: (_) => setState(() {
                          _closeAfter = null;
                          _closeAt = null;
                        }),
                      ),
                      for (final d in kPollDurations)
                        ChoiceChip(
                          label: Text(d.label),
                          selected: _closeAfter == d.length,
                          onSelected: (_) => setState(() {
                            _closeAfter = d.length;
                            _closeAt = null;
                          }),
                        ),
                      ChoiceChip(
                        label: Text(_closeAt != null ? 'Custom' : 'Pick a time'),
                        selected: _closeAt != null,
                        onSelected: (_) => _pickClose(),
                      ),
                    ],
                  ),
                ),
                if (_closesTooEarly)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, Gap.md),
                    child: Text('The closing time must be after the poll is posted.', style: TextStyle(color: scheme.error, fontSize: 12.5)),
                  ),
              ],
            ),
            Gap.h12,
            _Group(
              children: [
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  leading: const Icon(Icons.schedule_send_outlined),
                  title: const Text('Send later'),
                  subtitle: Text(_sendAt == null ? 'Post it right away' : 'Posts ${pollWhen(_sendAt!)}'),
                  trailing: _sendAt == null
                      ? const Icon(Icons.chevron_right)
                      : IconButton(
                          tooltip: 'Send now instead',
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(() => _sendAt = null),
                        ),
                  onTap: _pickSend,
                ),
              ],
            ),
            Gap.h16,
            FilledButton.icon(
              onPressed: _valid ? _submit : null,
              icon: Icon(_sendAt == null ? Icons.send_rounded : Icons.schedule_send_rounded),
              label: Text(_sendAt == null ? 'Send poll' : 'Schedule poll'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // A Material (not a decorated box) so the list tiles' ink shows.
    return Material(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
      borderRadius: BorderRadius.circular(Radii.md),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
    );
  }
}

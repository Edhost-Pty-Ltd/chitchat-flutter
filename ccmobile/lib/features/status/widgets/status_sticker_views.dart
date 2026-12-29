import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../chats/screens/location_picker_screen.dart';
import '../../safety/link_safety.dart';
import '../domain/status_stickers.dart';

/// Width of poll and question cards before scaling. Placement is stored as
/// a fraction of the picture, so every screen draws them the same way.
const double kStickerBaseWidth = 240;

const _ink = Color(0xFF14171C);
const _violet = Color(0xFF7C3AED);
const _pink = Color(0xFFDB2777);

/// One interactive sticker as a card or chip. The same widget is the preview
/// in the editor and the live sticker in the viewer; the viewer passes the
/// callbacks.
class StatusStickerCard extends StatelessWidget {
  const StatusStickerCard({
    super.key,
    required this.sticker,
    this.tally,
    this.myVote,
    this.showResults = false,
    this.onVote,
    this.answered = false,
  });

  final StatusSticker sticker;

  /// Poll: votes so far (live).
  final PollTally? tally;

  /// Poll: the option I chose, if I voted.
  final int? myVote;

  /// Poll: show percentages (after I voted, or on my own status).
  final bool showResults;
  final ValueChanged<int>? onVote;

  /// Question: I already answered.
  final bool answered;

  @override
  Widget build(BuildContext context) => switch (sticker.kind) {
        StatusStickerKind.poll => _poll(),
        StatusStickerKind.question => _question(),
        StatusStickerKind.link => _chip(Icons.link_rounded, sticker.text.isNotEmpty ? sticker.text : statusLinkHost(sticker.url ?? ''), const Color(0xFF1A7FE8)),
        StatusStickerKind.location => _chip(Icons.location_on_rounded, sticker.text.isNotEmpty ? sticker.text : 'Location', const Color(0xFFE5484D)),
      };

  Widget _chip(IconData icon, String label, Color accent) => Container(
        constraints: const BoxConstraints(maxWidth: kStickerBaseWidth),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3))],
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 20, color: accent),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 15),
            ),
          ),
        ]),
      );

  Widget _poll() {
    final t = tally ?? PollTally(List.filled(sticker.options.length, 0));
    final pct = t.percents();
    return Container(
      width: kStickerBaseWidth,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
      ),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(
          sticker.text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 16, height: 1.2),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < sticker.options.length; i++) ...[
          if (i > 0) const SizedBox(height: 6),
          _option(i, pct[i], t.share(i)),
        ],
        if (showResults) ...[
          const SizedBox(height: 8),
          Text(
            '${t.total} ${t.total == 1 ? 'vote' : 'votes'}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Color(0xFF6B7280), fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ],
      ]),
    );
  }

  Widget _option(int i, int percent, double share) {
    final mine = myVote == i;
    final row = ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Stack(children: [
        Container(height: 38, color: const Color(0xFFF1F3F5)),
        if (showResults)
          AnimatedFractionallySizedBox(
            duration: const Duration(milliseconds: 450),
            curve: Curves.easeOutCubic,
            widthFactor: share.clamp(0.0, 1.0),
            child: Container(height: 38, color: mine ? _violet.withValues(alpha: 0.38) : const Color(0xFFD7DCE2)),
          ),
        SizedBox(
          height: 38,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(children: [
              if (mine) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.check_circle_rounded, size: 16, color: _violet)),
              Expanded(
                child: Text(
                  sticker.options[i],
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: _ink, fontWeight: mine ? FontWeight.w800 : FontWeight.w600, fontSize: 14),
                ),
              ),
              if (showResults) Text('$percent%', style: const TextStyle(color: _ink, fontWeight: FontWeight.w800, fontSize: 13)),
            ]),
          ),
        ),
      ]),
    );
    if (onVote == null || showResults) return row;
    return Semantics(button: true, label: 'Vote ${sticker.options[i]}', child: GestureDetector(onTap: () => onVote!(i), child: row));
  }

  Widget _question() => Container(
        width: kStickerBaseWidth,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 12, offset: Offset(0, 4))],
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
            decoration: const BoxDecoration(gradient: LinearGradient(colors: [_violet, _pink])),
            child: Text(
              sticker.text,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16, height: 1.2),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Text(
              answered ? 'Answer sent' : 'Tap to answer',
              textAlign: TextAlign.center,
              style: TextStyle(color: answered ? _violet : const Color(0xFF6B7280), fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ]),
      );
}

/// Make a poll, question or link sticker. Null when closed without adding.
Future<StatusSticker?> showCreateStickerSheet(BuildContext context, StatusStickerKind kind) => showAppSheet<StatusSticker>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CreateStickerSheet(kind: kind),
    );

class _CreateStickerSheet extends StatefulWidget {
  const _CreateStickerSheet({required this.kind});
  final StatusStickerKind kind;

  @override
  State<_CreateStickerSheet> createState() => _CreateStickerSheetState();
}

class _CreateStickerSheetState extends State<_CreateStickerSheet> {
  final _main = TextEditingController();
  final _label = TextEditingController();
  final _options = [TextEditingController(), TextEditingController()];

  @override
  void initState() {
    super.initState();
    if (widget.kind == StatusStickerKind.question) _main.text = 'Ask me anything';
  }

  @override
  void dispose() {
    _main.dispose();
    _label.dispose();
    for (final c in _options) {
      c.dispose();
    }
    super.dispose();
  }

  String get _title => switch (widget.kind) {
        StatusStickerKind.poll => 'Poll',
        StatusStickerKind.question => 'Question',
        StatusStickerKind.link => 'Link',
        StatusStickerKind.location => 'Location',
      };

  List<String> get _filled => [for (final c in _options) if (c.text.trim().isNotEmpty) c.text.trim()];

  String? get _link => widget.kind == StatusStickerKind.link ? normalizeStatusLink(_main.text) : null;

  bool get _valid => switch (widget.kind) {
        StatusStickerKind.poll => _main.text.trim().isNotEmpty && _filled.length >= 2,
        StatusStickerKind.question => _main.text.trim().isNotEmpty,
        StatusStickerKind.link => _link != null,
        StatusStickerKind.location => false,
      };

  void _add() {
    final id = const Uuid().v4();
    final s = switch (widget.kind) {
      StatusStickerKind.poll => StatusSticker(id: id, kind: widget.kind, text: _main.text.trim(), options: _filled),
      StatusStickerKind.question => StatusSticker(id: id, kind: widget.kind, text: _main.text.trim()),
      _ => StatusSticker(id: id, kind: widget.kind, text: _label.text.trim(), url: _link, y: 0.7),
    };
    Navigator.pop(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final risky = _link != null && assessLink(_link!).suspicious;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_title, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            Gap.h16,
            TextField(
              controller: _main,
              autofocus: true,
              maxLength: widget.kind == StatusStickerKind.link ? 300 : 100,
              keyboardType: widget.kind == StatusStickerKind.link ? TextInputType.url : TextInputType.text,
              textCapitalization: widget.kind == StatusStickerKind.link ? TextCapitalization.none : TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: switch (widget.kind) {
                  StatusStickerKind.poll => 'Question',
                  StatusStickerKind.question => 'What do you want to ask?',
                  _ => 'Web address',
                },
                hintText: widget.kind == StatusStickerKind.link ? 'example.com/offer' : null,
                counterText: '',
                errorText: widget.kind == StatusStickerKind.link && _main.text.trim().isNotEmpty && _link == null ? 'Enter a valid web address' : null,
              ),
            ),
            if (widget.kind == StatusStickerKind.poll) ...[
              Gap.h8,
              for (var i = 0; i < _options.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: Gap.sm),
                  child: Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _options[i],
                        maxLength: 30,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: 'Option ${i + 1}', counterText: ''),
                      ),
                    ),
                    if (_options.length > 2)
                      IconButton(
                        tooltip: 'Remove option',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: () => setState(() => _options.removeAt(i).dispose()),
                      ),
                  ]),
                ),
              if (_options.length < StatusSticker.maxPollOptions)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _options.add(TextEditingController())),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Add option'),
                  ),
                ),
            ],
            if (widget.kind == StatusStickerKind.link) ...[
              Gap.h8,
              TextField(
                controller: _label,
                maxLength: 40,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Label (optional)', hintText: 'Shop now', counterText: ''),
              ),
              if (risky)
                const Padding(
                  padding: EdgeInsets.only(top: Gap.sm),
                  child: Row(children: [
                    Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFF59E0B)),
                    SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        'This address looks risky. People will see a warning before it opens.',
                        style: TextStyle(color: Color(0xFFF59E0B), fontSize: 13, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ]),
                ),
            ],
            Gap.h16,
            FilledButton(onPressed: _valid ? _add : null, child: const Text('Add to status')),
          ]),
        ),
      ),
    );
  }
}

/// A question sticker's answer box for viewers. Returns the text, or null.
Future<String?> showAnswerSheet(BuildContext context, StatusSticker sticker, {String? previous}) => showAppSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AnswerSheet(sticker: sticker, previous: previous),
    );

class _AnswerSheet extends StatefulWidget {
  const _AnswerSheet({required this.sticker, this.previous});
  final StatusSticker sticker;
  final String? previous;

  @override
  State<_AnswerSheet> createState() => _AnswerSheetState();
}

class _AnswerSheetState extends State<_AnswerSheet> {
  late final _text = TextEditingController(text: widget.previous);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(Gap.lg, 0, Gap.lg, Gap.lg),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.sticker.text, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
            Gap.h4,
            Text('Only the person who posted it sees your answer.', style: theme.textTheme.bodySmall, textAlign: TextAlign.center),
            Gap.h16,
            TextField(
              controller: _text,
              autofocus: true,
              maxLength: 500,
              minLines: 2,
              maxLines: 5,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: [LengthLimitingTextInputFormatter(500)],
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(hintText: 'Type your answer'),
            ),
            Gap.h8,
            FilledButton(
              onPressed: _text.text.trim().isEmpty ? null : () => Navigator.pop(context, _text.text.trim()),
              child: Text(widget.previous == null ? 'Send answer' : 'Update answer'),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Pick a place on the map and make a location sticker from it.
Future<StatusSticker?> pickLocationSticker(BuildContext context) async {
  const picker = LocationPickerScreen(title: 'Add location', useLabel: 'Add this place', currentLabel: 'Use where I am now');
  final p = usesModalSheets(context)
      ? await showModalScreen<PickedPlace>(context, picker)
      : await Navigator.of(context).push<PickedPlace>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => picker));
  if (p == null) return null;
  return StatusSticker(
    id: const Uuid().v4(),
    kind: StatusStickerKind.location,
    text: p.name.length > 60 ? p.name.substring(0, 60) : p.name,
    lat: p.lat,
    lng: p.lng,
    address: p.address.length > 200 ? p.address.substring(0, 200) : p.address,
    y: 0.8,
  );
}

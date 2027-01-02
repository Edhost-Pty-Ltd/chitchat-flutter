import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/repeat_rule.dart';

enum _Preset { never, daily, weekdays, weekly, custom }

/// "Repeat" on Organize meeting: presets, the days of the week, an optional
/// end date and a preview of the next meetings. [value] null: once only.
class RepeatPicker extends StatefulWidget {
  const RepeatPicker({super.key, required this.value, required this.start, required this.onChanged});

  final RepeatRule? value;
  final DateTime start;
  final ValueChanged<RepeatRule?> onChanged;

  @override
  State<RepeatPicker> createState() => _RepeatPickerState();
}

class _RepeatPickerState extends State<RepeatPicker> {
  bool _custom = false;

  static const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
  static const _names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  _Preset get _preset {
    final r = widget.value;
    if (r == null) return _Preset.never;
    if (_custom) return _Preset.custom;
    final days = r.days;
    if (days.length == 7) return _Preset.daily;
    if (days.length == 5 && days.containsAll(RepeatRule.weekdays)) return _Preset.weekdays;
    if (days.length == 1) return _Preset.weekly;
    return _Preset.custom;
  }

  void _pick(_Preset p) {
    final until = widget.value?.until;
    setState(() => _custom = p == _Preset.custom);
    widget.onChanged(switch (p) {
      _Preset.never => null,
      _Preset.daily => RepeatRule(days: RepeatRule.everyDay, until: until),
      _Preset.weekdays => RepeatRule(days: RepeatRule.weekdays, until: until),
      _Preset.weekly => RepeatRule(days: {widget.start.weekday}, until: until),
      _Preset.custom => RepeatRule(days: widget.value?.days ?? {widget.start.weekday}, until: until),
    });
  }

  void _toggle(int day) {
    final r = widget.value;
    if (r == null) return;
    final days = {...r.days};
    if (days.contains(day)) {
      if (days.length == 1) return; // at least one day
      days.remove(day);
    } else {
      days.add(day);
    }
    setState(() => _custom = true);
    widget.onChanged(r.copyWith(days: days));
  }

  Future<void> _pickEnd() async {
    final r = widget.value;
    if (r == null) return;
    final d = await pickDateTime(
      context,
      initial: r.until ?? widget.start.add(const Duration(days: 30)),
      first: widget.start,
      time: false,
    );
    if (d != null) widget.onChanged(r.copyWith(until: d));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = widget.value;
    final preset = _preset;
    final time = DateFormat.Hm().format(widget.start);
    final next = r?.upcoming(widget.start) ?? const <DateTime>[];
    return Card.outlined(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(Icons.event_repeat_rounded, color: scheme.primary),
              Gap.w8,
              Text('Repeat', style: theme.textTheme.titleMedium),
            ]),
            Gap.h8,
            Wrap(
              spacing: Gap.sm,
              runSpacing: Gap.sm,
              children: [
                for (final (p, label) in [
                  (_Preset.never, 'Does not repeat'),
                  (_Preset.daily, 'Every day'),
                  (_Preset.weekdays, 'Weekdays'),
                  (_Preset.weekly, 'Every ${DateFormat.EEEE().format(widget.start)}'),
                  (_Preset.custom, 'Custom days'),
                ])
                  ChoiceChip(
                    label: Text(label),
                    selected: preset == p,
                    onSelected: (_) => _pick(p),
                  ),
              ],
            ),
            if (r != null) ...[
              Gap.h16,
              Text('On these days', style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
              Gap.h8,
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var d = 1; d <= 7; d++)
                    Tooltip(
                      message: r.days.contains(d) ? '${_names[d - 1]}: included' : '${_names[d - 1]}: tap to include',
                      child: Semantics(
                        button: true,
                        selected: r.days.contains(d),
                        label: _names[d - 1],
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _toggle(d),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 150),
                            width: 40,
                            height: 40,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: r.days.contains(d) ? scheme.primary : Colors.transparent,
                              border: Border.all(color: r.days.contains(d) ? scheme.primary : scheme.outlineVariant),
                            ),
                            child: Text(
                              _letters[d - 1],
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: r.days.contains(d) ? scheme.onPrimary : scheme.onSurface,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Gap.h16,
              Text('Ends', style: theme.textTheme.labelLarge?.copyWith(color: scheme.onSurfaceVariant)),
              Gap.h8,
              Wrap(spacing: Gap.sm, children: [
                ChoiceChip(
                  label: const Text('Never'),
                  selected: r.until == null,
                  onSelected: (_) => widget.onChanged(r.copyWith(clearUntil: true)),
                ),
                ChoiceChip(
                  avatar: const Icon(Icons.event_outlined, size: 18),
                  label: Text(r.until == null ? 'On a date' : 'On ${DateFormat.yMMMd().format(r.until!)}'),
                  selected: r.until != null,
                  onSelected: (_) => _pickEnd(),
                ),
              ]),
              Gap.h16,
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(Gap.md),
                decoration: BoxDecoration(
                  color: scheme.primaryContainer.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${repeatDaysLabel(r.days)} at $time'
                      '${r.until == null ? '' : ', until ${DateFormat.yMMMd().format(r.until!)}'}',
                      style: theme.textTheme.titleSmall,
                    ),
                    if (next.isNotEmpty) ...[
                      Gap.h4,
                      Text(
                        'Next: ${next.map(DateFormat('EEE d MMM').format).join(' · ')}',
                        style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ] else ...[
                      Gap.h4,
                      Text('No meeting falls before the end date.', style: theme.textTheme.bodySmall?.copyWith(color: scheme.error)),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

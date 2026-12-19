import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/state_views.dart';
import '../data/contacts_repository.dart';

/// Pick several ChitChat contacts (RN ParticipantPickerSheet). Returns the
/// chosen uids, or null when the user backs out.
///
/// [minSelection] disables Done until enough people are picked. [disabled]
/// maps uid -> reason for people who cannot be picked (shown greyed out).
Future<List<String>?> pickContacts(
  BuildContext context, {
  required String title,
  List<String> initial = const [],
  int minSelection = 1,
  String doneLabel = 'Done',
  Map<String, String> disabled = const {},
}) =>
    Navigator.of(context).push<List<String>>(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _ContactPickerScreen(
        title: title,
        initial: initial,
        minSelection: minSelection,
        doneLabel: doneLabel,
        disabled: disabled,
      ),
    ));

class _ContactPickerScreen extends ConsumerStatefulWidget {
  const _ContactPickerScreen({
    required this.title,
    required this.initial,
    required this.minSelection,
    required this.doneLabel,
    required this.disabled,
  });

  final String title;
  final List<String> initial;
  final int minSelection;
  final String doneLabel;
  final Map<String, String> disabled;

  @override
  ConsumerState<_ContactPickerScreen> createState() => _ContactPickerScreenState();
}

class _ContactPickerScreenState extends ConsumerState<_ContactPickerScreen> {
  late final Set<String> _selected = {...widget.initial};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider);
    final canFinish = _selected.length >= widget.minSelection;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title),
            Text('${_selected.length} selected', style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
        actions: [
          TextButton(
            onPressed: canFinish ? () => Navigator.of(context).pop(_selected.toList()) : null,
            child: Text(widget.doneLabel),
          ),
        ],
      ),
      body: AsyncValueView(
        value: contacts,
        onRetry: () => ref.read(contactsProvider.notifier).refresh(),
        data: (snap) {
          if (snap.permission != ContactsPermission.granted && snap.onApp.isEmpty) {
            return EmptyState(
              icon: Icons.contacts_outlined,
              title: 'Allow contacts access',
              message: 'ChitChat uses your contacts to show which of them are on ChitChat.',
              actionLabel: 'Allow access',
              action: () => ref.read(contactsProvider.notifier).requestAccess(),
            );
          }
          final q = _query.toLowerCase();
          final list = snap.onApp
              .where((c) => q.isEmpty || c.name.toLowerCase().contains(q) || c.phone.contains(q))
              .toList();
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.sm),
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search name or number'),
                  onChanged: (v) => setState(() => _query = v.trim()),
                ),
              ),
              if (_selected.isNotEmpty)
                SizedBox(
                  height: 84,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Gap.lg),
                    children: [
                      for (final uid in _selected)
                        Builder(builder: (context) {
                          final c = snap.onApp.where((c) => c.uid == uid).firstOrNull;
                          final name = c?.name ?? 'Contact';
                          return Padding(
                            padding: const EdgeInsets.only(right: Gap.md),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(Radii.md),
                              onTap: () => setState(() => _selected.remove(uid)),
                              child: SizedBox(
                                width: 60,
                                child: Column(
                                  children: [
                                    Stack(children: [
                                      Avatar(name: name, photoPath: c?.photoPath, size: 48),
                                      const Positioned(
                                        right: 0,
                                        bottom: 0,
                                        child: CircleAvatar(radius: 9, child: Icon(Icons.close, size: 12)),
                                      ),
                                    ]),
                                    Gap.h4,
                                    Text(name.split(' ').first, maxLines: 1, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
                                  ],
                                ),
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ),
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        icon: Icons.people_outline,
                        title: q.isEmpty ? 'None of your contacts are on ChitChat yet' : 'No matching contacts',
                      )
                    : ListView.builder(
                        itemCount: list.length,
                        itemBuilder: (context, i) {
                          final c = list[i];
                          final uid = c.uid!;
                          final reason = widget.disabled[uid];
                          final on = _selected.contains(uid);
                          return ListTile(
                            enabled: reason == null,
                            leading: Avatar(name: c.name, photoPath: c.photoPath, size: 44),
                            title: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(reason ?? prettyPhone(c.phone)),
                            trailing: reason != null
                                ? const Icon(Icons.lock_outline)
                                : Checkbox.adaptive(value: on, onChanged: (_) => _toggle(uid)),
                            onTap: reason == null ? () => _toggle(uid) : null,
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _toggle(String uid) => setState(() => _selected.contains(uid) ? _selected.remove(uid) : _selected.add(uid));
}

import '../../../core/widgets/app_sheet.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../../core/storage/media_service.dart';
import '../../devices/companion_guard.dart';
import '../data/status_repository.dart';
import '../domain/status_models.dart';
import '../widgets/my_status_extras.dart';
import '../widgets/status_insights_sheet.dart';
import '../widgets/status_privacy_sheet.dart';
import '../providers/status_upload.dart';
import '../widgets/status_actions.dart';
import '../widgets/status_thumb.dart';
import 'status_archive_screen.dart';
import 'status_picker_screen.dart';
import 'status_viewer_screen.dart'
    show StatusViewersSheet, statusReactionsProvider, statusViewsProvider;

/// "Everyone"-style label for one status's audience.
String _audienceLabel(StatusItem s) => switch (s.audience) {
  'closeFriends' => 'Close friends',
  'except' => 'My contacts except…',
  'only' => 'Only shared with…',
  _ => 'My contacts',
};

/// My status (WhatsApp): my active updates with views and likes, a "…"
/// menu each, Add status, and Edit to select and delete several.
class MyStatusesScreen extends ConsumerStatefulWidget {
  const MyStatusesScreen({super.key});

  @override
  ConsumerState<MyStatusesScreen> createState() => _MyStatusesScreenState();
}

class _MyStatusesScreenState extends ConsumerState<MyStatusesScreen> {
  bool _editing = false;
  final _selected = <String>{};

  @override
  Widget build(BuildContext context) {
    final mine = ref.watch(myStatusesProvider);
    final items = (mine.value ?? const <StatusItem>[]).reversed
        .toList(); // newest first
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    final chosen = [for (final s in items) if (_selected.contains(s.id)) s];
    return Scaffold(
      backgroundColor: groupedBackground(context),
      bottomNavigationBar: AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: _editing
            ? _SelectionBar(
                count: chosen.length,
                onShare: () => StatusActions.shareAll(context, ref, chosen),
                onForward: () => StatusActions.forwardAll(context, ref, chosen),
                onDelete: () => _delete(chosen),
              )
            : const SizedBox(width: double.infinity),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  _editing
                      ? TextButton(
                          onPressed: items.isEmpty
                              ? null
                              : () => setState(() {
                                    final all = _selected.length == items.length;
                                    _selected
                                      ..clear()
                                      ..addAll(all ? const <String>[] : items.map((s) => s.id));
                                  }),
                          child: Text(_selected.length == items.length && items.isNotEmpty ? 'Deselect all' : 'Select all'),
                        )
                      : RoundIconButton(
                          icon: Icons.chevron_left_rounded,
                          tooltip: 'Back',
                          onPressed: () => context.pop(),
                        ),
                  Expanded(
                    child: Text(
                      _editing
                          ? (_selected.isEmpty ? 'Select statuses' : '${_selected.length} selected')
                          : 'My status',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: items.isEmpty && !_editing
                        ? null
                        : () => setState(() {
                              _editing = !_editing;
                              _selected.clear();
                            }),
                    child: Text(
                      _editing ? 'Done' : 'Edit',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: mine.isLoading && !mine.hasValue
                  ? const Center(child: CircularProgressIndicator.adaptive())
                  : SlidableAutoCloseBehavior(child: ListView(
                      padding: const EdgeInsets.only(bottom: 40),
                      children: [
                        const StatusWeekCard(),
                        GroupedSection(
                          children: [
                            for (final u in ref.watch(statusUploadsProvider))
                              _UploadingRow(upload: u),
                            for (final s in items)
                              // Swipe left to delete (no delete buttons).
                              Slidable(
                                key: ValueKey(s.id),
                                groupTag: 'my-status',
                                endActionPane: ActionPane(
                                  motion: const DrawerMotion(),
                                  extentRatio: 0.24,
                                  dismissible: DismissiblePane(
                                    onDismissed: () {},
                                    confirmDismiss: () async {
                                      await _delete([s]);
                                      return false;
                                    },
                                  ),
                                  children: [
                                    SlidableAction(
                                      onPressed: (_) => _delete([s]),
                                      backgroundColor: const Color(0xFFE5253B),
                                      foregroundColor: Colors.white,
                                      icon: Icons.delete_outline_rounded,
                                      label: 'Delete',
                                    ),
                                  ],
                                ),
                                child: _MyStatusRow(
                                item: s,
                                editing: _editing,
                                selected: _selected.contains(s.id),
                                onTap: _editing
                                    ? () => setState(
                                        () => _selected.contains(s.id)
                                            ? _selected.remove(s.id)
                                            : _selected.add(s.id),
                                      )
                                    : () => context.push(
                                        Uri(
                                          path: Routes.statusViewer(
                                            ref.read(currentUidProvider)!,
                                          ),
                                          queryParameters: {'start': s.id},
                                        ).toString(),
                                      ),
                                onMenu: () => _menu(context, s),
                              ),
                              ),
                            if (!_editing)
                              InkWell(
                                onTap: () => openStatusPicker(context),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Container(
                                        width: 52,
                                        height: 52,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface
                                              .withValues(alpha: 0.08),
                                        ),
                                        child: const Icon(
                                          Icons.add_rounded,
                                          size: 28,
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      const Text(
                                        'Add status',
                                        style: TextStyle(fontSize: 16.5),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const ScheduledStatusSection(),
                        const StatusDraftsSection(),
                        GroupedSection(
                          children: [
                            ListTile(
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.inventory_2_outlined, color: Theme.of(context).colorScheme.primary, size: 22),
                              ),
                              title: const Text('Status archive'),
                              subtitle: Text(
                                () {
                                  final n = ref.watch(statusArchiveProvider).value?.length;
                                  return n == null ? 'Expired updates, kept 30 days' : '$n archived · only you can see these';
                                }(),
                              ),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(builder: (_) => const StatusArchiveScreen()),
                              ),
                            ),
                            ListTile(
                              leading: Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(Icons.lock_outline_rounded, color: Theme.of(context).colorScheme.primary, size: 22),
                              ),
                              title: const Text('Status privacy'),
                              subtitle: const Text('Who can see your updates'),
                              trailing: const Icon(Icons.chevron_right_rounded),
                              onTap: () => showStatusPrivacySheet(context),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 36),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                WidgetSpan(
                                  child: Icon(
                                    Icons.lock_rounded,
                                    size: 13,
                                    color: muted,
                                  ),
                                ),
                                const TextSpan(
                                  text: ' Your status updates are only shared with the people you choose. They disappear after 24 hours and move to your archive.',
                                ),
                              ],
                            ),
                            textAlign: TextAlign.center,
                            style: TextStyle(fontSize: 13, color: muted),
                          ),
                        ),
                      ],
                    )),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _menu(BuildContext context, StatusItem s) async {
    final v = await showChoiceSheet<String>(
      context,
      choices: [
        const Choice('views', 'Viewed by', icon: Icons.visibility_outlined),
        const Choice('insights', 'Insights', icon: Icons.insights_rounded),
        if (!s.isText && !s.isVoice)
          const Choice('caption', 'Edit caption', icon: Icons.edit_outlined),
        if (s.mediaPath != null)
          const Choice('share', 'Share', icon: Icons.ios_share_rounded),
        const Choice(
          'delete',
          'Delete',
          icon: Icons.delete_outline_rounded,
          destructive: true,
        ),
      ],
    );
    if (!context.mounted || v == null) return;
    switch (v) {
      case 'views':
        await showAppSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (_) => StatusViewersSheet(item: s),
        );
      case 'insights':
        await showStatusInsightsSheet(context, s);
      case 'caption':
        if (await blockIfCompanion(context, 'edit status updates') ||
            !context.mounted) {
          return;
        }
        final text = await promptText(
          context,
          title: 'Edit caption',
          initial: s.caption,
          hint: 'Add a caption…',
          maxLength: 700,
        );
        if (text != null && context.mounted) {
          await runWithProgress(
            context,
            () => ref.read(statusRepositoryProvider).updateCaption(s.id, text),
          );
        }
      case 'share':
        final url = await ref.read(mediaServiceProvider).url(s.mediaPath!);
        await SharePlus.instance.share(ShareParams(uri: Uri.parse(url)));
      case 'delete':
        await _delete([s]);
    }
  }

  Future<void> _delete(List<StatusItem> items) async {
    if (await blockIfCompanion(context, 'delete status updates') || !mounted) {
      return;
    }
    final ok = await confirm(
      context,
      title: items.length == 1
          ? 'Delete status update?'
          : 'Delete ${items.length} status updates?',
      message: 'They will be deleted for everyone who received them.',
      confirmLabel: 'Delete',
      destructive: true,
    );
    if (!ok || !mounted) return;
    final repo = ref.read(statusRepositoryProvider);
    await runWithProgress(context, () => Future.wait(items.map(repo.delete)));
    if (mounted) {
      setState(() {
        _selected.clear();
        if ((ref.read(myStatusesProvider).value?.length ?? 0) <= items.length) {
          _editing = false;
        }
      });
    }
  }
}

class _MyStatusRow extends ConsumerWidget {
  const _MyStatusRow({
    required this.item,
    required this.editing,
    required this.selected,
    required this.onTap,
    required this.onMenu,
  });
  final StatusItem item;
  final bool editing;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback onMenu;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final views = ref.watch(statusViewsProvider(item.id)).value?.length;
    final likes =
        ref
            .watch(statusReactionsProvider(item.id))
            .value
            ?.where((r) => r.liked || r.emoji != null)
            .length ??
        0;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
        child: Row(
          children: [
            AnimatedSize(
              duration: const Duration(milliseconds: 200),
              child: editing
                  ? Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Icon(
                        selected
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                        size: 26,
                      ),
                    )
                  : const SizedBox.shrink(),
            ),
            SizedBox(
              width: 52,
              height: 52,
              child: ClipOval(child: _Thumb(item: item)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        views == null
                            ? '…'
                            : '$views ${views == 1 ? 'view' : 'views'}',
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (likes > 0) ...[
                        Text(
                          '  •  ',
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        Icon(
                          Icons.favorite_rounded,
                          size: 16,
                          color: scheme.primary,
                        ),
                        if (likes > 1)
                          Text(
                            ' $likes',
                            style: TextStyle(color: scheme.onSurfaceVariant),
                          ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${_ago(item.createdAt)}  •  ${_audienceLabel(item)}',
                    style: TextStyle(
                      fontSize: 14,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!editing)
              Builder(
                builder: (ctx) => IconButton(
                  tooltip: 'More',
                  icon: const Icon(Icons.more_horiz_rounded),
                  onPressed: () {
                    // The glass menu pops out from this button.
                    GlassAnchor.set(anchorOf(ctx));
                    onMenu();
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  static String _ago(DateTime? t) {
    if (t == null) return 'Sending…';
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return 'Just now';
    if (d.inMinutes < 60) return '${d.inMinutes}m ago';
    return '${d.inHours}h ago';
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.item});
  final StatusItem item;

  @override
  Widget build(BuildContext context) => StatusThumb(item: item);
}

/// A status still uploading (or failed) above the posted ones.
class _UploadingRow extends ConsumerWidget {
  const _UploadingRow({required this.upload});
  final StatusUpload upload;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final failed = upload.failed;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(children: [
        SizedBox(
          width: 52,
          height: 52,
          child: Stack(alignment: Alignment.center, children: [
            CircularProgressIndicator(
              value: failed ? 1 : (upload.progress > 0 ? upload.progress : null),
              strokeWidth: 3,
              color: failed ? scheme.error : scheme.primary,
            ),
            Icon(failed ? Icons.error_outline_rounded : upload.icon, color: failed ? scheme.error : scheme.onSurfaceVariant),
          ]),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(failed ? 'Upload failed' : 'Uploading…', style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(
              failed ? (upload.error ?? 'Tap retry to try again') : '${upload.label} · ${(upload.progress * 100).round()}%',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
            ),
          ]),
        ),
        if (failed) ...[
          TextButton(onPressed: () => ref.read(statusUploadsProvider.notifier).retry(upload.id), child: const Text('Retry')),
          IconButton(
            tooltip: 'Discard',
            icon: const Icon(Icons.close_rounded),
            onPressed: () => ref.read(statusUploadsProvider.notifier).discard(upload.id),
          ),
        ],
      ]),
    );
  }
}

/// Bottom bar while selecting: share, forward, delete.
class _SelectionBar extends StatelessWidget {
  const _SelectionBar({required this.count, required this.onShare, required this.onForward, required this.onDelete});
  final int count;
  final VoidCallback onShare;
  final VoidCallback onForward;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final on = count > 0;
    Widget action(IconData icon, String label, VoidCallback tap, {Color? color}) => Expanded(
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: on ? tap : null,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 24, color: on ? (color ?? scheme.primary) : scheme.onSurface.withValues(alpha: 0.3)),
                const SizedBox(height: 3),
                Text(label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: on ? (color ?? scheme.onSurface) : scheme.onSurface.withValues(alpha: 0.3),
                    )),
              ]),
            ),
          ),
        );
    return Material(
      color: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1C1C1E) : Colors.white,
      elevation: 8,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: Row(children: [
            action(Icons.ios_share_rounded, 'Share', onShare),
            action(Icons.forward_rounded, 'Forward', onForward),
            action(Icons.delete_outline_rounded, 'Delete', onDelete, color: const Color(0xFFE5253B)),
          ]),
        ),
      ),
    );
  }
}

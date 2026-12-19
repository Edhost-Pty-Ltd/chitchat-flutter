import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/swipe_delete.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../../core/widgets/ios_chrome.dart';
import '../../../app/brand_config.dart';
import '../../profile/providers/display_name.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../providers/call_controller.dart';

/// Calls tab: history with missed calls in red, tap to call back.
class CallsScreen extends ConsumerStatefulWidget {
  const CallsScreen({super.key});
  @override
  ConsumerState<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends ConsumerState<CallsScreen> {
  @override
  void initState() {
    super.initState();
    // Seen on open: clears the tab badge (RN markCallsSeen on focus).
    WidgetsBinding.instance.addPostFrameCallback((_) => _markSeen());
  }

  Future<void> _markSeen() async {
    final uid = ref.read(currentUidProvider);
    final list = ref.read(callHistoryProvider).value;
    if (uid != null && list != null) await ref.read(callRepositoryProvider).markAllSeen(uid, list).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(callHistoryProvider, (_, next) {
      if (next.hasValue) _markSeen();
    });
    final history = ref.watch(callHistoryProvider);
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: dark ? Theme.of(context).scaffoldBackgroundColor : Colors.white,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(slivers: [
          SliverToBoxAdapter(
            child: TopButtonsBar(
              leading: [
                RoundIconButton(icon: Icons.more_horiz_rounded, tooltip: 'More', onPressed: () => _more(context)),
              ],
              trailing: [
                RoundIconButton(
                  icon: Icons.add_rounded,
                  tooltip: 'New call',
                  filled: true,
                  onPressed: () => context.push(Routes.contacts, extra: 'call'),
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: LargeTitle('Calls')),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
              child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                _QuickAction(icon: Icons.call_outlined, label: 'Call', onTap: () => context.push(Routes.contacts, extra: 'call')),
                if (brand.features.videoCalls)
                  _QuickAction(icon: Icons.videocam_outlined, label: 'Video', onTap: () => context.push(Routes.contacts, extra: 'call')),
                if (brand.features.calendar)
                  _QuickAction(icon: Icons.calendar_month_outlined, label: 'Schedule', onTap: () => context.push(Routes.newMeeting)),
                if (brand.features.meetingRooms)
                  _QuickAction(icon: Icons.link_rounded, label: 'Call link', onTap: () => context.push(Routes.newMeeting)),
              ]),
            ),
          ),
          ...history.when(
            loading: () => [const SliverFillRemaining(hasScrollBody: false, child: Center(child: CircularProgressIndicator.adaptive()))],
            error: (e, _) => [SliverFillRemaining(hasScrollBody: false, child: ErrorView(error: e, onRetry: () => ref.invalidate(callHistoryProvider)))],
            data: (list) => list.isEmpty
                ? [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: EmptyState(
                        icon: Icons.call_outlined,
                        title: 'No calls yet',
                        message: 'Voice and video calls you make or receive appear here.',
                        action: () => context.push(Routes.contacts, extra: 'call'),
                        actionLabel: 'Make a call',
                      ),
                    ),
                  ]
                : [
                    const SliverToBoxAdapter(
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(20, 4, 20, 6),
                        child: Text('Recent', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700)),
                      ),
                    ),
                    SliverList.builder(
                      itemCount: list.length,
                      itemBuilder: (ctx, i) => SwipeToDelete(
                        key: ValueKey(list[i].callId),
                        onDelete: () => ref.read(callRepositoryProvider).deleteEntry(ref.read(currentUidProvider)!, list[i].callId),
                        child: _CallTile(entry: list[i], showDivider: i < list.length - 1),
                      ),
                    ),
                  ],
          ),
          tabBarClearance,
        ]),
      ),
    );
  }

  Future<void> _more(BuildContext context) async {
    final v = await showChoiceSheet<String>(
      context,
      choices: const [Choice('clear', 'Clear call history', icon: Icons.delete_outline, destructive: true)],
    );
    if (v == 'clear' && context.mounted && await confirm(context, title: 'Clear call history?', confirmLabel: 'Clear', destructive: true)) {
      await ref.read(callRepositoryProvider).clearHistory(ref.read(currentUidProvider)!);
    }
  }
}

/// Round action button with a label (WhatsApp Calls header).
class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return InkWell(
      borderRadius: BorderRadius.circular(40),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Column(children: [
          Container(
            width: 60,
            height: 60,
            decoration: BoxDecoration(color: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5), shape: BoxShape.circle),
            child: Icon(icon, size: 26, color: scheme.onSurface),
          ),
          const SizedBox(height: 6),
          Text(label, style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        ]),
      ),
    );
  }
}

class _CallTile extends ConsumerWidget {
  const _CallTile({required this.entry, required this.showDivider});
  final CallHistoryEntry entry;
  final bool showDivider;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final name = ref.watch(displayNameProvider(entry.otherUid));
    final shown = name.isEmpty ? entry.otherName : name;
    final video = entry.type == CallType.video;
    final label = switch (entry.status) {
      'missed' => 'Missed',
      'rejected' => entry.incoming ? 'Declined' : 'Outgoing',
      'busy' => 'Busy',
      'no_answer' => 'No answer',
      _ => entry.incoming ? 'Incoming' : 'Outgoing',
    };
    final duration = entry.status == 'completed' && (entry.durationSec ?? 0) > 0
        ? ' · ${durationLabel(Duration(seconds: entry.durationSec!))}'
        : '';
    return InkWell(
      // Tap the row to call back (WhatsApp); the (i) opens the contact.
      onTap: () => ref.read(callControllerProvider.notifier).startCall(context, entry.otherUid, video: video),
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(children: [
          Avatar(name: shown, photoPath: entry.otherPhotoPath, size: 44),
          const SizedBox(width: 14),
          Expanded(
            child: Container(
              padding: const EdgeInsets.fromLTRB(0, 10, 6, 10),
              decoration: BoxDecoration(
                border: showDivider ? Border(bottom: BorderSide(color: theme.dividerColor.withValues(alpha: 0.45), width: 0.5)) : null,
              ),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(shown,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w500, color: entry.missed ? AppColors.danger : null)),
                    const SizedBox(height: 2),
                    Row(children: [
                      Icon(video ? Icons.videocam_rounded : (entry.incoming ? Icons.call_received_rounded : Icons.call_made_rounded),
                          size: 15, color: entry.missed ? AppColors.danger : muted),
                      const SizedBox(width: 4),
                      Flexible(child: Text('$label$duration', maxLines: 1, style: TextStyle(fontSize: 14, color: muted))),
                    ]),
                  ]),
                ),
                Text(chatListStamp(entry.createdAt), style: TextStyle(fontSize: 14, color: muted)),
                IconButton(
                  tooltip: 'Contact info',
                  icon: const Icon(Icons.info_outline_rounded),
                  onPressed: () => context.push(Routes.user(entry.otherUid)),
                ),
              ]),
            ),
          ),
        ]),
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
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
import '../../../core/data/countries.dart';
import '../../../core/firebase/functions_api.dart';
import 'call_link_screen.dart';
import '../../../core/platform/platform_info.dart';
import '../../profile/providers/display_name.dart';
import '../data/call_repository.dart';
import '../domain/call_models.dart';
import '../providers/call_controller.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/desktop_split.dart';
import '../../../core/widgets/responsive_layout.dart';

/// Calls tab: history with missed calls in red, tap to call back.
class CallsScreen extends ConsumerStatefulWidget {
  const CallsScreen({super.key});
  @override
  ConsumerState<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends ConsumerState<CallsScreen> {
  Future<void> _createCallLink(
    BuildContext context,
    WidgetRef ref, {
    required bool video,
  }) async {
    final type = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Create call link'),
        content: const Text('Anyone with the link can join this call.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voice'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Video'),
          ),
        ],
      ),
    );
    if (type == null || !context.mounted) return;
    try {
      final r = await runWithProgress<({String code, String url})>(
        context,
        () => ref.read(functionsApiProvider).createCallLink(video: type),
        label: 'Creating link...',
      );
      if (r == null || !context.mounted) return;
      await showAppSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => CallLinkSheet(code: r.code),
      );
    } catch (e) {
      if (context.mounted) showError(context, e);
    }
  }

  @override
  void initState() {
    super.initState();
    // Seen on open: clears the tab badge (RN markCallsSeen on focus).
    WidgetsBinding.instance.addPostFrameCallback((_) => _markSeen());
  }

  Future<void> _markSeen() async {
    final uid = ref.read(currentUidProvider);
    final list = ref.read(callHistoryProvider).value;
    if (uid != null && list != null) {
      await ref
          .read(callRepositoryProvider)
          .markAllSeen(uid, list)
          .catchError((_) {});
    }
  }

  @override
  Widget build(BuildContext context) =>
      DesktopSplit(list: _buildList(context), detail: const _CallsDetail());

  Widget _buildList(BuildContext context) {
    ref.listen(callHistoryProvider, (_, next) {
      if (next.hasValue) _markSeen();
    });
    final history = ref.watch(callHistoryProvider);
    final brand = ref.watch(brandProvider);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: dark
          ? Theme.of(context).scaffoldBackgroundColor
          : Colors.white,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(
              child: TopButtonsBar(
                title: 'Calls',
                leading: [
                  RoundIconButton(
                    icon: Icons.more_horiz_rounded,
                    tooltip: 'More',
                    onPressed: () => _more(context),
                  ),
                ],
                trailing: [
                  RoundIconButton(
                    icon: Icons.add_rounded,
                    tooltip: 'New call',
                    filled: true,
                    onPressed: () =>
                        context.push(Routes.contacts, extra: 'call'),
                  ),
                ],
              ),
            ),
            const SliverToBoxAdapter(child: LargeTitle('Calls')),
            // Desktop: these actions are in the pane beside the list.
            if (!ResponsiveLayout.isDesktop(context))
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                    children: [
                      _QuickAction(
                        icon: Icons.call_outlined,
                        label: 'Call',
                        onTap: () =>
                            context.push(Routes.contacts, extra: 'call'),
                      ),
                      _QuickAction(
                        icon: Icons.dialpad_rounded,
                        label: 'Keypad',
                        onTap: () => showDialPad(context),
                      ),
                      if (brand.features.videoCalls)
                        _QuickAction(
                          icon: Icons.videocam_outlined,
                          label: 'Video',
                          onTap: () =>
                              context.push(Routes.contacts, extra: 'call'),
                        ),
                      if (brand.features.calendar)
                        _QuickAction(
                          icon: Icons.calendar_month_outlined,
                          label: 'Schedule',
                          onTap: () => context.push(Routes.newMeeting),
                        ),
                      if (brand.features.meetingRooms)
                        _QuickAction(
                          icon: Icons.link_rounded,
                          label: 'Call link',
                          onTap: () =>
                              _createCallLink(context, ref, video: false),
                        ),
                    ],
                  ),
                ),
              ),
            ...history.when(
              loading: () => [
                const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator.adaptive()),
                ),
              ],
              error: (e, _) => [
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: ErrorView(
                    error: e,
                    onRetry: () => ref.invalidate(callHistoryProvider),
                  ),
                ),
              ],
              data: (list) => list.isEmpty
                  ? [
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: EmptyState(
                          icon: Icons.call_outlined,
                          title: 'No calls yet',
                          message: 'Voice and video calls you make or receive appear here.',
                          action: () =>
                              context.push(Routes.contacts, extra: 'call'),
                          actionLabel: 'Make a call',
                        ),
                      ),
                    ]
                  : [
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(20, 4, 20, 6),
                          child: Text(
                            'Recent',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                      SliverList.builder(
                        itemCount: list.length,
                        itemBuilder: (ctx, i) => SwipeToDelete(
                          key: ValueKey(list[i].callId),
                          onDelete: () => ref
                              .read(callRepositoryProvider)
                              .deleteEntry(
                                ref.read(currentUidProvider)!,
                                list[i].callId,
                              ),
                          child: _CallTile(
                            entry: list[i],
                            showDivider: i < list.length - 1,
                          ),
                        ),
                      ),
                    ],
            ),
            tabBarClearance,
          ],
        ),
      ),
    );
  }

  Future<void> _more(BuildContext context) async {
    final v = await showChoiceSheet<String>(
      context,
      choices: const [
        Choice(
          'clear',
          'Clear call history',
          icon: Icons.delete_outline,
          destructive: true,
        ),
      ],
    );
    if (v == 'clear' &&
        context.mounted &&
        await confirm(
          context,
          title: 'Clear call history?',
          confirmLabel: 'Clear',
          destructive: true,
        )) {
      await ref
          .read(callRepositoryProvider)
          .clearHistory(ref.read(currentUidProvider)!);
    }
  }
}

/// Round action button with a label (WhatsApp Calls header).
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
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
        child: Column(
          children: [
            Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                color: dark ? const Color(0xFF1F2633) : const Color(0xFFF0F2F5),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 26, color: scheme.onSurface),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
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
    final shown = entry.isGroup
        ? callPeopleTitle(ref, entry)
        : (name.isEmpty ? entry.otherName : name);
    final video = entry.type == CallType.video;
    // A call I was added to and missed: green while it goes on (tap to
    // join), red once it is over.
    final live = entry.stillGoing;
    final ended =
        entry.incoming &&
        entry.isGroup &&
        (entry.status == 'missed' || entry.status == 'rejected');
    final Color? colour = live
        ? const Color(0xFF25D366)
        : (entry.missed || ended ? AppColors.danger : null);
    final label = live
        ? 'Ongoing · Tap to join'
        : switch (entry.status) {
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
      onTap: () => _onTap(context, ref, shown, video),
      child: Padding(
        padding: const EdgeInsets.only(left: 16),
        child: Row(
          children: [
            Avatar(
              name: shown,
              photoPath: entry.isGroup ? null : entry.otherPhotoPath,
              isGroup: entry.isGroup,
              size: 44,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(0, 10, 6, 10),
                decoration: BoxDecoration(
                  border: showDivider
                      ? Border(
                          bottom: BorderSide(
                            color: theme.dividerColor.withValues(alpha: 0.45),
                            width: 0.5,
                          ),
                        )
                      : null,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            shown,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w500,
                              color: colour,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Icon(
                                video
                                    ? Icons.videocam_rounded
                                    : (entry.incoming
                                          ? Icons.call_received_rounded
                                          : Icons.call_made_rounded),
                                size: 15,
                                color: colour ?? muted,
                              ),
                              const SizedBox(width: 4),
                              Flexible(
                                child: Text(
                                  '$label$duration',
                                  maxLines: 1,
                                  style: TextStyle(fontSize: 14, color: muted),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      chatListStamp(entry.createdAt),
                      style: TextStyle(fontSize: 14, color: muted),
                    ),
                    if (!entry.isGroup)
                      IconButton(
                        tooltip: 'Contact info',
                        icon: const Icon(Icons.info_outline_rounded),
                        onPressed: () =>
                            context.push(Routes.user(entry.otherUid)),
                      )
                    else
                      const SizedBox(width: 12),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onTap(
    BuildContext context,
    WidgetRef ref,
    String title,
    bool video,
  ) async {
    final calls = ref.read(callControllerProvider.notifier);
    if (entry.stillGoing) {
      final join = await confirm(
        context,
        title: 'Join this call?',
        message:
            '$title ${entry.participants.length > 1 ? 'are' : 'is'} still on the call.',
        confirmLabel: 'Join',
      );
      if (join && context.mounted) {
        await calls.joinOngoing(context, entry.callId, title: title);
      }
      return;
    }
    if (entry.isGroup) {
      await calls.startGroupCall(
        context,
        entry.participants,
        video: video,
        title: title,
      );
    } else {
      await calls.startCall(context, entry.otherUid, video: video);
    }
  }
}

/// The people on a group call, as this phone knows them: the name saved in
/// contacts, else their number. "A", "A & B", "A, B & C".
String callPeopleTitle(WidgetRef ref, CallHistoryEntry e) {
  final names = [
    for (final uid in e.participants)
      () {
        final n = ref.watch(displayNameProvider(uid));
        return n.isNotEmpty ? n : (e.otherNames[uid] ?? 'Someone');
      }(),
  ];
  return joinNames(names);
}

String joinNames(List<String> names) {
  if (names.isEmpty) return 'Group call';
  if (names.length == 1) return names.first;
  return '${names.sublist(0, names.length - 1).join(', ')} & ${names.last}';
}

/// Keypad: dial a number to call someone who is not in my contacts. On
/// ChitChat: a ChitChat voice or video call. Not on it: invite them, or call
/// them on the phone network.
Future<void> showDialPad(BuildContext context) => showAppSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: false,
  builder: (_) => const _DialPad(),
);

class _DialPad extends ConsumerStatefulWidget {
  const _DialPad();

  @override
  ConsumerState<_DialPad> createState() => _DialPadState();
}

class _DialPadState extends ConsumerState<_DialPad> {
  String _number = '';
  bool _busy = false;

  static const _keys = [
    ('1', ''),
    ('2', 'ABC'),
    ('3', 'DEF'),
    ('4', 'GHI'),
    ('5', 'JKL'),
    ('6', 'MNO'),
    ('7', 'PQRS'),
    ('8', 'TUV'),
    ('9', 'WXYZ'),
    ('*', ''),
    ('0', '+'),
    ('#', ''),
  ];

  void _press(String k) {
    HapticFeedback.selectionClick();
    setState(() => _number += k);
  }

  void _back() {
    if (_number.isEmpty) return;
    HapticFeedback.selectionClick();
    setState(() => _number = _number.substring(0, _number.length - 1));
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.replaceAll(RegExp(r'[^\d+*#]'), '') ?? '';
    if (text.isNotEmpty) setState(() => _number = text);
  }

  String _region() {
    final mine = ref.read(authUserProvider).value?.phoneNumber;
    if (mine == null) return kDefaultCountryCode;
    try {
      return PhoneNumber.parse(mine).isoCode.name;
    } catch (_) {
      return kDefaultCountryCode;
    }
  }

  Future<void> _call({required bool video}) async {
    final e164 = toE164(_number, defaultCountry: _region());
    if (e164 == null) {
      showSnack(context, 'Enter a full phone number.', error: true);
      return;
    }
    if (e164 == ref.read(authUserProvider).value?.phoneNumber) {
      showSnack(context, 'That is your own number.', error: true);
      return;
    }
    setState(() => _busy = true);
    List<Map<String, dynamic>> found = const [];
    try {
      found = await ref.read(functionsApiProvider).matchContacts([e164]);
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        showError(context, e);
      }
      return;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    final uid =
        found.where((m) => m['phoneNumber'] == e164).firstOrNull?['uid']
            as String? ??
        found.firstOrNull?['uid'] as String?;
    final nav = Navigator.of(context);
    final calls = ref.read(callControllerProvider.notifier);
    if (uid != null) {
      nav.pop();
      // The sheet is gone: call from the app's navigator.
      final ctx = ref
          .read(goRouterProvider)
          .routerDelegate
          .navigatorKey
          .currentContext;
      if (ctx != null && ctx.mounted) {
        await calls.startCall(ctx, uid, video: video);
      }
      return;
    }
    await _notOnApp(e164);
  }

  Future<void> _notOnApp(String e164) async {
    final brand = ref.read(brandProvider);
    final choice = await showChoiceSheet<String>(
      context,
      title: '${prettyPhone(e164)} is not on ${brand.appName}',
      choices: [
        Choice(
          'invite',
          'Invite to ${brand.appName}',
          icon: Icons.person_add_alt_1_rounded,
        ),
        const Choice('phone', 'Call with phone', icon: Icons.phone_rounded),
      ],
    );
    if (!mounted || choice == null) return;
    if (choice == 'phone') {
      await launchUrl(Uri(scheme: 'tel', path: e164));
      return;
    }
    final message = brand.inviteMessage;
    final encoded = Uri.encodeComponent(message);
    // iOS Messages reads `&body=`, Android reads `?body=`.
    final sms = Uri.parse(
      PlatformInfo.isIOS
          ? 'sms:$e164&body=$encoded'
          : 'sms:$e164?body=$encoded',
    );
    try {
      if (await launchUrl(sms)) return;
    } catch (_) {}
    try {
      await SharePlus.instance.share(ShareParams(text: message));
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final brand = ref.watch(brandProvider);
    final pretty = _number.startsWith('+') || _number.length > 6
        ? _formatted()
        : _number;
    // Cover the bottom nav bar: pad by the system bottom inset (home indicator
    // / gesture bar) so the green call button sits above it, not under it.
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    // Keys scale with the width: keep phone proportions in wide windows
    // (desktop, tablet), and scroll if the window is short.
    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Padding(
            padding: EdgeInsets.fromLTRB(24, 8, 24, bottomInset + 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: scheme.onSurface.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 18),
                GestureDetector(
                  onLongPress: _paste,
                  child: SizedBox(
                    height: 48,
                    child: FittedBox(
                      child: Text(
                        _number.isEmpty ? 'Enter a number' : pretty,
                        style: TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w500,
                          color: _number.isEmpty
                              ? scheme.onSurfaceVariant
                              : scheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 12,
                  crossAxisSpacing: 24,
                  childAspectRatio: 1.35,
                  children: [
                    for (final (digit, letters) in _keys)
                      Material(
                        color: scheme.surfaceContainerHighest,
                        shape: const CircleBorder(),
                        child: InkWell(
                          customBorder: const CircleBorder(),
                          onTap: () => _press(digit),
                          // Long press 0 for +, as on a phone.
                          onLongPress: digit == '0' ? () => _press('+') : null,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                digit,
                                style: const TextStyle(
                                  fontSize: 28,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (letters.isNotEmpty)
                                Text(
                                  letters,
                                  style: TextStyle(
                                    fontSize: 10,
                                    letterSpacing: 1.5,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    if (brand.features.videoCalls)
                      IconButton.filledTonal(
                        tooltip: 'Video call',
                        iconSize: 28,
                        onPressed: _busy || _number.isEmpty
                            ? null
                            : () => _call(video: true),
                        icon: const Icon(Icons.videocam_rounded),
                      )
                    else
                      const SizedBox(width: 56),
                    SizedBox(
                      width: 72,
                      height: 72,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          shape: const CircleBorder(),
                          padding: EdgeInsets.zero,
                          backgroundColor: const Color(0xFF25D366),
                        ),
                        onPressed: _busy || _number.isEmpty
                            ? null
                            : () => _call(video: false),
                        child: _busy
                            ? const SizedBox(
                                width: 26,
                                height: 26,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2.5,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(
                                Icons.call_rounded,
                                size: 32,
                                color: Colors.white,
                              ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Delete',
                      iconSize: 28,
                      onPressed: _number.isEmpty ? null : _back,
                      onLongPress: _number.isEmpty
                          ? null
                          : () => setState(() => _number = ''),
                      icon: const Icon(Icons.backspace_outlined),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _formatted() {
    final e164 = toE164(_number, defaultCountry: _region());
    return e164 == null ? _number : prettyPhone(e164);
  }
}

/// Desktop: the pane beside the call list (WhatsApp for Mac).
class _CallsDetail extends ConsumerWidget {
  const _CallsDetail();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final accent = Theme.of(context).colorScheme.primary;
    return Column(
      children: [
        Expanded(
          child: Center(
            child: Wrap(
              spacing: 14,
              runSpacing: 14,
              alignment: WrapAlignment.center,
              children: [
                DesktopActionTile(
                  icon: Icons.videocam_outlined,
                  label: 'Start call',
                  accent: accent,
                  onTap: () => context.push(Routes.contacts, extra: 'call'),
                ),
                if (brand.features.meetingRooms)
                  DesktopActionTile(
                    icon: Icons.add_link_rounded,
                    label: 'New call link',
                    onTap: () => context.push(Routes.newMeeting),
                  ),
                DesktopActionTile(
                  icon: Icons.dialpad_rounded,
                  label: 'Call a number',
                  onTap: () => showDialPad(context),
                ),
              ],
            ),
          ),
        ),
        const DesktopPaneFooter(
          'Your calls are private between you and the people you call',
        ),
      ],
    );
  }
}

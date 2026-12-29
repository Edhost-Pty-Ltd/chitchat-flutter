import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session.dart';
import '../providers/call_controller.dart';

final _previewProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, code) => ref.read(functionsApiProvider).previewCallLink(code));

/// A call-link sheet: shows who created it, the type (audio/video),
/// then a Join button (or Start for the creator) that starts a LiveKit
/// call in the room "link_<code>".
class CallLinkSheet extends ConsumerStatefulWidget {
  const CallLinkSheet({super.key, required this.code});
  final String code;
  @override
  ConsumerState<CallLinkSheet> createState() => _CallLinkSheetState();
}

class _CallLinkSheetState extends ConsumerState<CallLinkSheet> {
  bool _joining = false;

  void _close() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.go(Routes.calls);
    }
  }

  Future<void> _join(bool video) async {
    setState(() => _joining = true);
    try {
      // Join the call link's LiveKit room directly (token is minted for
      // "link_<code>" in liveKitToken on the server).
      final me = ref.read(meProvider);
      final c = ref.read(callControllerProvider.notifier);
      await c.joinCallLink(widget.code, myName: me.bestName, video: video);
      if (mounted) _close();
    } catch (e) {
      if (mounted) {
        setState(() => _joining = false);
        showError(context, e);
      }
    }
  }

  Future<void> _revoke(String code) async {
    final ok = await confirm(context, title: 'Revoke link?', message: 'No one will be able to join with this link.', confirmLabel: 'Revoke', destructive: true);
    if (!ok || !mounted) return;
    await runWithProgress(context, () => ref.read(functionsApiProvider).revokeCallLink(code));
    if (mounted) _close();
  }

  @override
  Widget build(BuildContext context) {
    final preview = ref.watch(_previewProvider(widget.code));
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.75),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: preview.when(
          loading: () => const SizedBox(height: 240, child: Center(child: CircularProgressIndicator.adaptive())),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Ionicons.linkOutline, size: 40),
              const SizedBox(height: 12),
              Text(
                e.toString().contains('not-found') ? 'This call link is no longer active.' : 'Could not open this link. Check your connection.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 15.5),
              ),
              const SizedBox(height: 16),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: _close, child: const Text('Close'))),
                const SizedBox(width: 10),
                Expanded(child: FilledButton(onPressed: () => ref.invalidate(_previewProvider(widget.code)), child: const Text('Retry'))),
              ]),
            ]),
          ),
          data: (p) {
            final isVideo = p['type'] == 'video';
            final creatorName = p['creatorName'] as String? ?? 'Someone';
            final creatorPhoto = p['creatorPhoto'] as String?;
            final isCreator = p['isCreator'] == true;
            final link = 'https://mychitchat.co.za/call/${widget.code}';
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: theme.colorScheme.outlineVariant, borderRadius: BorderRadius.circular(2)))),
                const SizedBox(height: 18),
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  if (isCreator)
                    IconButton(onPressed: () => _revoke(widget.code), icon: Icon(Ionicons.trashOutline, color: theme.colorScheme.error)),
                  IconButton(
                    onPressed: () => SharePlus.instance.share(ShareParams(text: '$creatorName is inviting you to a ${isVideo ? 'video' : 'voice'} call on ChitChat.\n$link')),
                    icon: const Icon(Ionicons.shareOutline),
                  ),
                  IconButton(onPressed: _close, icon: const Icon(Ionicons.close)),
                ]),
                Center(child: Container(
                  width: 70, height: 70,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft, end: Alignment.bottomRight,
                      colors: isVideo
                          ? [const Color(0xFF6366F1), const Color(0xFF8B5CF6)]
                          : [const Color(0xFF10B981), const Color(0xFF059669)],
                    ),
                    boxShadow: [BoxShadow(color: (isVideo ? const Color(0xFF6366F1) : const Color(0xFF10B981)).withValues(alpha: 0.4), blurRadius: 20, offset: const Offset(0, 8))],
                  ),
                  child: Icon(isVideo ? Ionicons.videocam : Ionicons.call, color: Colors.white, size: 32),
                )),
                const SizedBox(height: 14),
                Text(isCreator ? 'Your call link' : '${isVideo ? 'Video' : 'Voice'} call',
                    textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Avatar(name: creatorName, photoPath: creatorPhoto, size: 28),
                  const SizedBox(width: 8),
                  Flexible(child: Text('Created by $creatorName', style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 14.5))),
                ]),
                const SizedBox(height: 8),
                Text('Anyone with the link can join this call.',
                    textAlign: TextAlign.center, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13)),
                const SizedBox(height: 20),
                SizedBox(
                  height: 54,
                  child: FilledButton.icon(
                    onPressed: _joining ? null : () => _join(isVideo),
                    style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                    icon: _joining
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.2, color: Colors.white))
                        : Icon(isVideo ? Ionicons.videocam : Ionicons.call),
                    label: Text(isCreator ? 'Start call' : 'Join ${isVideo ? 'video' : 'voice'} call',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  ),
                ),
              ]),
            );
          },
        ),
      ),
    );
  }
}

/// Open the call-link sheet over whatever screen is current.
Future<void> openCallLink(BuildContext context, String code) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      useSafeArea: true,
      builder: (_) => CallLinkSheet(code: code),
    );

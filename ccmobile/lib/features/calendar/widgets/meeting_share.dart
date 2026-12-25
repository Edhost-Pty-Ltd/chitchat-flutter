import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/brand_config.dart';
import '../../../core/widgets/dialogs.dart';
import '../data/meeting_repository.dart';

/// Invitation text: title, web link and (guests on) the access code. Falls
/// back to the plain link when this person cannot read the meeting.
String meetingInvitationText(Meeting? meeting, String meetingId, String title) =>
    meeting?.invitation ?? '$title\n${meetingWebUrl(meetingId)}';

Future<void> copyMeetingInvite(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  HapticFeedback.selectionClick();
  if (context.mounted) showSnack(context, 'Meeting link copied');
}

Future<void> shareMeetingInvite(BuildContext context, String text) async {
  final box = context.findRenderObject() as RenderBox?;
  await SharePlus.instance.share(ShareParams(
    text: text,
    // iPad: the share sheet needs an anchor.
    sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
  ));
}

/// Opens meet.mychitchat.co.za signed in as me (one-time link), so the web
/// meeting shows my ChitChat name and photo.
Future<void> openMeetingInBrowser(BuildContext context, WidgetRef ref, String meetingId) async {
  final uri = await ref.read(meetingRepositoryProvider).browserUrl(meetingId);
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) showSnack(context, 'Could not open the browser', error: true);
}

/// The premium invitation card on the meeting screen: the link, the access
/// code, and Copy / Share / Open in browser.
class MeetingInviteCard extends ConsumerWidget {
  const MeetingInviteCard({super.key, required this.meeting, required this.host});
  final Meeting meeting;
  final bool host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    final g1 = brand.primary;
    final g2 = Color.lerp(brand.primary, brand.accent, 0.85)!;
    final text = meeting.invitation;
    final link = meeting.webUrl.replaceFirst(RegExp(r'^https?://'), '');

    Widget pillButton(IconData icon, String label, VoidCallback onTap, {bool primary = false}) => Expanded(
          child: Material(
            color: primary ? Colors.white : Colors.white.withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(14),
            child: InkWell(
              borderRadius: BorderRadius.circular(14),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  Icon(icon, size: 20, color: primary ? g1 : Colors.white),
                  const SizedBox(height: 4),
                  Text(label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: primary ? g1 : Colors.white, fontWeight: FontWeight.w700, fontSize: 12.5)),
                ]),
              ),
            ),
          ),
        );

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [g1, g2]),
        boxShadow: [BoxShadow(color: g1.withValues(alpha: 0.35), blurRadius: 24, offset: const Offset(0, 10))],
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        // Soft rings for depth, like the chat card.
        Positioned(
          right: -40,
          top: -50,
          child: Container(
            width: 160,
            height: 160,
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white.withValues(alpha: 0.08), width: 24)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.videocam_rounded, color: Colors.white, size: 20),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Meeting link', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 16)),
                  Text('Joins in the app or any web browser', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            // The link, tap to copy.
            Material(
              color: Colors.black.withValues(alpha: 0.22),
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => copyMeetingInvite(context, meeting.webUrl),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                  child: Row(children: [
                    const Icon(Icons.link_rounded, color: Colors.white70, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(link, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                    ),
                    const Icon(Icons.copy_rounded, color: Colors.white70, size: 17),
                  ]),
                ),
              ),
            ),
            if (meeting.guestAccess && meeting.prettyAccessCode != null) ...[
              const SizedBox(height: 10),
              Row(children: [
                const Icon(Icons.key_rounded, color: Colors.white70, size: 17),
                const SizedBox(width: 8),
                const Text('Guest access code', style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
                  child: Text(meeting.prettyAccessCode!,
                      style: TextStyle(color: g1, fontWeight: FontWeight.w900, letterSpacing: 2, fontFeatures: const [FontFeature.tabularFigures()])),
                ),
              ]),
            ],
            const SizedBox(height: 14),
            Row(children: [
              pillButton(Icons.copy_rounded, 'Copy', () => copyMeetingInvite(context, text)),
              const SizedBox(width: 8),
              Builder(builder: (ctx) => pillButton(Icons.ios_share_rounded, 'Share', () => shareMeetingInvite(ctx, text))),
              const SizedBox(width: 8),
              pillButton(Icons.open_in_browser_rounded, 'Browser', () => openMeetingInBrowser(context, ref, meeting.id), primary: true),
            ]),
            if (host) ...[
              const SizedBox(height: 6),
              Theme(
                data: Theme.of(context).copyWith(
                  switchTheme: SwitchThemeData(
                    thumbColor: const WidgetStatePropertyAll(Colors.white),
                    trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? brand.accent : Colors.white24),
                  ),
                ),
                child: SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  value: meeting.guestAccess,
                  activeTrackColor: brand.accent,
                  title: const Text('Allow guests', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
                  subtitle: const Text('People without ChitChat ask to join from the web with the code. You admit them.',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5)),
                  onChanged: (v) => runWithProgress(context, () => ref.read(meetingRepositoryProvider).setGuestAccess(meeting.id, v)),
                ),
              ),
            ],
          ]),
        ),
      ]),
    );
  }
}

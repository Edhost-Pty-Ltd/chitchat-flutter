import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/firebase/firebase_providers.dart';
import '../../core/storage/local_prefs.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/dialogs.dart';
import '../chats/domain/chat_models.dart';
import '../chats/providers/chat_providers.dart';
import '../chats/widgets/report_sheet.dart';
import '../contacts/data/contacts_repository.dart';
import '../profile/data/profile_repository.dart';
import '../profile/domain/user_profile.dart';
import 'link_safety.dart';
import 'scam_signals.dart';

/// A payment request card ("Payment request" order), as opposed to a shop order.
bool isPaymentRequest(ChatMessage m) {
  if (m.type != MessageType.order) return false;
  final items = m.order?['items'];
  return items is List && items.isNotEmpty && items.first is Map && (items.first as Map)['name'] == 'Payment request';
}

/// Names of verified businesses, so a copycat name can be spotted. Fetched once per hour.
final verifiedBusinessNamesProvider = FutureProvider<List<String>>((ref) async {
  final link = ref.keepAlive();
  Future<void>.delayed(const Duration(hours: 1), link.close);
  try {
    final snap = await ref.read(firestoreProvider).collection('users').where('verifiedBusiness', isEqualTo: true).limit(300).get();
    return [for (final d in snap.docs) if ((d.data()['displayName'] as String?)?.isNotEmpty == true) d.data()['displayName'] as String];
  } on FirebaseException {
    return const [];
  }
});

/// The chat's scam facts, for the banner and for tests.
final chatScamProvider = Provider.autoDispose.family<ScamAssessment, ({String chatId, String otherUid})>((ref, a) {
  final uid = ref.watch(currentUidProvider);
  final messages = ref.watch(messagesProvider(a.chatId)).value ?? const <ChatMessage>[];
  final contacts = ref.watch(contactsProvider).value;
  final granted = contacts?.permission == ContactsPermission.granted;
  final saved = ref.watch(savedNameProvider(a.otherUid));
  final profile = ref.watch(userProfileProvider(a.otherUid)).value;
  if (profile == null || profile.verifiedBusiness) return const ScamAssessment();
  final names = <String>[
    ...?contacts?.contacts.map((c) => c.name),
    ...?contacts?.accountContacts.map((c) => c.name),
    ...ref.watch(verifiedBusinessNamesProvider).value ?? const [],
  ];
  return assessChat(
    // Without phone book access we cannot say who is a contact; chat history still tells us.
    isContact: granted && saved != null && saved.isNotEmpty,
    hasHistory: messages.any((m) => m.senderId == uid && !m.isSystem),
    otherName: profile.displayName,
    savedNames: names,
    incoming: [for (final m in messages) if (m.senderId == a.otherUid && !m.isSystem) (text: m.text, paymentRequest: isPaymentRequest(m))],
  );
});

/// Amber warning at the top of a direct chat: first-time money request, or a copied name.
/// Warns only. Report, Block and Dismiss are the person's choice.
class ChatSafetyBanner extends ConsumerStatefulWidget {
  const ChatSafetyBanner({super.key, required this.chatId, required this.otherUid});
  final String chatId;
  final String otherUid;

  @override
  ConsumerState<ChatSafetyBanner> createState() => _ChatSafetyBannerState();
}

class _ChatSafetyBannerState extends ConsumerState<ChatSafetyBanner> {
  String _key(String kind) => 'scam_banner_dismissed:${widget.otherUid}:$kind';
  final _dismissed = <String>{};

  bool _isDismissed(String kind) => _dismissed.contains(kind) || (ref.read(sharedPrefsProvider).getBool(_key(kind)) ?? false);

  Future<void> _dismiss(String kind) async {
    setState(() => _dismissed.add(kind));
    await ref.read(sharedPrefsProvider).setBool(_key(kind), true);
  }

  Future<void> _block(UserProfile? other) async {
    final uid = ref.read(currentUidProvider);
    if (uid == null || other == null) return;
    final ok = await confirm(
      context,
      title: 'Block ${other.bestName}?',
      message: 'They will no longer be able to message or call you.',
      confirmLabel: 'Block',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runWithProgress(context, () => ref.read(profileRepositoryProvider).block(uid, other), label: 'Blocking…');
  }

  @override
  Widget build(BuildContext context) {
    final a = ref.watch(chatScamProvider((chatId: widget.chatId, otherUid: widget.otherUid)));
    if (!a.any) return const SizedBox.shrink();
    final kind = a.firstTimeMoneyAsk ? 'money' : 'lookalike';
    if (_isDismissed(kind)) return const SizedBox.shrink();
    final profile = ref.watch(userProfileProvider(widget.otherUid)).value;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    const amber = Color(0xFFF59E0B);
    final lines = <String>[
      if (a.lookalikeOf != null) 'Not in your contacts · Name looks like ${a.lookalikeOf}',
      if (a.firstTimeMoneyAsk) 'This account is asking for money for the first time. Verify the person or business before sending money.',
    ];
    return Container(
      margin: const EdgeInsets.fromLTRB(Gap.md, Gap.sm, Gap.md, Gap.xs),
      padding: const EdgeInsets.all(Gap.md),
      decoration: BoxDecoration(
        color: amber.withValues(alpha: dark ? 0.18 : 0.13),
        borderRadius: BorderRadius.circular(Radii.md),
        border: Border.all(color: amber.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.warning_amber_rounded, color: amber),
              Gap.w12,
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 2), child: Text(l, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)))],
                ),
              ),
            ],
          ),
          Gap.h8,
          Wrap(
            spacing: Gap.sm,
            children: [
              TextButton(
                onPressed: () => showReportSheet(context, ref, reportedId: widget.otherUid, chatId: widget.chatId),
                child: const Text('Report'),
              ),
              TextButton(
                onPressed: () => _block(profile),
                style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
                child: const Text('Block'),
              ),
              TextButton(onPressed: () => _dismiss(kind), child: const Text('Dismiss')),
            ],
          ),
        ],
      ),
    );
  }
}

/// The blue verified tick for businesses ChitChat has checked. Set by staff only.
class BusinessVerifiedBadge extends StatelessWidget {
  const BusinessVerifiedBadge({super.key, this.size = 16});
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: 'Verified business',
        child: Icon(Icons.verified, size: size, color: const Color(0xFF1D9BF0), semanticLabel: 'Verified business'),
      );
}

/// A name followed by the verified tick when [verified].
class NameWithBadge extends StatelessWidget {
  const NameWithBadge({super.key, required this.name, required this.verified, this.style, this.badgeSize = 16, this.maxLines = 1});
  final String name;
  final bool verified;
  final TextStyle? style;
  final double badgeSize;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    if (!verified) return Text(name, style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(child: Text(name, style: style, maxLines: maxLines, overflow: TextOverflow.ellipsis)),
        const SizedBox(width: 4),
        BusinessVerifiedBadge(size: badgeSize),
      ],
    );
  }
}

/// The "sent to many people" caution on a message the server flagged.
class SuspectedMessageNote extends StatelessWidget {
  const SuspectedMessageNote({super.key, required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFF59E0B)),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'This message was sent to many people · be careful',
                style: TextStyle(fontSize: 12, color: color.withValues(alpha: 0.95), fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
      );
}

/// Cautions under a message: a risky link, or text the server saw sent to many people.
class BubbleSafetyNotes extends StatelessWidget {
  const BubbleSafetyNotes({super.key, required this.message, required this.color, this.padding = EdgeInsets.zero});
  final ChatMessage message;
  final Color color;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final risky = suspiciousLinksIn(message.text).isNotEmpty;
    if (!risky && !message.suspected) return const SizedBox.shrink();
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (risky)
            const Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.warning_amber_rounded, size: 14, color: Color(0xFFF59E0B)),
              SizedBox(width: 4),
              Flexible(child: Text('Suspicious link. You will be warned before it opens.', style: TextStyle(fontSize: 12, color: Color(0xFFF59E0B), fontWeight: FontWeight.w600))),
            ]),
          if (message.suspected) SuspectedMessageNote(color: color),
        ],
      ),
    );
  }
}

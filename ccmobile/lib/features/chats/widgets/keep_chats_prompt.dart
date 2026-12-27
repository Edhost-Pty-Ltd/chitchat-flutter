import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/app_sheet.dart';
import '../../../core/widgets/dialogs.dart';
import '../../business/screens/subscription_screen.dart';
import '../../business/data/business_plan.dart';
import '../data/chat_archive.dart';
import '../data/chat_backup.dart';

bool _askedThisLaunch = false;

/// Once per app launch, on the chat list: messages are deleted after 72
/// hours; keep them on this phone, back them up (Premium), or not now.
/// Not shown once chats are kept on this phone, on the web, or on a
/// companion (they follow the phone).
void maybeAskToKeepChats(BuildContext context, WidgetRef ref) {
  if (_askedThisLaunch || kIsWeb) return;
  final uid = ref.read(currentUidProvider);
  if (uid == null || ref.read(isCompanionProvider)) return;
  _askedThisLaunch = true;
  final business = ref.read(brandProvider).isBusiness;
  final backup = ref.read(chatBackupProvider);
  final archive = ref.read(chatArchiveProvider);
  final keeping = ref.read(keepChatsProvider);
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    if (!context.mounted) return;
    // A new phone (nothing kept here) with a cloud backup: offer it back.
    if (business && archive.count(uid) == 0) {
      final info = await backup.info(uid).catchError((_) => null);
      if (info != null && context.mounted) {
        await showAppSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => _RestoreSheet(host: context, info: info),
        );
        return;
      }
    }
    if (keeping || !context.mounted) return;
    await showAppSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _KeepChatsSheet(host: context),
    );
  });
}

class _KeepChatsSheet extends ConsumerWidget {
  const _KeepChatsSheet({required this.host});

  /// The chat list's context: the sheet closes before the follow-up runs.
  final BuildContext host;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scheme = theme.colorScheme;
    // Cloud backup is a ChitChat Business plan; Messenger has no Premium.
    final business = ref.watch(brandProvider).isBusiness;
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: scheme.outlineVariant, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 20),
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFEF4444)]),
                  boxShadow: [BoxShadow(color: const Color(0xFFEF4444).withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8))],
                ),
                child: const Icon(Ionicons.hourglassOutline, color: Colors.white, size: 32),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Your chats disappear after 72 hours',
                textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, height: 1.2)),
            const SizedBox(height: 8),
            Text(
              'ChitChat deletes messages, photos and voice notes from its servers 72 hours after they are sent. Choose how to keep yours.',
              textAlign: TextAlign.center,
              style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 20),
            _Option(
              icon: Ionicons.phonePortraitOutline,
              color: const Color(0xFF16A34A),
              title: 'Save on this phone',
              text: 'Free. Only on this phone: if you lose it or sign out, they are gone.',
              onTap: () async {
                final keep = ref.read(keepChatsProvider.notifier);
                Navigator.pop(context);
                if (!host.mounted) return;
                final ok = await runWithProgress(
                  host,
                  () async {
                    await keep.set(true);
                    return true;
                  },
                  label: 'Saving your chats...',
                );
                if (ok == true && host.mounted) showSnack(host, 'Your chats are now kept on this phone');
              },
            ),
            if (business) ...[
              const SizedBox(height: 10),
              _Option(
                icon: Ionicons.cloudUploadOutline,
                color: const Color(0xFF6366F1),
                title: 'Back up to the cloud',
                text: 'Safe if you lose your phone: sign in again and they come back.',
                badge: 'PREMIUM',
                onTap: () async {
                  final allowed = ref.read(cloudBackupAllowedProvider);
                  final uid = ref.read(currentUidProvider);
                  final backup = ref.read(chatBackupProvider);
                  Navigator.pop(context);
                  if (!host.mounted) return;
                  if (!allowed || uid == null) {
                    await showCloudBackupPremium(host);
                    return;
                  }
                  final info = await runWithProgress(host, () => backup.backUp(uid), label: 'Backing up your chats...');
                  if (info != null && host.mounted) showSnack(host, 'Chats backed up to the cloud');
                },
              ),
            ],
            const SizedBox(height: 14),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text('Not now', style: TextStyle(color: scheme.onSurfaceVariant, fontWeight: FontWeight.w600, fontSize: 15)),
            ),
          ]),
        ),
      ),
    );
  }
}

/// After signing in on a new phone: bring the cloud backup back.
class _RestoreSheet extends ConsumerWidget {
  const _RestoreSheet({required this.host, required this.info});
  final BuildContext host;
  final BackupInfo info;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final when = MaterialLocalizations.of(context).formatMediumDate(info.at);
    return Container(
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 40, height: 4, decoration: BoxDecoration(color: theme.colorScheme.outlineVariant, borderRadius: BorderRadius.circular(2)))),
            const SizedBox(height: 20),
            Center(
              child: Container(
                width: 72,
                height: 72,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(colors: [Color(0xFF10B981), Color(0xFF0EA5E9)]),
                ),
                child: const Icon(Ionicons.cloudDownloadOutline, color: Colors.white, size: 32),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Restore your chats?', textAlign: TextAlign.center, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Text(
              'A backup from $when is in your account: ${info.messages} messages and ${info.media} photos and voice notes.',
              textAlign: TextAlign.center,
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.4),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () async {
                final uid = ref.read(currentUidProvider);
                final backup = ref.read(chatBackupProvider);
                Navigator.pop(context);
                if (uid == null || !host.mounted) return;
                final n = await runWithProgress(host, () => backup.restore(uid), label: 'Restoring your chats...');
                if (n != null && host.mounted) showSnack(host, '$n messages restored');
              },
              style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
              child: const Text('Restore', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ),
            TextButton(onPressed: () => Navigator.pop(context), child: const Text('Not now')),
          ]),
        ),
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({required this.icon, required this.color, required this.title, required this.text, required this.onTap, this.badge});
  final IconData icon;
  final Color color;
  final String title;
  final String text;
  final String? badge;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Material(
      color: dark ? const Color(0xFF161D2A) : const Color(0xFFF4F6FA),
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                  if (badge != null) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFF97316)]),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
                    ),
                  ],
                ]),
                const SizedBox(height: 2),
                Text(text, style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 13.5)),
              ]),
            ),
            Icon(Ionicons.chevronForward, size: 18, color: theme.colorScheme.onSurfaceVariant),
          ]),
        ),
      ),
    );
  }
}

/// Cloud backup is part of the ChitChat Business Growth and Team plans:
/// open the plans (Messenger never offers it).
Future<void> showCloudBackupPremium(BuildContext context) async {
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SubscriptionScreen()));
}

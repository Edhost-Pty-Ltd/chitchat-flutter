import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/platform/platform_info.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../../business/data/business_plan.dart';
import '../../chats/data/chat_archive.dart';
import '../../chats/data/chat_backup.dart';
import '../../chats/widgets/keep_chats_prompt.dart' show showCloudBackupPremium;

/// Settings > Chat history: keep chats on this phone or computer (ChatArchive).

/// "phone" or "computer": where the chats are kept.
String get _device => PlatformInfo.isDesktop ? 'computer' : 'phone';
class ChatHistoryScreen extends ConsumerStatefulWidget {
  const ChatHistoryScreen({super.key});

  @override
  ConsumerState<ChatHistoryScreen> createState() => _ChatHistoryScreenState();
}

class _ChatHistoryScreenState extends ConsumerState<ChatHistoryScreen> {
  bool _busy = false;

  int _count() {
    final uid = ref.read(currentUidProvider);
    return uid == null ? 0 : ref.read(chatArchiveProvider).count(uid);
  }

  Future<void> _toggle(bool on) async {
    if (_busy) return;
    if (!on) {
      final n = _count();
      final ok = await confirm(
        context,
        title: 'Stop keeping chats?',
        message: n == 0
            ? 'New messages will only stay for 72 hours again.'
            : '${_messages(n)} saved on this $_device will be deleted. Messages older than 72 hours cannot be brought back.',
        confirmLabel: 'Delete and turn off',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      await runWithProgress(
        context,
        () => ref.read(keepChatsProvider.notifier).set(on),
        label: on ? 'Saving your chats...' : 'Deleting saved chats...',
      );
      if (mounted) {
        showSnack(context, on ? 'Your chats are now kept on this $_device' : 'Saved chats deleted from this $_device');
      }
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  static String _messages(int n) => n == 1 ? '1 message' : '$n messages';

  @override
  Widget build(BuildContext context) {
    final on = ref.watch(keepChatsProvider);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = scheme.onSurfaceVariant;
    final count = on ? _count() : 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Chat history')),
      body: ReadableWidth(
        child: ListView(
        padding: const EdgeInsets.symmetric(vertical: Gap.md),
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.lg),
            child: Column(children: [
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [scheme.primary, scheme.primary.withValues(alpha: 0.65)],
                  ),
                  boxShadow: [
                    BoxShadow(color: scheme.primary.withValues(alpha: 0.3), blurRadius: 18, offset: const Offset(0, 6)),
                  ],
                ),
                child: const Icon(Ionicons.phonePortraitOutline, color: Colors.white, size: 34),
              ),
              Gap.h16,
              Text('Keep your chats', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              Gap.h8,
              Text(
                'ChitChat removes messages from its servers 72 hours after they are sent. '
                'Keep a copy on this $_device so your chat history stays.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(color: muted, height: 1.35),
              ),
            ]),
          ),

          // Switch
          Card(
            margin: const EdgeInsets.symmetric(horizontal: Gap.md),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile.adaptive(
              value: on,
              onChanged: _busy ? null : _toggle,
              secondary: Icon(Ionicons.saveOutline, color: scheme.primary),
              title: Text('Keep chats on this $_device', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text(on ? '${_messages(count)} saved' : 'Off: messages go after 72 hours'),
            ),
          ),

          // Only on this device: say plainly what that means.
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.md, 10, Gap.md, 0),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFFF59E0B).withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Ionicons.warningOutline, color: Color(0xFFD97706), size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Saved on this $_device only. If you lose, reset or replace this $_device, or sign out, these chats are gone for good.',
                    style: const TextStyle(height: 1.35),
                  ),
                ),
              ]),
            ),
          ),
          if (ref.watch(brandProvider).isBusiness && !ref.watch(isCompanionProvider)) ...[
            const SizedBox(height: 10),
            const _CloudBackupCard(),
          ],

          // What it does
          Padding(
            padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.xl, Gap.lg, Gap.sm),
            child: Text('HOW IT WORKS', style: theme.textTheme.labelSmall?.copyWith(color: muted, letterSpacing: 0.8)),
          ),
          _Point(
            icon: Ionicons.chatbubblesOutline,
            title: 'Every chat, also the ones you do not open',
            text: 'New messages are saved as they arrive, and when you open ChitChat.',
          ),
          _Point(
            icon: Ionicons.imageOutline,
            title: 'Photos and voice notes',
            text: 'They are downloaded and kept too. Videos and documents are kept once you have opened them.',
          ),
          _Point(
            icon: Ionicons.lockClosedOutline,
            title: 'Only on this $_device',
            text: 'Nothing extra is uploaded. Other phones and computers you use keep their own copy.',
          ),
          _Point(
            icon: Ionicons.logOutOutline,
            title: 'Signing out deletes them',
            text: 'When you sign out, the saved chats are deleted from this $_device and this setting turns off. Losing the $_device loses them too.',
          ),
        ],
      ),
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.text});
  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(Gap.lg, Gap.sm, Gap.lg, Gap.sm),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, size: 22, color: theme.colorScheme.primary),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.3)),
          ]),
        ),
      ]),
    );
  }
}

/// Business: cloud backup with the plan (back up, restore, delete), or the
/// plans to get it.
class _CloudBackupCard extends ConsumerWidget {
  const _CloudBackupCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allowed = ref.watch(cloudBackupAllowedProvider);
    final info = ref.watch(backupInfoProvider).value;
    final theme = Theme.of(context);
    const violet = Color(0xFF6366F1);
    if (!allowed) {
      return Card(
        margin: const EdgeInsets.symmetric(horizontal: Gap.md),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          leading: const Icon(Ionicons.cloudUploadOutline, color: violet),
          title: const Text('Back up to the cloud', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Safe if you lose your phone: sign in and restore. Growth and Team plans.'),
          trailing: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              gradient: const LinearGradient(colors: [Color(0xFFF59E0B), Color(0xFFF97316)]),
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Text('PREMIUM', style: TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w800, letterSpacing: 0.6)),
          ),
          onTap: () => showCloudBackupPremium(context),
        ),
      );
    }
    final uid = ref.watch(currentUidProvider);
    final backup = ref.read(chatBackupProvider);
    String size(int b) => b < 1024 * 1024 ? '${(b / 1024).toStringAsFixed(0)} KB' : '${(b / 1024 / 1024).toStringAsFixed(1)} MB';
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: Gap.md),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const Icon(Ionicons.cloudDone, color: Color(0xFF10B981)),
            const SizedBox(width: 10),
            const Expanded(child: Text('Cloud backup', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
            if (info != null)
              IconButton(
                tooltip: 'Delete cloud backup',
                icon: Icon(Ionicons.trashOutline, color: theme.colorScheme.error, size: 20),
                onPressed: uid == null
                    ? null
                    : () async {
                        final ok = await confirm(context,
                            title: 'Delete cloud backup?',
                            message: 'The copy in your account is deleted. Chats on this $_device stay.',
                            confirmLabel: 'Delete',
                            destructive: true);
                        if (ok && context.mounted) await runWithProgress(context, () => backup.deleteBackup(uid));
                      },
              ),
          ]),
          const SizedBox(height: 6),
          Text(
            info == null
                ? 'No backup yet. Back up now; after that it runs every day.'
                : 'Last backup ${MaterialLocalizations.of(context).formatMediumDate(info.at)} '
                    '${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(info.at))} · '
                    '${info.messages} messages, ${info.media} photos and voice notes · ${size(info.bytes)}',
            style: TextStyle(color: theme.colorScheme.onSurfaceVariant, height: 1.35),
          ),
          const SizedBox(height: 6),
          Text('Lose your phone and your chats come back when you sign in on the new one.',
              style: TextStyle(color: theme.colorScheme.onSurfaceVariant, fontSize: 12.5)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: uid == null
                    ? null
                    : () async {
                        final r = await runWithProgress(context, () => backup.backUp(uid), label: 'Backing up your chats...');
                        if (r != null && context.mounted) showSnack(context, 'Backed up: ${r.messages} messages');
                      },
                icon: const Icon(Ionicons.cloudUploadOutline, size: 18),
                label: const Text('Back up now'),
              ),
            ),
            if (info != null) ...[
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: uid == null
                      ? null
                      : () async {
                          final n = await runWithProgress(context, () => backup.restore(uid), label: 'Restoring your chats...');
                          if (n != null && context.mounted) showSnack(context, '$n messages restored');
                        },
                  icon: const Icon(Ionicons.cloudDownloadOutline, size: 18),
                  label: const Text('Restore'),
                ),
              ),
            ],
          ]),
        ]),
      ),
    );
  }
}

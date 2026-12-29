import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/data/contacts_repository.dart';

final _invitePreviewProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>(
      (ref, code) => ref.watch(functionsApiProvider).previewInvite(code),
    );

typedef _Member = ({String uid, String? name, String? photoPath, bool admin});

/// A group invite link (https://mychitchat.co.za/join/<code>,
/// chitchat://join/<code>): a sheet with the group, the people I know in it,
/// everyone in it, and Join.
class JoinGroupSheet extends ConsumerStatefulWidget {
  const JoinGroupSheet({super.key, required this.code});
  final String code;

  @override
  ConsumerState<JoinGroupSheet> createState() => _JoinGroupSheetState();
}

class _JoinGroupSheetState extends ConsumerState<JoinGroupSheet> {
  bool _joining = false;

  /// Close the sheet; opened straight from a link there may be nothing
  /// under it, so go to the chat list then.
  void _close() {
    final nav = Navigator.of(context);
    if (nav.canPop()) {
      nav.pop();
    } else {
      context.go(Routes.chats);
    }
  }

  void _openChat(String chatId) {
    final router = GoRouter.of(context);
    router.go(Routes.chats);
    router.push(Routes.chat(chatId));
  }

  Future<void> _join() async {
    setState(() => _joining = true);
    try {
      final r = await ref.read(functionsApiProvider).joinByInvite(widget.code);
      if (mounted) _openChat(r.chatId);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final preview = ref.watch(_invitePreviewProvider(widget.code));
    final mq = MediaQuery.of(context);

    return Container(
      constraints: BoxConstraints(maxHeight: mq.size.height * 0.88),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF0F141D) : Colors.white,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      ),
      child: SafeArea(
        top: false,
        child: preview.when(
          loading: () => const SizedBox(
            height: 280,
            child: Center(child: CircularProgressIndicator.adaptive()),
          ),
          error: (e, _) => _Problem(
            message:
                e.toString().contains('invalid') ||
                    e.toString().contains('not-found')
                ? 'This invite link is no longer valid. Ask for a new one.'
                : 'Could not open this invite. Check your connection and try again.',
            onRetry: () => ref.invalidate(_invitePreviewProvider(widget.code)),
            onClose: _close,
          ),
          data: (p) => _content(context, p),
        ),
      ),
    );
  }

  Widget _content(BuildContext context, Map<String, dynamic> p) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final me = ref.watch(currentUidProvider);
    final name = p['name'] as String? ?? 'Group';
    final description = (p['description'] as String? ?? '').trim();
    final count = (p['memberCount'] as num?)?.toInt() ?? 0;
    final already = p['alreadyMember'] == true;
    final members = <_Member>[
      for (final m in (p['members'] as List? ?? const []))
        if (m is Map && m['uid'] is String)
          (
            uid: m['uid'] as String,
            name: m['name'] as String?,
            photoPath: m['photoPath'] as String?,
            admin: m['admin'] == true,
          ),
    ];
    // People in my contacts, with the names I saved for them.
    String? saved(String uid) {
      final n = ref.watch(savedNameProvider(uid));
      return n != null && n.trim().isNotEmpty ? n.trim() : null;
    }

    final friends = [
      for (final m in members)
        if (m.uid != me && saved(m.uid) != null) m,
    ];
    final others = [
      for (final m in members)
        if (!friends.contains(m)) m,
    ];
    String shown(_Member m) => m.uid == me
        ? 'You'
        : (saved(m.uid) ?? (m.name != null ? '~ ${m.name}' : 'ChitChat user'));

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 10),
        Center(
          child: Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: scheme.outlineVariant,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerRight,
          child: IconButton(
            onPressed: _close,
            icon: const Icon(Ionicons.close),
          ),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
            children: [
              Center(
                child: Avatar(
                  name: name,
                  photoPath: p['photoPath'] as String?,
                  size: 88,
                  isGroup: true,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Group · $count member${count == 1 ? '' : 's'}',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (description.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  description,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: scheme.onSurfaceVariant,
                    height: 1.35,
                  ),
                ),
              ],
              const SizedBox(height: 20),

              // Friends
              _Heading(
                friends.isEmpty
                    ? 'No one from your contacts yet'
                    : 'Friends in this group · ${friends.length}',
              ),
              if (friends.isNotEmpty)
                SizedBox(
                  height: 96,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: friends.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 14),
                    itemBuilder: (_, i) {
                      final f = friends[i];
                      return SizedBox(
                        width: 66,
                        child: Column(
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                Avatar(
                                  name: shown(f),
                                  photoPath: f.photoPath,
                                  size: 58,
                                ),
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF16A34A),
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: theme.scaffoldBackgroundColor,
                                        width: 2,
                                      ),
                                    ),
                                    child: const Icon(
                                      Icons.check_rounded,
                                      size: 11,
                                      color: Colors.white,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              shown(f),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                )
              else
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'You can still join and get to know them.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ),
              const SizedBox(height: 10),

              // Everyone
              _Heading(
                'Members${members.length < count ? ' · showing ${members.length} of $count' : ''}',
              ),
              for (final m in [...friends, ...others])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(
                    children: [
                      Avatar(name: shown(m), photoPath: m.photoPath, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          shown(m),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: saved(m.uid) != null || m.uid == me
                                ? FontWeight.w600
                                : FontWeight.w400,
                          ),
                        ),
                      ),
                      if (m.admin)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'Admin',
                            style: TextStyle(
                              color: scheme.primary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
          child: SizedBox(
            height: 54,
            child: FilledButton.icon(
              onPressed: already
                  ? () => _openChat(p['chatId'] as String)
                  : (_joining ? null : _join),
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: _joining
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(already ? Ionicons.chatbubbles : Ionicons.enter),
              label: Text(
                already ? 'Open group' : 'Join group',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text.toUpperCase(),
      style: TextStyle(
        fontSize: 12,
        letterSpacing: 0.7,
        fontWeight: FontWeight.w700,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    ),
  );
}

class _Problem extends StatelessWidget {
  const _Problem({
    required this.message,
    required this.onRetry,
    required this.onClose,
  });
  final String message;
  final VoidCallback onRetry;
  final VoidCallback onClose;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(24, 28, 24, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const Icon(Ionicons.linkOutline, size: 40),
        const SizedBox(height: 12),
        Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 15.5, height: 1.35),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: onClose,
                child: const Text('Close'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                onPressed: onRetry,
                child: const Text('Try again'),
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

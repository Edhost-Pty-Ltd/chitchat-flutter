import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';

final _invitePreviewProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>(
  (ref, code) => ref.watch(functionsApiProvider).previewInvite(code),
);

/// Join a group from an invite link (`chitchat://join/<code>`; RN JoinGroupScreen).
class JoinGroupScreen extends ConsumerStatefulWidget {
  const JoinGroupScreen({super.key, required this.code});

  final String code;

  @override
  ConsumerState<JoinGroupScreen> createState() => _JoinGroupScreenState();
}

class _JoinGroupScreenState extends ConsumerState<JoinGroupScreen> {
  bool _joining = false;

  Future<void> _join() async {
    setState(() => _joining = true);
    final router = GoRouter.of(context);
    try {
      final r = await ref.read(functionsApiProvider).joinByInvite(widget.code);
      router.pushReplacement(Routes.chat(r.chatId));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = ref.watch(_invitePreviewProvider(widget.code));
    return Scaffold(
      appBar: AppBar(title: const Text('Group invite')),
      body: AsyncValueView(
        value: preview,
        onRetry: () => ref.invalidate(_invitePreviewProvider(widget.code)),
        data: (p) {
          final name = p['name'] as String? ?? 'Group';
          final description = p['description'] as String? ?? '';
          final count = (p['memberCount'] as num?)?.toInt() ?? 0;
          final already = p['alreadyMember'] == true;
          return ContentWidth(
            child: ListView(
              padding: const EdgeInsets.all(Gap.xl),
              children: [
                Center(child: Avatar(name: name, photoPath: p['photoPath'] as String?, size: 96, isGroup: true)),
                Gap.h16,
                Text(name, textAlign: TextAlign.center, style: Theme.of(context).textTheme.headlineSmall),
                Gap.h4,
                Text('Group · $count member${count == 1 ? '' : 's'}', textAlign: TextAlign.center),
                if (description.isNotEmpty) ...[
                  Gap.h16,
                  Text(description, textAlign: TextAlign.center),
                ],
                Gap.h32,
                if (already)
                  FilledButton(
                    onPressed: () => context.pushReplacement(Routes.chat(p['chatId'] as String)),
                    child: const Text('Open group'),
                  )
                else
                  FilledButton(
                    onPressed: _joining ? null : _join,
                    child: _joining
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                        : const Text('Join group'),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

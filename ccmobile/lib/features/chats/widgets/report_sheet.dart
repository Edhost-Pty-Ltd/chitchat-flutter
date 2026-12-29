import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/dialogs.dart';
import '../../profile/data/profile_repository.dart';

/// Report a person (optionally one message). Reasons match the RN backend.
Future<void> showReportSheet(BuildContext context, WidgetRef ref, {required String reportedId, String? chatId, String? messageId}) async {
  const reasons = {
    'scam': 'Scam or fraud',
    'spam': 'Spam',
    'harassment': 'Harassment or bullying',
    'inappropriate': 'Inappropriate content',
    'impersonation': 'Pretending to be someone else',
    'other': 'Something else',
  };
  final reason = await showChoiceSheet<String>(
    context,
    title: 'Why are you reporting this?',
    choices: [for (final e in reasons.entries) Choice(e.key, e.value)],
  );
  if (reason == null || !context.mounted) return;
  final uid = ref.read(currentUidProvider);
  if (uid == null) return;
  final sent = await runWithProgress<bool>(
    context,
    () async {
      await ref.read(profileRepositoryProvider).report(reporterId: uid, reportedId: reportedId, reason: reason, chatId: chatId, messageId: messageId);
      return true;
    },
    label: 'Sending report...',
  );
  if (sent == true && context.mounted) showSnack(context, 'Thanks. Our team will review this report.');
}

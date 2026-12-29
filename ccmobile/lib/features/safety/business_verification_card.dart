import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/firebase/functions_api.dart';
import '../../core/theme/app_spacing.dart';
import '../../core/widgets/app_sheet.dart';
import '../../core/widgets/dialogs.dart';
import '../auth/providers/session.dart';
import '../security/data/account_security.dart';
import '../security/widgets/security_widgets.dart';

/// Business profile > "Get verified". The tick itself is set by ChitChat staff only
/// (users/{uid}.verifiedBusiness); this card sends the request and shows where it stands.
class BusinessVerificationCard extends ConsumerWidget {
  const BusinessVerificationCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final status = ref.watch(securityStateProvider).value?.verificationStatus;
    final theme = Theme.of(context);
    final verified = me.verifiedBusiness;
    final pending = status == 'pending';
    const blue = Color(0xFF1D9BF0);
    return SoftCard(
      tint: verified ? blue : null,
      margin: const EdgeInsets.fromLTRB(Gap.lg, Gap.lg, Gap.lg, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(verified ? Icons.verified : Icons.verified_outlined, color: blue, size: 30),
          Gap.w12,
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(verified ? 'Verified business' : 'Get a verified tick', style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                Gap.h4,
                Text(
                  verified
                      ? 'Customers see a blue tick next to your name, so they know it is really you.'
                      : pending
                          ? 'Your request is with our team. We will update this when it has been reviewed.'
                          : status == 'rejected'
                              ? 'Your last request was not approved. You can send a new one with more detail.'
                              : 'A verified tick tells customers you are the real business. Our team reviews every request.',
                  style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
                if (!verified && !pending) ...[
                  Gap.h12,
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                    onPressed: () => _request(context, ref, me.displayName),
                    child: const Text('Request verification'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _request(BuildContext context, WidgetRef ref, String name) async {
    final form = await showAppSheet<_VerificationForm>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _VerificationSheet(initialName: name),
    );
    if (form == null || !context.mounted) return;
    final ok = await runWithProgress<bool>(context, () async {
      await ref.read(functionsApiProvider).requestBusinessVerification(
            businessName: form.name,
            registrationNumber: form.registration,
            website: form.website,
            note: form.note,
          );
      return true;
    }, label: 'Sending request…');
    if (ok == true && context.mounted) showSnack(context, 'Request sent. Our team will review it.');
  }
}

class _VerificationForm {
  const _VerificationForm(this.name, this.registration, this.website, this.note);
  final String name;
  final String? registration;
  final String? website;
  final String? note;
}

class _VerificationSheet extends StatefulWidget {
  const _VerificationSheet({required this.initialName});
  final String initialName;

  @override
  State<_VerificationSheet> createState() => _VerificationSheetState();
}

class _VerificationSheetState extends State<_VerificationSheet> {
  late final _name = TextEditingController(text: widget.initialName);
  final _reg = TextEditingController();
  final _site = TextEditingController();
  final _note = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _reg.dispose();
    _site.dispose();
    _note.dispose();
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(Gap.xl, Gap.lg, Gap.xl, MediaQuery.viewInsetsOf(context).bottom + Gap.lg),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Request verification', style: theme.textTheme.titleLarge),
              Gap.h8,
              Text('Tell us who you are. We may contact you to confirm.', style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              Gap.h16,
              TextField(controller: _name, maxLength: 120, decoration: const InputDecoration(labelText: 'Registered business name')),
              TextField(controller: _reg, maxLength: 60, decoration: const InputDecoration(labelText: 'Registration number (optional)')),
              TextField(controller: _site, maxLength: 200, keyboardType: TextInputType.url, decoration: const InputDecoration(labelText: 'Website (optional)')),
              TextField(controller: _note, maxLength: 500, maxLines: 3, decoration: const InputDecoration(labelText: 'Anything else we should know (optional)')),
              Gap.h8,
              FilledButton(
                onPressed: () {
                  if (_name.text.trim().length < 2) return;
                  Navigator.pop(context, _VerificationForm(_name.text.trim(), _opt(_reg), _opt(_site), _opt(_note)));
                },
                child: const Text('Send request'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

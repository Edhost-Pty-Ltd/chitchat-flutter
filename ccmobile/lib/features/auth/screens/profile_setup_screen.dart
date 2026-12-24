import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../business/data/team_repository.dart';
import '../data/auth_repository.dart';
import '../providers/session.dart';
import 'welcome_screen.dart' show ContentPadding;

/// New account details (RN CreateAccountScreen). Business: business name,
/// optional logo, email and website. Messenger: first and last name.
class ProfileSetupScreen extends ConsumerStatefulWidget {
  const ProfileSetupScreen({super.key});
  @override
  ConsumerState<ProfileSetupScreen> createState() => _ProfileSetupScreenState();
}

class _ProfileSetupScreenState extends ConsumerState<ProfileSetupScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _last = TextEditingController();
  final _email = TextEditingController();
  final _website = TextEditingController();
  final _industry = TextEditingController();
  File? _photo;
  bool _saving = false;
  bool _prefilled = false;

  /// Added to a business as an agent: they register with their own name (a
  /// personal profile; the server decides this from the membership).
  bool _agent = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(myMembershipProvider, (_, next) {
      final m = next.value;
      if (m == null || !m.isAgentInvite) return;
      setState(() => _agent = true);
      if (_prefilled) return;
      _prefilled = true;
      if (_name.text.isEmpty) _name.text = m.firstName ?? '';
      if (_last.text.isEmpty) _last.text = m.surname ?? '';
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    for (final c in [_name, _last, _email, _website, _industry]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 90);
    if (picked != null) setState(() => _photo = File(picked.path));
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final brand = ref.read(brandProvider);
    final business = brand.isBusiness && !_agent;
    setState(() => _saving = true);
    try {
      final first = _name.text.trim();
      final last = _last.text.trim();
      await ref.read(authRepositoryProvider).completeRegistration(
            displayName: business ? first : [first, last].where((s) => s.isNotEmpty).join(' '),
            firstName: business ? null : first,
            lastName: business ? null : (last.isEmpty ? null : last),
            photo: _photo,
            email: business ? _email.text : null,
            website: business && _website.text.trim().isNotEmpty ? _website.text : null,
            industry: business && _industry.text.trim().isNotEmpty ? _industry.text : null,
          );
      // The session switches to SignedIn when users/{uid} appears; the router navigates.
    } catch (e) {
      if (mounted) showError(context, AppException.from(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final brand = ref.watch(brandProvider);
    final session = ref.watch(sessionProvider);
    final phone = session is NeedsProfile ? session.phone : null;
    final theme = Theme.of(context);
    final business = brand.isBusiness && !_agent;
    final invite = _agent ? ref.watch(myMembershipProvider).value : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(business ? 'Business profile' : 'Your profile'),
        actions: [
          TextButton(onPressed: _saving ? null : () => ref.read(authRepositoryProvider).signOut(), child: const Text('Cancel')),
        ],
      ),
      body: SafeArea(
        child: ContentPadding(
          child: Form(
            key: _form,
            child: ListView(
              children: [
                Gap.h16,
                if (invite != null) ...[
                  Card(
                    margin: EdgeInsets.zero,
                    child: ListTile(
                      leading: Icon(Icons.badge_outlined, color: brand.primary),
                      title: Text("You're joining ${invite.businessName ?? 'a business'} as an agent"),
                      subtitle: const Text('Check your name, then continue to your agent dashboard.'),
                    ),
                  ),
                  Gap.h16,
                ],
                Text(
                  business ? 'Tell customers who you are' : 'Add your name and an optional photo',
                  style: theme.textTheme.titleMedium,
                  textAlign: TextAlign.center,
                ),
                if (phone != null) ...[
                  Gap.h4,
                  Text('Signed in as ${prettyPhone(phone)}', textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                ],
                Gap.h24,
                Center(
                  child: GestureDetector(
                    onTap: _pickPhoto,
                    child: Stack(children: [
                      CircleAvatar(
                        radius: 52,
                        backgroundColor: brand.primary.withValues(alpha: 0.08),
                        backgroundImage: _photo == null ? null : FileImage(_photo!),
                        child: _photo == null ? Icon(business ? Icons.storefront_rounded : Icons.person_rounded, size: 44, color: brand.primary) : null,
                      ),
                      Positioned(
                        right: 0,
                        bottom: 0,
                        child: CircleAvatar(radius: 18, backgroundColor: brand.accent, child: const Icon(Icons.camera_alt, color: Colors.white, size: 18)),
                      ),
                    ]),
                  ),
                ),
                Center(child: TextButton(onPressed: _pickPhoto, child: Text(business ? 'Add logo (optional)' : 'Add photo (optional)'))),
                Gap.h16,
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  maxLength: business ? 100 : 60,
                  decoration: InputDecoration(labelText: business ? 'Business name' : 'First name'),
                  validator: (v) => (v == null || v.trim().isEmpty) ? (business ? 'Enter your business name' : 'Enter your first name') : null,
                ),
                if (!business)
                  TextFormField(
                    controller: _last,
                    textCapitalization: TextCapitalization.words,
                    maxLength: 60,
                    decoration: const InputDecoration(labelText: 'Last name (optional)'),
                  ),
                if (business) ...[
                  TextFormField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Business email (optional)'),
                    validator: (v) {
                      final t = v?.trim() ?? '';
                      if (t.isEmpty) return null;
                      return RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(t) ? null : 'Enter a valid email address';
                    },
                  ),
                  Gap.h16,
                  TextFormField(
                    controller: _website,
                    keyboardType: TextInputType.url,
                    decoration: const InputDecoration(labelText: 'Website (optional)'),
                  ),
                  Gap.h16,
                  TextFormField(
                    controller: _industry,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Industry (optional)', hintText: 'e.g. Bakery, Plumbing, Salon'),
                  ),
                ],
                Gap.h32,
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(width: 22, height: 22, child: CircularProgressIndicator.adaptive(strokeWidth: 2.4, valueColor: AlwaysStoppedAnimation<Color>(Colors.white)))
                      : const Text('Continue'),
                ),
                Gap.h24,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

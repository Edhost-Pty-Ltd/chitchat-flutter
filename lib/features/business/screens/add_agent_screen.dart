import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

import '../../../app/brand_config.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/dialogs.dart';
import '../../auth/providers/session.dart';
import '../../face/data/face_api.dart';
import '../../face/data/face_capture.dart';
import '../data/team_repository.dart';

/// Add an agent, or finish one whose face enrollment did not complete.
Future<void> openAddAgent(BuildContext context, {required String businessId, TeamAgent? existing}) =>
    Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => AddAgentScreen(businessId: businessId, existing: existing),
    ));

/// Manager-assisted agent registration (RN AgentRegistrationSheet). The
/// manager enters the agent's name and number, confirms the agent is present
/// and agrees, then hands the phone to the agent for a live face scan. Only
/// the face feature goes to the face service, under a one-time grant; no
/// photo is kept on this phone. The agent then signs in on their own phone
/// with their number, an SMS code and a face check, like anyone else.
class AddAgentScreen extends ConsumerStatefulWidget {
  const AddAgentScreen({super.key, required this.businessId, this.existing});
  final String businessId;
  final TeamAgent? existing;
  @override
  ConsumerState<AddAgentScreen> createState() => _AddAgentScreenState();
}

/// Django error codes for this flow (RN FACE_ERROR_COPY).
const _faceErrorCopy = <String, String>{
  'empty_feature': 'No face was captured. Scan the agent again.',
  'bad_feature': 'The face scan was incomplete. Scan the agent again.',
  'agent_grant_expired': 'The enrollment request expired. Try again.',
  'agent_grant_used': 'That enrollment request was already used. Try again.',
  'agent_grant_invalid': 'The enrollment request is not valid for this account.',
  'agent_grant_not_configured': 'Agent enrollment is not set up on the face service yet. Contact support.',
  'already_enrolled': 'This agent already has a face reference.',
  'service_unavailable': 'The face service is temporarily unavailable. Try again shortly.',
};

class _AddAgentScreenState extends ConsumerState<AddAgentScreen> {
  final _form = GlobalKey<FormState>();
  final _first = TextEditingController();
  final _surname = TextEditingController();
  final _phone = TextEditingController();
  final _capture = FaceCapture();
  bool _consent = false;
  bool _busy = false;
  String? _step;

  /// Face stored but the dashboard update failed: retry with this receipt.
  ({String agentId, String receipt, String name, String? phone})? _pending;

  bool get _retry => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      _first.text = e.firstName ?? e.displayName;
      _surname.text = e.surname ?? '';
      _phone.text = e.phoneNumber ?? '';
    }
  }

  @override
  void dispose() {
    for (final c in [_first, _surname, _phone]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _e164() {
    // A number without a country code is read in the manager's country.
    var region = 'ZA';
    final mine = ref.read(meProvider).phoneNumber;
    if (mine != null) {
      try {
        region = PhoneNumber.parse(mine).isoCode.name;
      } catch (_) {}
    }
    return toE164(_phone.text, defaultCountry: region);
  }

  Future<void> _submit() async {
    if (_busy) return;
    if (_pending != null) return _finish();
    if (!_retry && !_form.currentState!.validate()) return;
    if (!_consent) {
      showSnack(context, 'Confirm that the agent is here with you and agrees to the face enrollment.', error: true);
      return;
    }
    final name = '${_first.text.trim()} ${_surname.text.trim()}'.trim();
    final phone = _retry ? widget.existing!.phoneNumber : _e164();

    // 1. The live face scan, done by the agent on this phone.
    final go = await confirm(
      context,
      title: 'Hand the phone to $name',
      message: 'They follow the movements on screen and then look straight at the camera. It takes a few seconds.',
      confirmLabel: 'Start scan',
    );
    if (!go || !mounted) return;
    final brand = ref.read(brandProvider);
    final String feature;
    try {
      final live = await _capture.capture(
        context,
        motions: 2,
        accent: brand.accent,
        dark: Theme.of(context).brightness == Brightness.dark,
        title: "$name's face",
      );
      feature = live.feature;
    } on FaceCaptureException catch (e) {
      if (mounted && !e.cancelled) showSnack(context, e.message, error: true);
      return;
    }
    if (!mounted) return;

    setState(() => _busy = true);
    final api = ref.read(functionsApiProvider);
    try {
      // 2. The agent's account and a one-time grant (or a fresh grant).
      setState(() => _step = _retry ? 'Preparing enrollment...' : 'Adding $name...');
      final res = _retry
          ? await api.requestAgentFaceGrant(widget.businessId, widget.existing!.agentId)
          : await api.addBusinessAgent(
              businessId: widget.businessId,
              firstName: _first.text.trim(),
              surname: _surname.text.trim(),
              phoneNumber: phone!,
            );
      final agent = TeamAgent.fromMap(Map<String, dynamic>.from(res['agent'] as Map));
      // 3. The face feature straight to the face service.
      setState(() => _step = 'Saving the encrypted face...');
      final receipt = await ref.read(faceApiProvider).adminRegisterAgent(
            grant: res['enrollmentGrant'] as String,
            faceFeature: feature,
          );
      _pending = (agentId: agent.agentId, receipt: receipt, name: agent.displayName, phone: agent.phoneNumber ?? phone);
      // 4. Django's receipt activates the agent.
      await _finish();
    } on FaceApiError catch (e) {
      if (mounted) {
        showSnack(context, _faceErrorCopy[e.error] ?? 'The face could not be enrolled. Try again.', error: true);
        // The agent exists now: a retry must ask for a fresh grant, not add again.
        ref.invalidate(teamDashboardProvider);
      }
    } catch (e) {
      if (mounted) showSnack(context, AppException.from(e).message, error: true);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  Future<void> _finish() async {
    final p = _pending;
    if (p == null) return;
    setState(() {
      _busy = true;
      _step = 'Activating...';
    });
    try {
      await ref.read(functionsApiProvider).completeAgentFaceEnrollment(widget.businessId, p.agentId, p.receipt);
      _pending = null;
      ref.invalidate(teamDashboardProvider);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Agent added'),
          content: Text(
            '${p.name} is now on your team. They sign in on their own phone with '
            '${p.phone == null ? 'their number' : prettyPhone(p.phone)}: an SMS code, then a face check. '
            'Their dashboard shows your business and lets them set their availability.',
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        showSnack(
          context,
          'The face was saved, but the team could not be updated yet. Tap "Finish setup" to try again.',
          error: true,
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _step = null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = _pending != null
        ? 'Finish setup'
        : _retry
            ? 'Scan face and finish'
            : 'Scan face and add agent';
    return Scaffold(
      appBar: AppBar(title: Text(_retry ? 'Finish face enrollment' : 'Add agent')),
      body: SafeArea(
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(Gap.lg),
            children: [
              Text(
                _retry
                    ? 'Scan ${widget.existing!.displayName}\'s face to activate their agent access.'
                    : 'Add someone who answers customers for your business. They must be here with you for a quick face scan.',
                style: theme.textTheme.bodyMedium,
              ),
              Gap.h16,
              TextFormField(
                controller: _first,
                enabled: !_retry && !_busy,
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'First name'),
                validator: (v) => (v == null || v.trim().isEmpty) ? "Enter the agent's first name" : null,
              ),
              TextFormField(
                controller: _surname,
                enabled: !_retry && !_busy,
                textCapitalization: TextCapitalization.words,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Surname'),
                validator: (v) => (v == null || v.trim().isEmpty) ? "Enter the agent's surname" : null,
              ),
              TextFormField(
                controller: _phone,
                enabled: !_retry && !_busy,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'Mobile number',
                  helperText: 'The number they will sign in with, for example 082 123 4567 or +27 82 123 4567',
                ),
                validator: (_) => _e164() == null ? 'Enter a valid mobile number' : null,
              ),
              Gap.h16,
              CheckboxListTile(
                value: _consent,
                onChanged: _busy ? null : (v) => setState(() => _consent = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('The agent is here with me and agrees to face enrollment'),
                subtitle: const Text('Their face is stored encrypted by the face service and used only to confirm it is them when they sign in.'),
              ),
              Gap.h24,
              FilledButton.icon(
                onPressed: _busy ? null : _submit,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                    : const Icon(Icons.face_retouching_natural_rounded),
                label: Text(_step ?? label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

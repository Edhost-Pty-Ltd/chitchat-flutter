import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/functions_api.dart';
import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../contacts/data/contacts_repository.dart';
import '../../contacts/widgets/contact_picker.dart';
import '../data/chat_repository.dart';

/// New group (RN ChatsScreen NewGroupSheet): name, optional photo and
/// description, at least one member. The server drops people whose group
/// privacy does not allow being added and reports them back.
class NewGroupScreen extends ConsumerStatefulWidget {
  const NewGroupScreen({super.key});

  @override
  ConsumerState<NewGroupScreen> createState() => _NewGroupScreenState();
}

class _NewGroupScreenState extends ConsumerState<NewGroupScreen> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  List<String> _members = const [];
  File? _photo;
  bool _creating = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Ask for members first, like RN where the sheet opens on the list.
    WidgetsBinding.instance.addPostFrameCallback((_) => _pickMembers());
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickMembers() async {
    final picked = await pickContacts(context, title: 'Add members', initial: _members, doneLabel: 'Next');
    if (picked != null) setState(() => _members = picked);
  }

  Future<void> _pickPhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1200, imageQuality: 90);
    if (picked != null) setState(() => _photo = File(picked.path));
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Please enter a group name.');
    if (_members.isEmpty) return setState(() => _error = 'Select at least one contact.');
    setState(() {
      _creating = true;
      _error = null;
    });
    final router = GoRouter.of(context);
    try {
      final api = ref.read(functionsApiProvider);
      final result = await api.createGroup(
        name: name,
        members: _members,
        description: _description.text.trim().isEmpty ? null : _description.text.trim(),
      );
      // The photo path must live under groups/<chatId>/, so it is uploaded
      // once the chat exists.
      if (_photo != null) {
        try {
          final path = await ref.read(chatRepositoryProvider).uploadGroupPhoto(result.chatId, _photo!);
          await api.updateGroup(result.chatId, {'photoPath': path});
        } catch (_) {
          if (mounted) showSnack(context, 'Group created, but the photo could not be uploaded.', error: true);
        }
      }
      if (result.refused.isNotEmpty && mounted) {
        await showAdaptiveDialog<void>(
          context: context,
          builder: (c) => AlertDialog.adaptive(
            title: const Text('Some members not added'),
            content: Text(
              '${result.refused.length} contact(s) have set their privacy to not allow being added to groups and were excluded.',
            ),
            actions: [adaptiveOk(c)],
          ),
        );
      }
      router.pushReplacement(Routes.chat(result.chatId));
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'Failed to create group. Please try again.');
        showError(context, e);
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contacts = ref.watch(contactsProvider).value;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('New group'),
        actions: [
          TextButton(
            onPressed: _creating ? null : _create,
            child: _creating
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator.adaptive(strokeWidth: 2))
                : const Text('Create'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.lg),
        children: [
          Row(
            children: [
              InkWell(
                customBorder: const CircleBorder(),
                onTap: _pickPhoto,
                child: CircleAvatar(
                  radius: 32,
                  backgroundColor: scheme.primary.withValues(alpha: 0.1),
                  backgroundImage: _photo == null ? null : FileImage(_photo!),
                  child: _photo == null ? Icon(Icons.add_a_photo_outlined, color: scheme.primary) : null,
                ),
              ),
              Gap.w16,
              Expanded(
                child: TextField(
                  controller: _name,
                  maxLength: 100,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Group name'),
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
            ],
          ),
          Gap.h12,
          TextField(
            controller: _description,
            maxLength: 500,
            maxLines: 3,
            minLines: 1,
            decoration: const InputDecoration(labelText: 'Description (optional)'),
          ),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: scheme.error)),
            Gap.h8,
          ],
          Gap.h8,
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.group_add_outlined),
            title: Text(_members.isEmpty ? 'Add members' : '${_members.length} member${_members.length == 1 ? '' : 's'}'),
            subtitle: const Text('Tap to add or remove'),
            trailing: const Icon(Icons.chevron_right),
            onTap: _pickMembers,
          ),
          Wrap(
            spacing: Gap.sm,
            runSpacing: Gap.sm,
            children: [
              for (final uid in _members)
                Builder(builder: (context) {
                  final c = contacts?.onApp.where((c) => c.uid == uid).firstOrNull;
                  final name = c?.name ?? 'Contact';
                  return InputChip(
                    avatar: Avatar(name: name, photoPath: c?.photoPath, size: 24),
                    label: Text(name),
                    onDeleted: () => setState(() => _members = [..._members]..remove(uid)),
                  );
                }),
            ],
          ),
        ],
      ),
    );
  }
}

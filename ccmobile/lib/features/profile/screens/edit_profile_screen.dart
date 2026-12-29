import '../../safety/business_verification_card.dart';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../../../core/routing/routes.dart';
import '../../../core/storage/media_service.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/utils/content_filter.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/avatar.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/providers/session.dart';
import '../../business/domain/business_hours.dart';
import '../../business/domain/industries.dart';
import '../data/profile_repository.dart';
import '../domain/user_profile.dart';
import '../../../core/widgets/app_sheet.dart';

/// Profile / Business profile editor (RN ProfileScreen). Each field saves on
/// its own, like the RN screen.
class EditProfileScreen extends ConsumerWidget {
  const EditProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(meProvider);
    final brand = ref.watch(brandProvider);
    final business = me.isBusiness ? (me.business ?? const BusinessInfo()) : null;
    final theme = Theme.of(context);

    Future<void> save({String? displayName, String? about, BusinessInfo? biz}) async {
      final repo = ref.read(profileRepositoryProvider);
      await runWithProgress(context, () => repo.updateProfile(me.uid, displayName: displayName, about: about, business: biz));
    }

    String clean(String v) => brand.features.contentFilter ? filterContent(v.trim()).text : v.trim();

    return Scaffold(
      appBar: AppBar(title: Text(me.isBusiness ? 'Business profile' : 'Profile')),
      body: ContentWidth(
        child: ListView(
          children: [
            Gap.h24,
            Center(
              child: Stack(children: [
                Avatar(name: me.bestName, photoPath: me.photoPath, size: 112, heroTag: 'my-avatar'),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: IconButton.filled(
                    tooltip: 'Change photo',
                    icon: const Icon(Icons.camera_alt_outlined, size: 18),
                    onPressed: () => _changePhoto(context, ref, me),
                  ),
                ),
              ]),
            ),
            Gap.h8,
            Center(child: Text('Tap the camera to change your photo', style: theme.textTheme.bodySmall)),
            ListTile(
              leading: const Icon(Icons.auto_awesome_outlined),
              title: const Text('Profile style'),
              subtitle: const Text('Photo effects, animated photo and header colour'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(Routes.profileStyle),
            ),
            if (me.isBusiness) const BusinessVerificationCard(),
            SectionHeader(me.isBusiness ? 'BUSINESS INFO' : 'PROFILE INFO'),
            _Field(
              icon: me.isBusiness ? Icons.storefront_outlined : Icons.person_outline,
              label: me.isBusiness ? 'Business name' : 'Name',
              value: me.displayName,
              onTap: () async {
                final v = await promptText(context, title: me.isBusiness ? 'Business name' : 'Your name', initial: me.displayName, maxLength: 100);
                if (v == null || v.trim().isEmpty || !context.mounted) return;
                final name = clean(v);
                await save(displayName: name, biz: business?.copyWith(name: name));
              },
            ),
            _Field(
              icon: Icons.call_outlined,
              label: 'Phone number',
              value: prettyPhone(me.phoneNumber),
              onTap: () => context.push(Routes.changeNumber),
            ),
            _Field(
              icon: Icons.info_outline,
              label: me.isBusiness ? 'About the business' : 'About',
              value: me.about ?? '',
              placeholder: me.isBusiness ? 'Tell customers what your business does…' : 'Tell people about yourself…',
              onTap: () async {
                final v = await promptText(context, title: 'About', initial: me.about, maxLength: 500);
                if (v != null && context.mounted) await save(about: clean(v));
              },
            ),
            if (business != null) ..._businessFields(context, ref, business, save),
            Gap.h32,
          ],
        ),
      ),
    );
  }

  List<Widget> _businessFields(
    BuildContext context,
    WidgetRef ref,
    BusinessInfo b,
    Future<void> Function({String? displayName, String? about, BusinessInfo? biz}) save,
  ) {
    Future<void> text(String title, String? initial, int max, BusinessInfo Function(String v) apply, {TextInputType? type}) async {
      final v = await promptText(context, title: title, initial: initial, maxLength: max);
      if (v != null && context.mounted) await save(biz: apply(v.trim()));
    }

    final address = b.address ?? const Address();
    return [
      _Field(
        icon: Icons.mail_outline,
        label: 'Email',
        value: b.email ?? '',
        placeholder: 'Add email address',
        onTap: () => text('Email', b.email, 200, (v) => b.copyWith(email: v)),
      ),
      _Field(
        icon: Icons.language,
        label: 'Website',
        value: b.website ?? '',
        placeholder: 'Add website URL',
        onTap: () => text('Website', b.website, 300, (v) => b.copyWith(website: v)),
      ),
      _Field(
        icon: Icons.work_outline,
        label: 'Industry',
        value: industryLabel(b.industry) ?? '',
        placeholder: 'Select your industry',
        onTap: () async {
          final picked = await showAppSheet<String>(
            context: context,
            isScrollControlled: true,
            builder: (c) => SafeArea(
              child: ListView(shrinkWrap: true, children: [
                for (final i in kIndustries)
                  ListTile(
                    leading: Text(i.emoji, style: const TextStyle(fontSize: 22)),
                    title: Text(i.label),
                    trailing: b.industry == i.id ? const Icon(Icons.check) : null,
                    onTap: () => Navigator.pop(c, i.id),
                  ),
              ]),
            ),
          );
          if (picked != null && context.mounted) await save(biz: b.copyWith(industry: picked));
        },
      ),
      _Field(
        icon: Icons.schedule,
        label: 'Work hours',
        value: scheduleSummary(b.workSchedule),
        onTap: () async {
          final schedule = await Navigator.of(context).push<Map<String, DayHours>>(
            MaterialPageRoute(builder: (_) => WorkHoursScreen(initial: b.workSchedule ?? const {})),
          );
          if (schedule != null && context.mounted) await save(biz: b.copyWith(workSchedule: schedule));
        },
      ),
      _Field(
        icon: Icons.public,
        label: 'Timezone',
        value: b.timezone,
        onTap: () async {
          final tz = await pickTimeZone(context, b.timezone);
          if (tz != null && context.mounted) await save(biz: b.copyWith(timezone: tz));
        },
      ),
      const SectionHeader('PHYSICAL ADDRESS'),
      for (final (label, value, max, apply) in [
        ('Street address', address.street, 200, (String v) => address.copyWith(street: v)),
        ('City', address.city, 100, (String v) => address.copyWith(city: v)),
        ('Province / State', address.province, 100, (String v) => address.copyWith(province: v)),
        ('Postal code', address.postalCode, 20, (String v) => address.copyWith(postalCode: v)),
        ('Country', address.country, 100, (String v) => address.copyWith(country: v)),
      ])
        _Field(
          icon: Icons.location_on_outlined,
          label: label,
          value: value,
          placeholder: 'Add ${label.toLowerCase()}',
          onTap: () => text(label, value, max, (v) => b.copyWith(address: apply(v))),
        ),
      const SectionHeader('AUTO RESPONDER'),
      SwitchListTile.adaptive(
        secondary: const Icon(Icons.quickreply_outlined),
        title: const Text('Automatic response'),
        subtitle: Text(b.autoReplyEnabled ? 'Replies outside your work hours, once a day per chat' : 'Currently disabled'),
        value: b.autoReplyEnabled,
        onChanged: (v) async {
          if (v && b.autoReplyMessage.trim().isEmpty) {
            final msg = await promptText(context, title: 'Auto reply message', hint: 'Thanks for your message! We are currently closed…', maxLength: 1000);
            if (msg == null || msg.trim().isEmpty || !context.mounted) return;
            await save(biz: b.copyWith(autoReplyEnabled: true, autoReplyMessage: msg.trim()));
            return;
          }
          await save(biz: b.copyWith(autoReplyEnabled: v));
        },
      ),
      if (b.autoReplyEnabled || b.autoReplyMessage.isNotEmpty)
        _Field(
          icon: Icons.notes,
          label: 'Auto reply message',
          value: b.autoReplyMessage,
          onTap: () => text('Auto reply message', b.autoReplyMessage, 1000, (v) => b.copyWith(autoReplyMessage: v)),
        ),
    ];
  }

  Future<void> _changePhoto(BuildContext context, WidgetRef ref, UserProfile me) async {
    final choice = await showChoiceSheet<String>(
      context,
      title: 'Profile photo',
      choices: [
        const Choice('gallery', 'Choose from gallery', icon: Icons.photo_library_outlined),
        const Choice('camera', 'Take photo', icon: Icons.photo_camera_outlined),
        if (me.photoPath != null) const Choice('remove', 'Remove photo', icon: Icons.delete_outline, destructive: true),
      ],
    );
    if (choice == null || !context.mounted) return;
    final repo = ref.read(profileRepositoryProvider);
    final media = ref.read(mediaServiceProvider);
    final old = me.photoPath;
    if (choice == 'remove') {
      await runWithProgress(context, () async {
        await repo.updateProfile(me.uid, clearPhoto: true);
        if (old != null) await media.delete(old);
      });
      return;
    }
    final picked = await ImagePicker().pickImage(
      source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1200,
      imageQuality: 90,
    );
    if (picked == null || !context.mounted) return;
    await runWithProgress(context, () async {
      final compressed = await media.compressImage(File(picked.path), maxEdge: 800);
      final up = await media.upload(compressed, folder: 'avatars/${me.uid}', maxBytes: MediaLimits.avatarBytes);
      await repo.updateProfile(me.uid, photoPath: up.path);
      if (old != null && old != up.path) await media.delete(old);
    }, label: 'Uploading...');
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.icon, required this.label, required this.value, required this.onTap, this.placeholder});

  final IconData icon;
  final String label;
  final String value;
  final String? placeholder;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final empty = value.trim().isEmpty;
    return ListTile(
      leading: Icon(icon),
      title: Text(label, style: Theme.of(context).textTheme.bodySmall),
      subtitle: Text(
        empty ? (placeholder ?? 'Not set') : value,
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: empty ? Theme.of(context).colorScheme.onSurfaceVariant : null),
      ),
      trailing: const Icon(Icons.edit_outlined, size: 18),
      onTap: onTap,
    );
  }
}

/// Searchable IANA time zone list.
Future<String?> pickTimeZone(BuildContext context, String current) => showAppSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (c) => _TimeZonePicker(current: current),
    );

class _TimeZonePicker extends StatefulWidget {
  const _TimeZonePicker({required this.current});

  final String current;

  @override
  State<_TimeZonePicker> createState() => _TimeZonePickerState();
}

class _TimeZonePickerState extends State<_TimeZonePicker> {
  final _all = timeZoneNames();
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = _all.where((z) => z.toLowerCase().contains(_q)).toList();
    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.8,
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.all(Gap.lg),
            child: TextField(
              autofocus: true,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search time zones'),
              onChanged: (v) => setState(() => _q = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (_, i) => ListTile(
                title: Text(list[i]),
                trailing: list[i] == widget.current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(context, list[i]),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Weekly working hours (RN ProfileScreen "Work Hours" modal). Times are
/// stored as "8:00 AM" strings, which the auto-responder understands.
class WorkHoursScreen extends StatefulWidget {
  const WorkHoursScreen({super.key, required this.initial});

  final Map<String, DayHours> initial;

  @override
  State<WorkHoursScreen> createState() => _WorkHoursScreenState();
}

class _WorkHoursScreenState extends State<WorkHoursScreen> {
  late final Map<String, DayHours> _days = {
    for (final d in weekdays) d: widget.initial[d] ?? DayHours.closedDay,
  };

  Future<void> _pickTime(String day, bool open) async {
    final current = _days[day]!;
    final minutes = clockToMinutes(open ? current.open : current.close) ?? (open ? 8 * 60 : 17 * 60);
    final now = DateTime.now();
    final t = await pickDateTime(context, initial: DateTime(now.year, now.month, now.day, minutes ~/ 60, minutes % 60), date: false);
    if (t == null) return;
    final value = minutesToClock(t.hour * 60 + t.minute);
    setState(() => _days[day] = open ? current.copyWith(open: value) : current.copyWith(close: value));
  }

  String? _invalid() {
    for (final e in _days.entries) {
      if (e.value.closed) continue;
      final o = clockToMinutes(e.value.open);
      final c = clockToMinutes(e.value.close);
      if (o == null || c == null || c <= o) return '${e.key}: closing time must be after opening time.';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final error = _invalid();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Work hours'),
        actions: [
          TextButton(onPressed: error == null ? () => Navigator.pop(context, _days) : null, child: const Text('Save')),
        ],
      ),
      body: ListView(
        children: [
          if (error != null)
            Padding(
              padding: const EdgeInsets.all(Gap.lg),
              child: Text(error, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          for (final day in weekdays)
            Builder(builder: (context) {
              final d = _days[day]!;
              return ListTile(
                leading: Switch.adaptive(
                  value: !d.closed,
                  onChanged: (v) => setState(() => _days[day] = v ? const DayHours(open: '8:00 AM', close: '5:00 PM') : DayHours.closedDay),
                ),
                title: Text(day),
                subtitle: d.closed
                    ? const Text('Closed')
                    : Row(children: [
                        TextButton(onPressed: () => _pickTime(day, true), child: Text(d.open)),
                        const Text('to'),
                        TextButton(onPressed: () => _pickTime(day, false), child: Text(d.close)),
                      ]),
              );
            }),
        ],
      ),
    );
  }
}

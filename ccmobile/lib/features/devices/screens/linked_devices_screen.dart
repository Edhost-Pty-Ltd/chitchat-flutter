import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../core/device/device_identity.dart';
import '../../../core/firebase/firebase_providers.dart';
import '../../../core/theme/app_spacing.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/state_views.dart';
import '../../auth/providers/session.dart';
import '../data/linked_devices_repository.dart';

/// Settings → Linked Devices (RN LinkedDevicesScreen). The primary phone
/// links new devices by QR or code and removes them; a companion sees the
/// list read-only.
class LinkedDevicesScreen extends ConsumerStatefulWidget {
  const LinkedDevicesScreen({super.key});

  @override
  ConsumerState<LinkedDevicesScreen> createState() =>
      _LinkedDevicesScreenState();
}

class _LinkedDevicesScreenState extends ConsumerState<LinkedDevicesScreen> {
  bool _linkDone = false;
  bool _showHidden = false;

  bool get _isCompanion => ref.read(isCompanionProvider);

  Future<void> _noAuthority(String action) => showAlert(
    context,
    title: 'Managed on your primary device',
    message:
        "You can't $action from a companion device. Open ChitChat on the phone you signed in with to do this.",
  );

  Future<void> _claim(String requestId) async {
    final ownerName = ref.read(meProvider).displayName;
    final ok = await runWithProgress(context, () async {
      await ref
          .read(linkedDevicesRepositoryProvider)
          .claim(requestId, ownerName: ownerName.isEmpty ? null : ownerName);
      return true;
    }, label: 'Linking device…');
    if (ok == true && mounted) {
      HapticFeedback.mediumImpact();
      setState(() => _linkDone = true);
    }
  }

  Future<void> _addDevice() async {
    if (_isCompanion) return _noAuthority('link devices');
    final mode = await showChoiceSheet<String>(
      context,
      title: 'Link a Device',
      message: 'Open the app on the new device, tap "Link as Companion Device", and approve it here.',
      choices: const [
        Choice('scan', 'Scan QR Code', icon: Icons.qr_code_scanner_rounded),
        Choice('code', 'Enter Code', icon: Icons.keyboard_alt_outlined),
      ],
    );
    if (!mounted || mode == null) return;
    if (mode == 'scan') {
      final status = await Permission.camera.request();
      if (!mounted) return;
      if (!status.isGranted) {
        await showAlert(
          context,
          title: 'Camera permission required',
          message: 'Allow camera access to scan QR codes.',
        );
        return;
      }
      final requestId = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          fullscreenDialog: true,
          builder: (_) => const _QrScanPage(),
        ),
      );
      if (requestId != null && mounted) await _claim(requestId);
    } else {
      final code = await promptText(
        context,
        title: 'Enter Link Code',
        hint: 'XXXXX-XXXXX',
        confirmLabel: 'Link Device',
      );
      if (code == null || code.trim().isEmpty || !mounted) return;
      String? requestId;
      final found = await runWithProgress(context, () async {
        requestId = await ref
            .read(linkedDevicesRepositoryProvider)
            .findByCode(code);
        return true;
      }, label: 'Finding device…');
      if (found != true || !mounted) return;
      if (requestId == null) {
        await showAlert(
          context,
          title: 'Code not found',
          message: 'No pending link request matches that code. Check the code and try again.',
        );
        return;
      }
      await _claim(requestId!);
    }
  }

  Future<void> _remove(LinkedDevice device) async {
    if (_isCompanion) return _noAuthority('remove devices');
    final ok = await confirm(
      context,
      title: 'Remove Device?',
      message: '"${device.name}" will be removed from your account.',
      confirmLabel: 'Remove',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runWithProgress(
      context,
      () => ref.read(linkedDevicesRepositoryProvider).remove(device.id),
      label: 'Removing…',
    );
  }

  Future<void> _rename(LinkedDevice device) async {
    if (_isCompanion) return _noAuthority('rename devices');
    final name = await promptText(
      context,
      title: 'Rename device',
      hint: 'For example: Kitchen iPad',
      initial: device.name,
      confirmLabel: 'Save',
    );
    if (name == null || name.trim().isEmpty || name.trim() == device.name || !mounted) return;
    await runWithProgress(
      context,
      () => ref.read(linkedDevicesRepositoryProvider).rename(device.id, name.trim()),
      label: 'Saving…',
    );
  }

  Future<void> _setHidden(LinkedDevice device, {required bool hidden}) async {
    if (_isCompanion) return _noAuthority('hide devices');
    await runWithProgress(
      context,
      () => ref.read(linkedDevicesRepositoryProvider).setHidden(device.id, hidden: hidden),
      label: hidden ? 'Hiding…' : 'Showing…',
    );
    if (hidden && mounted) {
      showSnack(context, '"${device.name}" is hidden from this list. It is still linked until you remove it.');
    }
  }

  Future<void> _removeAll(String myDeviceId) async {
    if (_isCompanion) return _noAuthority('remove devices');
    final ok = await confirm(
      context,
      title: 'Remove All Devices?',
      message:
          'All other devices will be removed from your account immediately.',
      confirmLabel: 'Remove All',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await runWithProgress(
      context,
      () => ref.read(linkedDevicesRepositoryProvider).removeOthers(myDeviceId),
      label: 'Removing…',
    );
  }

  @override
  Widget build(BuildContext context) {
    final companion = ref.watch(isCompanionProvider);
    final devices = ref.watch(linkedDevicesProvider);
    final me = ref.watch(thisDeviceProvider).value;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Linked Devices'),
        actions: [
          IconButton(
            tooltip: companion
                ? 'Link a device (managed on your primary device)'
                : 'Link a device',
            onPressed: _addDevice,
            icon: Icon(
              companion ? Icons.lock_outline : Icons.add_circle_rounded,
            ),
          ),
        ],
      ),
      body: devices.when(
        loading: () =>
            const Center(child: CircularProgressIndicator.adaptive()),
        error: (e, _) => ErrorView(
          error: e,
          onRetry: () => ref.invalidate(linkedDevicesProvider),
        ),
        data: (list) {
          final current = list.where((d) => d.id == me?.id).firstOrNull;
          final allOthers = list.where((d) => d.id != me?.id).toList();
          final hiddenCount = allOthers.where((d) => d.hidden).length;
          final others = allOthers.where((d) => _showHidden || !d.hidden).toList();
          return ListView(
            padding: const EdgeInsets.all(Gap.lg),
            children: [
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                child: _linkDone
                    ? Card(
                        color: const Color(0xFF22C55E).withValues(alpha: 0.12),
                        child: ListTile(
                          leading: const Icon(
                            Icons.check_circle,
                            color: Color(0xFF22C55E),
                          ),
                          title: const Text('Device linked successfully!'),
                          trailing: IconButton(
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(() => _linkDone = false),
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
              Card(
                child: ListTile(
                  leading: Icon(
                    companion ? Icons.lock_outline : Icons.info_outline,
                    color: theme.colorScheme.primary,
                  ),
                  title: companion ? const Text('View only') : null,
                  subtitle: Text(
                    companion
                        ? "You're signed in on a companion device. You can see which devices are linked, but only the primary phone can add or remove devices."
                        : 'These are devices signed into your account. Tap + to link a new device or tap the sign-out icon to remove one.',
                  ),
                ),
              ),
              Gap.h16,
              if (current != null) ...[
                const _Section('THIS DEVICE'),
                _DeviceCard(
                  device: current,
                  isCurrent: true,
                  readOnly: companion,
                ),
              ],
              if (list.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 48),
                  child: EmptyState(
                    icon: Icons.devices_other_outlined,
                    title: 'No devices linked yet',
                    message: companion ? null : 'Tap + to link this device or another device to your account.',
                  ),
                ),
              if (others.isNotEmpty) ...[
                Gap.h16,
                Row(
                  children: [
                    Expanded(
                      child: _Section('OTHER DEVICES (${others.length})'),
                    ),
                    if (!companion && me != null)
                      TextButton(
                        onPressed: () => _removeAll(me.id),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.error,
                        ),
                        child: const Text('Remove all'),
                      ),
                  ],
                ),
                for (final d in others)
                  _DeviceCard(
                    device: d,
                    readOnly: companion,
                    onRemove: () => _remove(d),
                    onLocked: () => _noAuthority('remove devices'),
                    onRename: () => _rename(d),
                    onToggleHidden: () => _setHidden(d, hidden: !d.hidden),
                  ),
              ],
              if (hiddenCount > 0)
                TextButton.icon(
                  onPressed: () => setState(() => _showHidden = !_showHidden),
                  icon: Icon(_showHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  label: Text(_showHidden ? 'Hide hidden devices again' : 'Show $hiddenCount hidden ${hiddenCount == 1 ? 'device' : 'devices'}'),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.label);
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelMedium?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        letterSpacing: 1.1,
        fontWeight: FontWeight.w700,
      ),
    ),
  );
}

String _relative(DateTime d) {
  final m = DateTime.now().difference(d).inMinutes;
  if (m < 1) return 'just now';
  if (m < 60) return '${m}m ago';
  final h = m ~/ 60;
  if (h < 24) return '${h}h ago';
  final days = h ~/ 24;
  if (days == 1) return 'yesterday';
  if (days < 7) return '${days}d ago';
  return DateFormat('d MMM').format(d);
}

class _DeviceCard extends StatelessWidget {
  const _DeviceCard({
    required this.device,
    this.isCurrent = false,
    this.readOnly = false,
    this.onRemove,
    this.onLocked,
    this.onRename,
    this.onToggleHidden,
  });
  final LinkedDevice device;
  final VoidCallback? onRename;
  final VoidCallback? onToggleHidden;
  final bool isCurrent;
  final bool readOnly;
  final VoidCallback? onRemove;
  final VoidCallback? onLocked;

  IconData get _icon => switch (device.type) {
    'tablet' => Icons.tablet_mac_outlined,
    'desktop' => Icons.desktop_windows_outlined,
    'web' => Icons.language,
    _ => Icons.smartphone_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Gap.md),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 22,
              backgroundColor: theme.colorScheme.primary.withValues(
                alpha: readOnly ? 0.06 : 0.12,
              ),
              child: Icon(
                _icon,
                color: readOnly ? muted : theme.colorScheme.primary,
              ),
            ),
            Gap.w12,
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          device.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                      if (isCurrent) ...[
                        Gap.w8,
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primary,
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            'This device',
                            style: TextStyle(
                              color: theme.colorScheme.onPrimary,
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                      if (device.isCompanion && !isCurrent) ...[
                        Gap.w8,
                        Text(
                          'Companion',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (device.os.isNotEmpty)
                    Text(
                      device.os,
                      style: theme.textTheme.bodySmall?.copyWith(color: muted),
                    ),
                  Gap.h4,
                  Row(
                    children: [
                      Icon(Icons.schedule, size: 12, color: muted),
                      Gap.w4,
                      Text(
                        'Linked ${DateFormat('d MMM y').format(device.linkedAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  Row(
                    children: [
                      Icon(Icons.sensors, size: 12, color: muted),
                      Gap.w4,
                      Text(
                        'Last active ${_relative(device.lastActiveAt)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (!isCurrent && !readOnly && onRename != null)
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) => v == 'rename' ? onRename?.call() : onToggleHidden?.call(),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'rename', child: Text('Rename')),
                  PopupMenuItem(value: 'hide', child: Text(device.hidden ? 'Show in list' : 'Hide from list')),
                ],
              ),
            if (!isCurrent && !readOnly && onRemove != null)
              IconButton(
                onPressed: onRemove,
                icon: Icon(Icons.logout, color: theme.colorScheme.error),
                tooltip: 'Remove ${device.name}',
              ),
            if (!isCurrent && readOnly)
              IconButton(
                onPressed: onLocked,
                icon: Icon(Icons.lock_outline, color: muted),
                tooltip:
                    'Remove ${device.name} (managed on your primary device)',
              ),
          ],
        ),
      ),
    );
  }
}

/// Full-screen QR scanner; pops with the request id from a ChitChat link QR.
class _QrScanPage extends StatefulWidget {
  const _QrScanPage();

  @override
  State<_QrScanPage> createState() => _QrScanPageState();
}

class _QrScanPageState extends State<_QrScanPage> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
  );
  bool _handled = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    for (final b in capture.barcodes) {
      final raw = (b.rawValue ?? '').trim();
      if (raw.isEmpty) continue;
      final m = linkQrPattern.firstMatch(raw);
      if (m == null) {
        setState(() => _error = 'This QR code is not a ChitChat device link.');
        continue;
      }
      _handled = true;
      HapticFeedback.selectionClick();
      Navigator.of(context).pop(m.group(1));
      return;
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.black,
    appBar: AppBar(
      backgroundColor: Colors.black,
      foregroundColor: Colors.white,
      title: const Text('Scan QR Code'),
    ),
    body: Stack(
      children: [
        MobileScanner(controller: _controller, onDetect: _onDetect),
        Center(
          child: Container(
            width: 250,
            height: 250,
            decoration: BoxDecoration(
              border: Border.all(color: Colors.white, width: 3),
              borderRadius: BorderRadius.circular(24),
            ),
          ),
        ),
        Positioned(
          left: 24,
          right: 24,
          bottom: 48,
          child: Column(
            children: [
              const Text(
                'Point the camera at the QR code shown on the other device',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white, fontSize: 15),
              ),
              if (_error != null) ...[
                Gap.h8,
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Color(0xFFFCA5A5)),
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

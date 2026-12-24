import 'dart:ui';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_spacing.dart';
import '../data/security_repository.dart';
import 'pin_change_screen.dart';
import 'pin_setup_screen.dart';

/// PIN security settings screen
class PinSettingsScreen extends ConsumerWidget {
  const PinSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final securitySettings = ref.watch(securitySettingsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('App Security')),
      body: securitySettings.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
        data: (settings) => ListView(
          padding: const EdgeInsets.all(Gap.lg),
          children: [
            // Header
            _SectionHeader(
              icon: Icons.security_rounded,
              title: 'App Lock',
              subtitle: 'Protect your chats with PIN or biometrics',
            ),
            const SizedBox(height: Gap.lg),

            // PIN Lock toggle
            _GlassCard(
              child: SwitchListTile(
                value: settings.pinEnabled,
                onChanged: (enabled) async {
                  if (enabled) {
                    // Setup new PIN
                    final result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (ctx) => const PinSetupScreen(),
                      ),
                    );
                    if (result == true) {
                      ref.invalidate(securitySettingsProvider);
                    }
                  } else {
                    // Remove PIN
                    await _showRemovePinDialog(context, ref);
                  }
                },
                title: const Text('PIN Lock'),
                subtitle: Text(
                  settings.pinEnabled
                      ? '${settings.pinLength}-digit PIN enabled'
                      : 'Disabled',
                ),
                secondary: Icon(
                  Icons.lock_outline_rounded,
                  color: theme.colorScheme.primary,
                ),
              ),
            ),

            if (settings.pinEnabled) ...[
              const SizedBox(height: Gap.md),

              // Change PIN
              _GlassCard(
                child: ListTile(
                  leading: Icon(
                    Icons.edit_rounded,
                    color: theme.colorScheme.primary,
                  ),
                  title: const Text('Change PIN'),
                  subtitle: const Text('Update your security PIN'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () async {
                    final result = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (ctx) => const PinChangeScreen(),
                      ),
                    );
                    if (result == true) {
                      ref.invalidate(securitySettingsProvider);
                    }
                  },
                ),
              ),
              const SizedBox(height: Gap.md),

              // Biometrics toggle
              _GlassCard(
                child: SwitchListTile(
                  value: settings.biometricsEnabled,
                  onChanged: (enabled) async {
                    await ref
                        .read(securityRepositoryProvider)
                        .setBiometricsEnabled(enabled);
                    ref.invalidate(securitySettingsProvider);
                  },
                  title: const Text('Biometric Unlock'),
                  subtitle: const Text('Use fingerprint or face ID'),
                  secondary: Icon(
                    Icons.fingerprint_rounded,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ],

            const SizedBox(height: Gap.xxxl),

            // Info section
            _InfoCard(
              icon: Icons.info_outline_rounded,
              title: 'About App Lock',
              children: const [
                _InfoItem(
                  icon: Icons.check_circle_outline_rounded,
                  text: 'Requires PIN every time you open the app',
                ),
                _InfoItem(
                  icon: Icons.check_circle_outline_rounded,
                  text: 'Works even if app is in background',
                ),
                _InfoItem(
                  icon: Icons.check_circle_outline_rounded,
                  text: 'Biometrics provide quick access',
                ),
                _InfoItem(
                  icon: Icons.warning_amber_rounded,
                  text: 'Make sure you remember your PIN',
                  isWarning: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showRemovePinDialog(BuildContext context, WidgetRef ref) async {
    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) => _RemovePinDialog(),
    );

    if (pin == null) return;

    final success = await ref.read(securityRepositoryProvider).removePin(pin);

    if (!context.mounted) return;

    if (success) {
      ref.invalidate(securitySettingsProvider);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('PIN lock disabled')));
    } else {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Incorrect PIN')));
    }
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(Gap.md),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [theme.colorScheme.primary, theme.colorScheme.secondary],
            ),
            borderRadius: BorderRadius.circular(Radii.md),
          ),
          child: Icon(icon, color: Colors.white),
        ),
        const SizedBox(width: Gap.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                subtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _GlassCard extends StatelessWidget {
  const _GlassCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(Radii.lg),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.7),
            borderRadius: BorderRadius.circular(Radii.lg),
            border: Border.all(
              color: Theme.of(context).colorScheme.outline
                  .withValues(alpha: 0.2),
              width: 1.5,
            ),
          ),
          child: child,
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.children,
  });

  final IconData icon;
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(
          color: theme.colorScheme.primary.withValues(alpha: 0.3),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: theme.colorScheme.primary, size: 20),
              const SizedBox(width: Gap.sm),
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.md),
          ...children,
        ],
      ),
    );
  }
}

class _InfoItem extends StatelessWidget {
  const _InfoItem({
    required this.icon,
    required this.text,
    this.isWarning = false,
  });

  final IconData icon;
  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: Gap.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icon,
            size: 18,
            color: isWarning
                ? theme.colorScheme.error
                : theme.colorScheme.primary,
          ),
          const SizedBox(width: Gap.sm),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: isWarning
                    ? theme.colorScheme.error
                    : theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemovePinDialog extends StatefulWidget {
  @override
  State<_RemovePinDialog> createState() => _RemovePinDialogState();
}

class _RemovePinDialogState extends State<_RemovePinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Remove PIN Lock?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Enter your current PIN to disable app lock.'),
          const SizedBox(height: Gap.lg),
          TextField(
            controller: _controller,
            keyboardType: TextInputType.number,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Current PIN',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop(_controller.text);
          },
          child: const Text('Remove'),
        ),
      ],
    );
  }
}

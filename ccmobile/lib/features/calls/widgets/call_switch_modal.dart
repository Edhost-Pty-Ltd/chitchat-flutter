import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/avatar.dart';
import '../../../core/platform/platform_info.dart';
import '../domain/call_models.dart';

/// Animated modal shown before switching a call from one device to another.
/// The user must confirm — accidental taps won't disrupt an active call.
Future<bool> showCallSwitchModal(
  BuildContext context, {
  required String otherName,
  required String? otherPhotoPath,
  required bool fromCompanion, // true = companion → phone, false = phone → companion
}) async {
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Switch call',
    barrierColor: Colors.black.withValues(alpha: 0.6),
    transitionDuration: const Duration(milliseconds: 380),
    transitionBuilder: (ctx, anim, _, child) {
      final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
      return FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: ScaleTransition(scale: Tween(begin: 0.85, end: 1.0).animate(curved), child: child),
      );
    },
    pageBuilder: (ctx, anim, _) => _CallSwitchDialog(
      otherName: otherName,
      otherPhotoPath: otherPhotoPath,
      fromCompanion: fromCompanion,
    ),
  );
  return result ?? false;
}

class _CallSwitchDialog extends StatefulWidget {
  const _CallSwitchDialog({
    required this.otherName,
    required this.otherPhotoPath,
    required this.fromCompanion,
  });
  final String otherName;
  final String? otherPhotoPath;
  final bool fromCompanion;

  @override
  State<_CallSwitchDialog> createState() => _CallSwitchDialogState();
}

class _CallSwitchDialogState extends State<_CallSwitchDialog>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fromDevice = widget.fromCompanion
        ? (PlatformInfo.isIOS ? 'iPhone' : 'Android')
        : 'web / desktop';
    final toDevice = widget.fromCompanion
        ? 'web / desktop'
        : (PlatformInfo.isIOS ? 'iPhone' : 'Android');

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 360),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1A1A2E), Color(0xFF16213E), Color(0xFF0F3460)],
              ),
              borderRadius: BorderRadius.circular(28),
              border: Border.all(color: Colors.white.withValues(alpha: 0.1), width: 1),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF6C63FF).withValues(alpha: 0.3),
                  blurRadius: 40,
                  spreadRadius: 5,
                ),
              ],
            ),
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // ── Animated avatar with pulse ring ──
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, child) {
                    final t = Curves.easeInOut.transform(_pulse.value);
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        // outer pulse ring
                        Container(
                          width: 100 + 16 * t,
                          height: 100 + 16 * t,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF6C63FF).withValues(alpha: 0.15 + 0.2 * t),
                              width: 2,
                            ),
                          ),
                        ),
                        // inner ring
                        Container(
                          width: 92 + 8 * t,
                          height: 92 + 8 * t,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF6C63FF).withValues(alpha: 0.25 + 0.2 * t),
                              width: 1.5,
                            ),
                          ),
                        ),
                        child!,
                      ],
                    );
                  },
                  child: Avatar(
                    name: widget.otherName,
                    photoPath: widget.otherPhotoPath,
                    size: 80,
                  ),
                ),
                const SizedBox(height: 20),

                // ── Device transfer arrow ──
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _DeviceChip(label: fromDevice, icon: Icons.smartphone_rounded, active: false),
                    const SizedBox(width: 8),
                    _AnimatedArrow(pulse: _pulse),
                    const SizedBox(width: 8),
                    _DeviceChip(label: toDevice, icon: Icons.devices_rounded, active: true),
                  ],
                ),
                const SizedBox(height: 20),

                // ── Title ──
                Text(
                  'Switch call to this device?',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your call with ${widget.otherName} will move to this device. The other device will disconnect.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.65),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 28),

                // ── Buttons ──
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(context).pop(false),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white.withValues(alpha: 0.7),
                          side: BorderSide(color: Colors.white.withValues(alpha: 0.2)),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.of(context).pop(true),
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFF6C63FF),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        ),
                        child: const Text(
                          'Switch',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DeviceChip extends StatelessWidget {
  const _DeviceChip({required this.label, required this.icon, required this.active});
  final String label;
  final IconData icon;
  final bool active;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: active
          ? const Color(0xFF6C63FF).withValues(alpha: 0.25)
          : Colors.white.withValues(alpha: 0.08),
      borderRadius: BorderRadius.circular(20),
      border: Border.all(
        color: active
            ? const Color(0xFF6C63FF).withValues(alpha: 0.6)
            : Colors.white.withValues(alpha: 0.15),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: active ? const Color(0xFF6C63FF) : Colors.white.withValues(alpha: 0.5)),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: active ? Colors.white : Colors.white.withValues(alpha: 0.5),
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
      ],
    ),
  );
}

class _AnimatedArrow extends StatelessWidget {
  const _AnimatedArrow({required this.pulse});
  final Animation<double> pulse;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: pulse,
    builder: (_, _) {
      final t = Curves.easeInOut.transform(pulse.value);
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: List.generate(3, (i) {
          final delay = i / 3.0;
          final v = math.max(0.0, math.sin((t + delay) * math.pi).clamp(0.0, 1.0));
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: Icon(
              Icons.chevron_right_rounded,
              size: 16,
              color: const Color(0xFF6C63FF).withValues(alpha: 0.3 + 0.7 * v),
            ),
          );
        }),
      );
    },
  );
}

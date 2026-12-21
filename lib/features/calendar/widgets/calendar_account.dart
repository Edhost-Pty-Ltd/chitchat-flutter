import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/brand_config.dart';
import '../data/calendar_chat.dart';

/// The ChitChat Calendar picture: the app's logo.
class CalendarAvatar extends ConsumerWidget {
  const CalendarAvatar({super.key, this.size = 54});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final brand = ref.watch(brandProvider);
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.14),
      decoration: BoxDecoration(color: brand.primary.withValues(alpha: 0.12), shape: BoxShape.circle),
      child: ClipOval(child: Image.asset(brand.logoAsset, fit: BoxFit.contain)),
    );
  }
}

/// The verified tick after an official account's name.
class VerifiedBadge extends ConsumerWidget {
  const VerifiedBadge({super.key, this.size = 17});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Padding(
        padding: const EdgeInsets.only(left: 4),
        child: Icon(Icons.verified_rounded, size: size, color: ref.watch(brandProvider).primary),
      );
}

/// The chat list line for ChitChat Calendar: a live countdown to the next
/// meeting or reminder ("Team meeting · 00:42:13"), or null when there is
/// nothing coming (the last message shows instead).
class CalendarCountdown extends ConsumerStatefulWidget {
  const CalendarCountdown({super.key, required this.fallback});
  final Widget fallback;

  @override
  ConsumerState<CalendarCountdown> createState() => _CalendarCountdownState();
}

class _CalendarCountdownState extends ConsumerState<CalendarCountdown> {
  // Each second: the time left, and the next item again (one may have
  // started or ended).
  late final Timer _tick = Timer.periodic(const Duration(seconds: 1), (_) {
    if (!mounted) return;
    ref.invalidate(calendarNextProvider);
    setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  static String _left(Duration d) {
    if (d.inDays >= 2) return 'in ${d.inDays} days';
    final h = d.inHours.toString().padLeft(2, '0');
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final next = ref.watch(calendarNextProvider);
    if (next == null) return widget.fallback;
    final scheme = Theme.of(context).colorScheme;
    final primary = ref.watch(brandProvider).primary;
    final left = next.at.difference(DateTime.now());
    final soon = left < const Duration(hours: 1);
    return Row(children: [
      Icon(next.live ? Icons.circle : (next.meeting ? Icons.event_rounded : Icons.alarm_rounded),
          size: next.live ? 10 : 16, color: next.live ? const Color(0xFFE53935) : (soon ? primary : scheme.onSurfaceVariant)),
      const SizedBox(width: 5),
      Expanded(
        child: Text.rich(
          TextSpan(children: [
            TextSpan(text: next.title, style: TextStyle(color: scheme.onSurfaceVariant)),
            TextSpan(
              text: next.live ? ' is on now' : ' · ${_left(left)}',
              style: TextStyle(
                color: next.live || soon ? primary : scheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ]),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
    ]);
  }
}

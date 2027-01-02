import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/widgets/avatar.dart';
import '../../calls/providers/call_controller.dart';
import '../../calls/screens/call_screen.dart' show callStatusLabel;
import '../../profile/data/profile_repository.dart';
import '../../profile/providers/display_name.dart';
import '../data/active_trips.dart';
import '../data/live_location.dart';
import '../data/trip_route.dart';
import '../screens/location_view_screen.dart';
import 'trip_tile.dart';

const _callGreen = Color(0xFF25D366);

/// Top of the chats list while I'm in a call I left: who, the running time,
/// mute and end. Tap: back to the call screen.
class OngoingCallCard extends ConsumerStatefulWidget {
  const OngoingCallCard({super.key});

  @override
  ConsumerState<OngoingCallCard> createState() => _OngoingCallCardState();
}

class _OngoingCallCardState extends ConsumerState<OngoingCallCard> with SingleTickerProviderStateMixin {
  Timer? _tick;
  late final AnimationController _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat();

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(callControllerProvider);
    if (s == null || !s.live) return const SizedBox.shrink();
    final c = ref.read(callControllerProvider.notifier);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: Material(
        color: dark ? const Color(0xFF0F2A1B) : const Color(0xFFE7F8EE),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () {
            HapticFeedback.selectionClick();
            c.reopen();
          },
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
            child: Row(children: [
              SizedBox(
                width: 48,
                height: 48,
                child: AnimatedBuilder(
                  animation: _pulse,
                  builder: (_, child) => Stack(alignment: Alignment.center, children: [
                    Container(
                      width: 40 + 10 * _pulse.value,
                      height: 40 + 10 * _pulse.value,
                      decoration: BoxDecoration(shape: BoxShape.circle, color: _callGreen.withValues(alpha: 0.35 * (1 - _pulse.value))),
                    ),
                    child!,
                  ]),
                  child: Avatar(name: s.otherName, photoPath: s.otherPhotoPath, size: 40),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Icon(s.isVideo ? Icons.videocam_rounded : Icons.call_rounded, size: 15, color: _callGreen),
                    const SizedBox(width: 5),
                    Text(s.isVideo ? 'On video call' : 'On call',
                        style: const TextStyle(color: _callGreen, fontSize: 12.5, fontWeight: FontWeight.w800)),
                  ]),
                  Text(s.otherName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Text('${callStatusLabel(s, DateTime.now())} · tap to return',
                      style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant, fontFeatures: const [FontFeature.tabularFigures()])),
                ]),
              ),
              _RoundButton(
                tooltip: s.micEnabled ? 'Mute' : 'Unmute',
                icon: s.micEnabled ? Icons.mic_rounded : Icons.mic_off_rounded,
                colour: dark ? Colors.white12 : Colors.black12,
                iconColour: s.micEnabled ? null : Colors.redAccent,
                onTap: c.toggleMic,
              ),
              const SizedBox(width: 6),
              _RoundButton(tooltip: 'End call', icon: Icons.call_end_rounded, colour: const Color(0xFFF0284A), iconColour: Colors.white, onTap: c.hangUp),
            ]),
          ),
        ),
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  const _RoundButton({required this.tooltip, required this.icon, required this.colour, required this.onTap, this.iconColour});
  final String tooltip;
  final IconData icon;
  final Color colour;
  final Color? iconColour;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: colour,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 42, height: 42, child: Icon(icon, size: 21, color: iconColour)),
          ),
        ),
      );
}

void _openTrip(BuildContext context, ActiveTripRef t, LiveLocation? live) {
  openLocationView(
    context,
    LocationViewScreen(
      lat: live?.lat ?? 0,
      lng: live?.lng ?? 0,
      name: 'Live location',
      senderId: t.sharerUid,
      live: t.key,
    ),
  );
}

/// Trips and live locations going on now, as ride-app tiles in the chats list.
class ActiveTripsSection extends ConsumerWidget {
  const ActiveTripsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(activeTripsProvider).value ?? const [];
    if (trips.isEmpty) return const SizedBox.shrink();
    return Column(children: [for (final t in trips.take(3)) _TripEntry(t)]);
  }
}

class _TripEntry extends ConsumerWidget {
  const _TripEntry(this.t);
  final ActiveTripRef t;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final live = ref.watch(liveLocationProvider(t.key)).value;
    if (live == null || !(live.active || live.arrived)) return const SizedBox.shrink();
    final me = ref.watch(currentUidProvider);
    final mine = t.sharerUid == me;
    final name = mine ? 'You' : ref.watch(displayNameProvider(t.sharerUid));
    final photo = ref.watch(userProfileProvider(t.sharerUid)).value?.photoPath;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
      child: GestureDetector(
        onTap: () => _openTrip(context, t, live),
        child: live.isTrip
            ? TripTile(trip: live, name: name, photoPath: photo, mine: mine)
            : _LiveOnlyTile(name: name, photoPath: photo, live: live, mine: mine),
      ),
    );
  }
}

/// A live location without a destination: who, and until when.
class _LiveOnlyTile extends StatelessWidget {
  const _LiveOnlyTile({required this.name, required this.photoPath, required this.live, required this.mine});
  final String name;
  final String? photoPath;
  final LiveLocation live;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: dark ? const Color(0xFF15181E) : Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: tripGreen.withValues(alpha: 0.5)),
      ),
      child: Row(children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: const BoxDecoration(shape: BoxShape.circle, color: tripGreen),
          child: Avatar(name: name, photoPath: photoPath, size: 40),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(mine ? 'You are sharing your live location' : '$name is sharing live location',
                maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            Text('Until ${DateFormat.Hm().format(live.until)} · tap to see on the map',
                style: TextStyle(fontSize: 12.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ]),
        ),
        const Icon(Icons.share_location_rounded, color: tripGreen),
      ]),
    );
  }
}

/// Compact bar on every screen (except the chats list, which shows the full
/// tiles): the first trip going on now. Tap: the live map.
class TripStrip extends ConsumerWidget {
  const TripStrip({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(activeTripsProvider).value ?? const [];
    if (trips.isEmpty) return const SizedBox(width: double.infinity);
    final t = trips.first;
    final live = ref.watch(liveLocationProvider(t.key)).value;
    if (live == null || !live.active) return const SizedBox(width: double.infinity);
    final me = ref.watch(currentUidProvider);
    final mine = t.sharerUid == me;
    final name = mine ? 'You' : ref.watch(displayNameProvider(t.sharerUid));
    final String text;
    if (live.isTrip && live.eta != null) {
      final left = live.eta!.difference(DateTime.now());
      final late = live.lateMinutes >= 2 ? ' · ${live.lateMinutes} min late' : '';
      text = '$name → ${live.dest!.name} · ${DateFormat.Hm().format(live.eta!)}'
          '${left.isNegative ? '' : ' (${formatTripDuration(left)})'}$late';
    } else {
      text = mine ? 'You are sharing your live location' : '$name is sharing live location';
    }
    final more = trips.length > 1 ? '  +${trips.length - 1}' : '';
    return SafeArea(
      bottom: false,
      child: Material(
        color: const Color(0xFF0E1A14),
        child: InkWell(
          onTap: () => _openTrip(context, t, live),
          child: SizedBox(
            height: 40,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(children: [
                Icon(live.isTrip
                    ? (live.mode == TravelMode.foot ? Icons.directions_walk_rounded : Icons.directions_car_rounded)
                    : Icons.share_location_rounded,
                    size: 18, color: tripGreen),
                const SizedBox(width: 8),
                Expanded(
                  child: Text('$text$more',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w600)),
                ),
                if (live.isTrip)
                  SizedBox(
                    width: 44,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: live.progress,
                        minHeight: 5,
                        color: tripGreen,
                        backgroundColor: Colors.white24,
                      ),
                    ),
                  ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right_rounded, color: Colors.white54, size: 20),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

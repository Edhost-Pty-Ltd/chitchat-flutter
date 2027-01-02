import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';

import '../../../core/widgets/avatar.dart';
import '../data/live_location.dart';
import '../data/trip_route.dart';

/// Ride-app green (the live / on-time colour of trips).
const tripGreen = Color(0xFF34D186);
const _tripOrange = Color(0xFFF5A524);

/// A live location with a destination, shown like a ride app's trip card:
/// big arrival time, the sharer with a car / walking badge, a progress bar
/// where the vehicle moves from the start to the flag, and on time / late.
///
/// [map] goes under the progress bar (the chat card's mini map).
class TripTile extends StatelessWidget {
  const TripTile({
    super.key,
    required this.trip,
    required this.name,
    this.photoPath,
    this.mine = false,
    this.map,
    this.onStop,
  });

  final LiveLocation trip;
  final String name;
  final String? photoPath;
  final bool mine;
  final Widget? map;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final surface = dark ? const Color(0xFF15181E) : Colors.white;
    final fg = dark ? Colors.white : const Color(0xFF111418);
    final muted = fg.withValues(alpha: 0.6);
    final dest = trip.dest!;
    final late = trip.lateMinutes;
        final ended = !trip.active && !trip.arrived;
    // Green while on the way and once arrived; grey when sharing just ended.
    final green = !ended;

    final String headline;
    final String sub;
    if (trip.arrived) {
      final at = trip.arrivedAt;
      headline = at == null ? 'Arrived' : 'Arrived ${DateFormat.Hm().format(at)}';
      sub = mine ? 'You reached ${dest.name}' : '$name reached ${dest.name}';
    } else if (ended) {
      headline = 'Trip ended';
      sub = 'Live location is no longer shared';
    } else if (trip.eta != null) {
      final left = trip.eta!.difference(DateTime.now());
      headline = 'Arriving ${DateFormat.Hm().format(trip.eta!)}';
      sub = [
        left.isNegative ? 'Any moment now' : formatTripDuration(left),
        if (trip.remainM != null) formatTripDistance(trip.remainM!),
      ].join(' · ');
    } else {
      headline = 'Finding the route…';
      sub = 'Heading to ${dest.name}';
    }

    final pill = trip.arrived
        ? (text: late >= 2 ? '$late min late' : 'On time', colour: late >= 2 ? _tripOrange : tripGreen, icon: Icons.flag_rounded)
        : ended
            ? (text: 'Ended', colour: Colors.grey, icon: Icons.location_off_rounded)
            : late >= 2
                ? (text: '$late min late', colour: _tripOrange, icon: Icons.schedule_rounded)
                : (text: 'On time', colour: tripGreen, icon: Icons.check_circle_rounded);

    return DecoratedBox(
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: fg.withValues(alpha: dark ? 0.08 : 0.06)),
        boxShadow: [
          BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.35 : 0.08), blurRadius: 18, offset: const Offset(0, 6)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // Top strip: live / ended.
          Container(
            height: 4,
            decoration: BoxDecoration(
                            gradient: LinearGradient(colors: green
                  ? const [tripGreen, Color(0xFF1FB57A)]
                  : [Colors.grey.shade500, Colors.grey.shade600]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _SharerBadge(name: name, photoPath: photoPath, mode: trip.mode, live: green),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(headline,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: fg, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                  const SizedBox(height: 2),
                  Text(sub, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: muted, fontSize: 13, fontWeight: FontWeight.w500)),
                ]),
              ),
              const SizedBox(width: 8),
              _Pill(text: pill.text, colour: pill.colour, icon: pill.icon),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 4),
            child: _TripProgress(progress: trip.progress, mode: trip.mode, active: green, fg: fg),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 2, 14, 12),
            child: Row(children: [
              Text(mine ? 'You' : name, style: TextStyle(color: muted, fontSize: 12)),
              const Spacer(),
              Icon(Icons.flag_rounded, size: 14, color: fg.withValues(alpha: 0.8)),
              const SizedBox(width: 4),
              Flexible(
                child: Text(dest.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: 12.5, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
          if (map != null) SizedBox(height: 120, child: map),
          if (trip.etaFirst != null && late >= 2 && !trip.arrived)
            Container(
              color: _tripOrange.withValues(alpha: 0.12),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(children: [
                const Icon(Icons.notifications_active_rounded, size: 15, color: _tripOrange),
                const SizedBox(width: 6),
                Expanded(
                  child: Text('Expected ${DateFormat.Hm().format(trip.etaFirst!)} · new time sent by ChitChat Alerts',
                      style: TextStyle(color: fg.withValues(alpha: 0.85), fontSize: 12)),
                ),
              ]),
            ),
          if (onStop != null)
            InkWell(
              onTap: onStop,
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 11),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: fg.withValues(alpha: 0.08)))),
                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(Icons.stop_circle_rounded, size: 18, color: theme.colorScheme.error),
                  const SizedBox(width: 6),
                  Text('Stop sharing', style: TextStyle(color: theme.colorScheme.error, fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
        ]),
      ),
    );
  }
}

/// The sharer's photo with a small car / walking badge and a live ring.
class _SharerBadge extends StatelessWidget {
  const _SharerBadge({required this.name, required this.photoPath, required this.mode, required this.live});
  final String name;
  final String? photoPath;
  final TravelMode mode;
  final bool live;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 50,
      height: 50,
      child: Stack(clipBehavior: Clip.none, children: [
        Container(
          padding: const EdgeInsets.all(2.5),
          decoration: BoxDecoration(shape: BoxShape.circle, color: live ? tripGreen : Colors.grey),
          child: Avatar(name: name, photoPath: photoPath, size: 44),
        ),
        Positioned(
          right: -3,
          bottom: -3,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: const Color(0xFF111418),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2),
            ),
            child: Icon(mode == TravelMode.foot ? Icons.directions_walk_rounded : Icons.directions_car_rounded,
                size: 13, color: Colors.white),
          ),
        ),
      ]),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.colour, required this.icon});
  final String text;
  final Color colour;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(color: colour.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(20)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 13, color: colour),
          const SizedBox(width: 4),
          Text(text, style: TextStyle(color: colour, fontSize: 11.5, fontWeight: FontWeight.w800)),
        ]),
      );
}

/// Start dot ── green fill with the vehicle ── flag. The vehicle glides to
/// its new place when the progress changes.
class _TripProgress extends StatelessWidget {
  const _TripProgress({required this.progress, required this.mode, required this.active, required this.fg});
  final double progress;
  final TravelMode mode;
  final bool active;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    const knob = 26.0;
    return SizedBox(
      height: knob,
      child: LayoutBuilder(builder: (context, c) {
        final w = c.maxWidth;
        return TweenAnimationBuilder<double>(
          tween: Tween(end: progress),
          duration: const Duration(milliseconds: 900),
          curve: Curves.easeOutCubic,
          builder: (context, p, _) {
            final x = (w - knob) * p;
            return Stack(clipBehavior: Clip.none, alignment: Alignment.centerLeft, children: [
              // Track.
              Positioned(
                left: 4,
                right: 4,
                child: Container(height: 6, decoration: BoxDecoration(color: fg.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(6))),
              ),
              // Travelled part.
              Positioned(
                left: 4,
                width: (x + knob / 2 - 4).clamp(0.0, w),
                child: Container(
                  height: 6,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: active ? const [Color(0xFF1FB57A), tripGreen] : [Colors.grey, Colors.grey]),
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
              // Start and destination.
              Positioned(
                left: 0,
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    shape: BoxShape.circle,
                    border: Border.all(color: active ? tripGreen : Colors.grey, width: 3),
                  ),
                ),
              ),
              Positioned(
                right: 0,
                child: Icon(Icons.flag_circle_rounded, size: 20, color: p >= 1 ? tripGreen : fg.withValues(alpha: 0.75)),
              ),
              // The vehicle.
              Positioned(
                left: x,
                child: Container(
                  width: knob,
                  height: knob,
                  decoration: BoxDecoration(
                    color: const Color(0xFF111418),
                    shape: BoxShape.circle,
                    border: Border.all(color: active ? tripGreen : Colors.grey, width: 2),
                    boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 6, offset: Offset(0, 2))],
                  ),
                  child: Icon(mode == TravelMode.foot ? Icons.directions_walk_rounded : Icons.directions_car_rounded,
                      size: 14, color: Colors.white),
                ),
              ),
            ]);
          },
        );
      }),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/firebase/functions_api.dart';
import '../../../core/widgets/dialogs.dart';
import '../../../core/widgets/responsive_layout.dart';
import '../data/business_plan.dart';

/// ChitChat Business plans: Starter (free), Growth and Team. Growth and
/// Team add cloud backup of chats and more agents. Payments are a demo for
/// now (marked); choosing a plan switches it on (plans.service.ts).
class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});
  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen> {
  bool _annual = false;
  PlanTier? _busy;

  Future<void> _choose(PlanInfo plan, MyPlan current) async {
    if (plan.tier == current.tier) return;
    final downgrade = plan.tier.index < current.tier.index;
    final price = _annual ? plan.annual : plan.monthly;
    final ok = await confirm(
      context,
      title: downgrade ? 'Switch to ${plan.name}?' : 'Start ${plan.name}',
      message: downgrade
          ? (plan.cloudBackup
                ? 'Your plan changes now.'
                : 'Cloud backup stops. Chats already kept on this phone stay. Agents above the limit keep access until you remove them.')
          : 'R$price ${_annual ? 'per year' : 'per month'}. Demo mode: no money is charged; the plan is switched on straight away.',
      confirmLabel: downgrade ? 'Switch' : 'Start ${plan.name}',
    );
    if (!ok || !mounted) return;
    setState(() => _busy = plan.tier);
    try {
      await ref
          .read(functionsApiProvider)
          .setBusinessPlan(
            plan.tier.name,
            period: _annual ? 'annual' : 'monthly',
          );
      HapticFeedback.mediumImpact();
      if (mounted) showSnack(context, '${plan.name} is now your plan');
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = ref.watch(myPlanProvider).value ?? MyPlan.starter;
    return Scaffold(
      backgroundColor: const Color(0xFF0B1020),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1020),
        foregroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        title: const Text(
          'Plans',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0x33F59E0B),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0x66F59E0B)),
                ),
                child: const Text(
                  'DEMO',
                  style: TextStyle(
                    color: Color(0xFFFBBF24),
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: ReadableWidth(
        maxWidth: 1100,
        child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
        children: [
          const Text(
            'Grow with ChitChat Business',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Back up your chats to the cloud and bring your team in.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white60, fontSize: 14.5),
          ),
          const SizedBox(height: 18),
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: _PeriodToggle(
                annual: _annual,
                onChanged: (v) => setState(() => _annual = v),
              ),
            ),
          ),
          const SizedBox(height: 18),
          // Wide screens: the three plans side by side, the same height.
          LayoutBuilder(builder: (context, box) {
            Widget card(PlanInfo p, {bool fill = false}) => _PlanCard(
                  plan: p,
                  annual: _annual,
                  current: current.tier == p.tier,
                  popular: p.tier == PlanTier.growth,
                  busy: _busy == p.tier,
                  fill: fill,
                  renewsAt: current.tier == p.tier ? current.renewsAt : null,
                  onTap: _busy == null ? () => _choose(p, current) : null,
                );
            if (box.maxWidth >= 860) {
              return IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final (i, p) in plans.values.indexed) ...[
                    if (i > 0) const SizedBox(width: 14),
                    Expanded(child: card(p, fill: true)),
                  ],
                ]),
              );
            }
            return Column(children: [
              for (final p in plans.values) Padding(padding: const EdgeInsets.only(bottom: 14), child: card(p)),
            ]);
          }),
          const SizedBox(height: 14),
          ReadableWidth(child: _Explainer()),
        ],
      ),
      ),
    );
  }
}

class _PeriodToggle extends StatelessWidget {
  const _PeriodToggle({required this.annual, required this.onChanged});
  final bool annual;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    Widget tab(String label, bool on, VoidCallback tap, {String? badge}) =>
        GestureDetector(
          onTap: tap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
            decoration: BoxDecoration(
              color: on ? Colors.white : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: on ? const Color(0xFF0B1020) : Colors.white70,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF10B981),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      badge,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          tab('Monthly', !annual, () => onChanged(false)),
          tab('Yearly', annual, () => onChanged(true), badge: '2 MONTHS FREE'),
        ],
      ),
    );
  }
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.annual,
    required this.current,
    required this.popular,
    required this.busy,
    this.fill = false,
    this.renewsAt,
    this.onTap,
  });
  /// Side by side: the button sits at the bottom of the full-height card.
  final bool fill;
  final PlanInfo plan;
  final bool annual;
  final bool current;
  final bool popular;
  final bool busy;
  final DateTime? renewsAt;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final (a, b) = switch (plan.tier) {
      PlanTier.starter => (const Color(0xFF334155), const Color(0xFF1E293B)),
      PlanTier.growth => (const Color(0xFF6366F1), const Color(0xFF7C3AED)),
      PlanTier.team => (const Color(0xFF0EA5E9), const Color(0xFF10B981)),
    };
    final price = annual ? plan.annual : plan.monthly;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [a, b],
        ),
        border: Border.all(
          color: current ? Colors.white : Colors.white12,
          width: current ? 2 : 1,
        ),
        boxShadow: popular
            ? [
                BoxShadow(
                  color: a.withValues(alpha: 0.45),
                  blurRadius: 26,
                  offset: const Offset(0, 12),
                ),
              ]
            : null,
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  plan.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              if (popular && !current)
                const Flexible(
                  child: _Tag(
                    'MOST POPULAR',
                    Color(0xFFFBBF24),
                    Color(0xFF78350F),
                  ),
                ),
              if (current)
                const Flexible(
                  child: _Tag('YOUR PLAN', Colors.white, Color(0xFF0B1020)),
                ),
              const Spacer(),
              if (plan.cloudBackup)
                const Icon(Ionicons.cloudDone, color: Colors.white70),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                price == 0 ? 'Free' : 'R${NumberFormat('#,##0').format(price)}',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
              if (price > 0)
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 6),
                  child: Text(
                    annual ? '/year' : '/month',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          if (current && renewsAt != null)
            Text(
              'Renews ${DateFormat('d MMM y').format(renewsAt!)}',
              style: const TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
          const SizedBox(height: 12),
          for (final f in plan.features)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3.5),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Ionicons.checkmarkCircle,
                    color: Colors.white,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      f,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        height: 1.25,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        if (fill) const Spacer() else const SizedBox(height: 14),
        if (fill) const SizedBox(height: 14),
        SizedBox(
          width: double.infinity,
          height: 50,
            child: FilledButton(
              onPressed: current ? null : onTap,
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: b,
                disabledBackgroundColor: Colors.white24,
                disabledForegroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: busy
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: b,
                      ),
                    )
                  : Text(
                      current
                          ? 'Current plan'
                          : (price == 0
                                ? 'Switch to Starter'
                                : 'Choose ${plan.name}'),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, this.bg, this.fg);
  final String text;
  final Color bg;
  final Color fg;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
    ),
    child: Text(
      text,
      maxLines: 1,
      softWrap: false,
      overflow: TextOverflow.fade,
      style: TextStyle(
        color: fg,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.6,
      ),
    ),
  );
}

class _Explainer extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.06),
      borderRadius: BorderRadius.circular(20),
    ),
    child: const Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Ionicons.phonePortraitOutline,
              color: Color(0xFFFBBF24),
              size: 18,
            ),
            SizedBox(width: 8),
            Text(
              'On this phone (free)',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SizedBox(height: 4),
        Text(
          'Chats are kept only on this phone. If you lose, reset or replace it, they are gone.',
          style: TextStyle(color: Colors.white60, height: 1.35),
        ),
        SizedBox(height: 12),
        Row(
          children: [
            Icon(Ionicons.cloudDoneOutline, color: Color(0xFF34D399), size: 18),
            SizedBox(width: 8),
            Text(
              'Cloud backup (Growth and Team)',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        SizedBox(height: 4),
        Text(
          'Your chats, photos and voice notes are backed up to your account. Lose your phone and they come back when you sign in on the new one.',
          style: TextStyle(color: Colors.white60, height: 1.35),
        ),
      ],
    ),
  );
}

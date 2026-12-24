import 'dart:ui';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/routing/routes.dart';
import '../../../core/theme/app_spacing.dart';

/// Subscription tiers with premium design
class SubscriptionScreen extends ConsumerStatefulWidget {
  const SubscriptionScreen({super.key});

  @override
  ConsumerState<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

class _SubscriptionScreenState extends ConsumerState<SubscriptionScreen>
    with SingleTickerProviderStateMixin {
  bool _isAnnual = true;
  late final AnimationController _animController;
  late final Animation<double> _fadeIn;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      duration: const Duration(milliseconds: 500),
      vsync: this,
    );
    _fadeIn = CurvedAnimation(parent: _animController, curve: Curves.easeOut);
    _animController.forward();
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: const Text('Choose Your Plan'),
        actions: [
          TextButton(
            onPressed: () => context.pop(),
            child: Text(
              'Skip',
              style: TextStyle(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: [
          // Premium animated gradient background
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0xFF1a0a2e),
                  Color(0xFF16213e),
                  Color(0xFF0f3460),
                ],
              ),
            ),
          ),
          // Decorative circles
          Positioned(
            top: -80,
            right: -60,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF8B5CF6).withValues(alpha: 0.15),
              ),
            ),
          ),
          Positioned(
            bottom: 100,
            left: -80,
            child: Container(
              width: 250,
              height: 250,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF6366F1).withValues(alpha: 0.1),
              ),
            ),
          ),
          // Content
          FadeTransition(
            opacity: _fadeIn,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(
                Gap.lg,
                kToolbarHeight + Gap.xl,
                Gap.lg,
                Gap.xxxl,
              ),
              children: [
                // Hero text
                Text(
                  'Supercharge your\nbusiness',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: Colors.white,
                    height: 1.2,
                  ),
                ),
                const SizedBox(height: Gap.sm),
                Text(
                  'Start free, scale as you grow',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: Colors.white60,
                  ),
                ),
                const SizedBox(height: Gap.xl),

                // Billing toggle
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(Radii.xl),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _PeriodButton(
                          label: 'Monthly',
                          selected: !_isAnnual,
                          onTap: () => setState(() => _isAnnual = false),
                        ),
                        _PeriodButton(
                          label: 'Annual',
                          badge: 'Save 20%',
                          selected: _isAnnual,
                          onTap: () => setState(() => _isAnnual = true),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: Gap.xl),

                // Tiers
                _SubscriptionTier(
                  name: 'Free',
                  monthlyPrice: 0,
                  isAnnual: _isAnnual,
                  description: 'Perfect for getting started',
                  features: const [
                    '100 customers',
                    'Basic messaging',
                    '5 catalog items',
                    'Email support',
                  ],
                  accentColor: const Color(0xFF64748B),
                  icon: Icons.rocket_launch_outlined,
                  isCurrentPlan: true,
                  onSelect: null,
                ),
                const SizedBox(height: Gap.lg),

                _SubscriptionTier(
                  name: 'Pro',
                  monthlyPrice: 99,
                  isAnnual: _isAnnual,
                  description: 'For growing businesses',
                  features: const [
                    'Unlimited customers',
                    'Advanced messaging',
                    'Unlimited catalog items',
                    'Priority support',
                    'Team collaboration (5 agents)',
                    'Advanced analytics',
                    'Custom branding',
                  ],
                  accentColor: const Color(0xFF8B5CF6),
                  icon: Icons.star_rounded,
                  isPopular: true,
                  onSelect: () => context.push(Routes.checkout),
                ),
                const SizedBox(height: Gap.lg),

                _SubscriptionTier(
                  name: 'Enterprise',
                  monthlyPrice: 249,
                  isAnnual: _isAnnual,
                  description: 'For large teams',
                  features: const [
                    'Everything in Pro',
                    'Unlimited agents',
                    'API access',
                    'Dedicated support',
                    'Custom integrations',
                    'Advanced security',
                    'SLA guarantee',
                    'White-label option',
                  ],
                  accentColor: const Color(0xFFD97706),
                  icon: Icons.business_center_rounded,
                  onSelect: () => context.push(Routes.checkout),
                ),
                const SizedBox(height: Gap.xxxl),

                // Trust badges
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _TrustBadge(
                      icon: Icons.lock_outline_rounded,
                      label: 'Secure payment',
                    ),
                    const SizedBox(width: Gap.xl),
                    _TrustBadge(
                      icon: Icons.replay_rounded,
                      label: 'Cancel anytime',
                    ),
                    const SizedBox(width: Gap.xl),
                    _TrustBadge(
                      icon: Icons.support_agent_rounded,
                      label: '24/7 support',
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodButton extends StatelessWidget {
  const _PeriodButton({
    required this.label,
    required this.selected,
    required this.onTap,
    this.badge,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(
          horizontal: Gap.lg,
          vertical: Gap.sm,
        ),
        decoration: BoxDecoration(
          gradient: selected
              ? const LinearGradient(
                  colors: [Color(0xFF8B5CF6), Color(0xFF6366F1)],
                )
              : null,
          borderRadius: BorderRadius.circular(Radii.lg),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : Colors.white60,
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                fontSize: 15,
              ),
            ),
            if (badge != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  badge!,
                  style: TextStyle(
                    color: selected ? Colors.white70 : Colors.white38,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _SubscriptionTier extends StatelessWidget {
  const _SubscriptionTier({
    required this.name,
    required this.monthlyPrice,
    required this.isAnnual,
    required this.description,
    required this.features,
    required this.accentColor,
    required this.icon,
    required this.onSelect,
    this.isPopular = false,
    this.isCurrentPlan = false,
  });

  final String name;
  final double monthlyPrice;
  final bool isAnnual;
  final String description;
  final List<String> features;
  final Color accentColor;
  final IconData icon;
  final VoidCallback? onSelect;
  final bool isPopular;
  final bool isCurrentPlan;

  double get _displayPrice => isAnnual ? monthlyPrice * 12 * 0.8 : monthlyPrice;
  String get _period => isAnnual ? 'per year' : 'per month';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Stack(
      clipBehavior: Clip.none,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(Radii.xl),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 15, sigmaY: 15),
            child: Container(
              padding: const EdgeInsets.all(Gap.xl),
              decoration: BoxDecoration(
                color: isPopular
                    ? accentColor.withValues(alpha: 0.15)
                    : Colors.white.withValues(alpha: 0.07),
                borderRadius: BorderRadius.circular(Radii.xl),
                border: Border.all(
                  color: isPopular
                      ? accentColor.withValues(alpha: 0.6)
                      : Colors.white.withValues(alpha: 0.1),
                  width: isPopular ? 2 : 1.5,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header row
                  Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [accentColor, accentColor.withValues(alpha: 0.7)],
                          ),
                          borderRadius: BorderRadius.circular(Radii.md),
                          boxShadow: [
                            BoxShadow(
                              color: accentColor.withValues(alpha: 0.3),
                              blurRadius: 8,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(icon, color: Colors.white, size: 26),
                      ),
                      const SizedBox(width: Gap.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: theme.textTheme.titleLarge?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                            ),
                            Text(
                              description,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white60,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: Gap.xl),

                  // Price
                  if (monthlyPrice == 0)
                    Text(
                      'Free forever',
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: accentColor,
                      ),
                    )
                  else
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            'R',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Text(
                          _displayPrice.toInt().toString(),
                          style: theme.textTheme.displaySmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                            height: 1,
                          ),
                        ),
                        const SizedBox(width: Gap.sm),
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _period,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: Colors.white54,
                            ),
                          ),
                        ),
                      ],
                    ),

                  if (isAnnual && monthlyPrice > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      'R${monthlyPrice.toInt()}/mo · billed annually',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white38,
                      ),
                    ),
                  ],
                  const SizedBox(height: Gap.xl),

                  // Feature list
                  ...features.map(
                    (f) => Padding(
                      padding: const EdgeInsets.only(bottom: Gap.sm),
                      child: Row(
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              color: accentColor.withValues(alpha: 0.2),
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              Icons.check_rounded,
                              color: accentColor,
                              size: 14,
                            ),
                          ),
                          const SizedBox(width: Gap.sm),
                          Expanded(
                            child: Text(
                              f,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: Gap.xl),

                  // CTA button
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: isCurrentPlan
                        ? OutlinedButton(
                            onPressed: null,
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: Colors.white.withValues(alpha: 0.3),
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(Radii.lg),
                              ),
                            ),
                            child: const Text(
                              'Current Plan',
                              style: TextStyle(color: Colors.white54),
                            ),
                          )
                        : FilledButton(
                            onPressed: onSelect,
                            style: FilledButton.styleFrom(
                              backgroundColor: accentColor,
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(Radii.lg),
                              ),
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  isPopular ? 'Get Started' : 'Choose Plan',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                                const SizedBox(width: Gap.sm),
                                const Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 18,
                                ),
                              ],
                            ),
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // "Most Popular" badge
        if (isPopular)
          Positioned(
            top: -12,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: Gap.md,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [accentColor, accentColor.withValues(alpha: 0.8)],
                ),
                borderRadius: BorderRadius.circular(Radii.full),
                boxShadow: [
                  BoxShadow(
                    color: accentColor.withValues(alpha: 0.5),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.local_fire_department_rounded,
                    color: Colors.white,
                    size: 14,
                  ),
                  SizedBox(width: 4),
                  Text(
                    'MOST POPULAR',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _TrustBadge extends StatelessWidget {
  const _TrustBadge({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(icon, color: Colors.white38, size: 22),
        const SizedBox(height: 4),
        Text(
          label,
          style: const TextStyle(color: Colors.white38, fontSize: 11),
        ),
      ],
    );
  }
}

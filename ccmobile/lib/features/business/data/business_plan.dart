import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/brand_config.dart';
import '../../../core/firebase/firebase_providers.dart';

/// ChitChat Business plans (functions/src/business/plans.service.ts).
enum PlanTier { starter, growth, team }

class PlanInfo {
  const PlanInfo({
    required this.tier,
    required this.name,
    required this.monthly,
    required this.annual,
    required this.agents,
    required this.backupGb,
    required this.features,
  });
  final PlanTier tier;
  final String name;

  /// Rand per month / per year.
  final int monthly;
  final int annual;

  /// Agents on top of the owner.
  final int agents;

  /// Cloud backup space (0 = none: chats kept on the phone only).
  final int backupGb;
  final List<String> features;

  bool get cloudBackup => backupGb > 0;
}

const plans = {
  PlanTier.starter: PlanInfo(
    tier: PlanTier.starter,
    name: 'Starter',
    monthly: 0,
    annual: 0,
    agents: 1,
    backupGb: 0,
    features: ['Catalog, orders and payments', '1 agent besides you', 'Keep chats on this phone', 'Labels and quick replies'],
  ),
  PlanTier.growth: PlanInfo(
    tier: PlanTier.growth,
    name: 'Growth',
    monthly: 149,
    annual: 1490,
    agents: 5,
    backupGb: 10,
    features: ['Everything in Starter', 'Cloud backup of your chats (10 GB)', 'Up to 5 agents', 'Broadcast lists', 'Restore chats on a new phone'],
  ),
  PlanTier.team: PlanInfo(
    tier: PlanTier.team,
    name: 'Team',
    monthly: 399,
    annual: 3990,
    agents: 25,
    backupGb: 100,
    features: ['Everything in Growth', 'Cloud backup (100 GB)', 'Up to 25 agents', 'Team dashboard and availability', 'Priority support'],
  ),
};

/// My plan right now (users/{uid}/private/plan).
class MyPlan {
  const MyPlan({required this.tier, this.period, this.renewsAt, this.demo = true});
  final PlanTier tier;
  final String? period;
  final DateTime? renewsAt;
  final bool demo;
  PlanInfo get info => plans[tier]!;

  static const starter = MyPlan(tier: PlanTier.starter);
}

final myPlanProvider = StreamProvider<MyPlan>((ref) {
  final uid = ref.watch(currentUidProvider);
  // Messenger has no plans: always the free tier (no cloud backup).
  if (uid == null || !ref.watch(brandProvider).isBusiness) return Stream.value(MyPlan.starter);
  return ref.watch(firestoreProvider).doc('users/$uid/private/plan').snapshots().map((d) {
    final m = d.data();
    if (m == null || m['status'] != 'active') return MyPlan.starter;
    final tier = PlanTier.values.where((t) => t.name == m['plan']).firstOrNull ?? PlanTier.starter;
    final renews = (m['renewsAt'] as Timestamp?)?.toDate();
    if (renews != null && renews.isBefore(DateTime.now())) return MyPlan.starter;
    return MyPlan(tier: tier, period: m['period'] as String?, renewsAt: renews, demo: m['demo'] != false);
  });
});

/// Whether this account may back its chats up to the cloud.
final cloudBackupAllowedProvider = Provider<bool>((ref) => ref.watch(myPlanProvider).value?.info.cloudBackup ?? false);

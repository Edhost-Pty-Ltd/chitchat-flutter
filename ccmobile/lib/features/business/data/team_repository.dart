import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/firebase/firebase_providers.dart';
import '../../../core/firebase/functions_api.dart';
import '../../../core/utils/firestore_parsing.dart';

/// Business team (multi-agent) data, served by functions/src/business/
/// agents.service.ts. Same shapes as the RN agent API (src/api/agentApi.ts).
enum MemberRole { owner, admin, agent }

enum MemberStatus { provisioned, active, disabled, removed }

enum AgentAvailability { available, busy, away }

T _enum<T extends Enum>(List<T> values, Object? v, T fallback) =>
    values.where((e) => e.name == v).firstOrNull ?? fallback;

DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v)?.toLocal() : null;

class TeamAgent {
  const TeamAgent({
    required this.agentId,
    required this.displayName,
    required this.role,
    required this.status,
    this.firstName,
    this.surname,
    this.phoneNumber,
    this.availability,
    this.faceEnrolled = false,
    this.faceEnrolledAt,
    this.addedAt,
  });

  final String agentId;
  final String displayName;
  final String? firstName;
  final String? surname;

  /// Only for the agent themselves and managers.
  final String? phoneNumber;
  final MemberRole role;
  final MemberStatus status;
  final AgentAvailability? availability;
  final bool faceEnrolled;
  final DateTime? faceEnrolledAt;
  final DateTime? addedAt;

  factory TeamAgent.fromMap(Map<String, dynamic> m) => TeamAgent(
        agentId: m['agentId'] as String,
        displayName: readString(m['displayName']) ?? 'Team member',
        firstName: readString(m['firstName']),
        surname: readString(m['surname']),
        phoneNumber: readString(m['phoneNumber']),
        role: _enum(MemberRole.values, m['role'], MemberRole.agent),
        status: _enum(MemberStatus.values, m['membershipStatus'], MemberStatus.provisioned),
        availability: AgentAvailability.values.where((e) => e.name == m['agentStatus']).firstOrNull,
        faceEnrolled: m['faceEnrollmentStatus'] == 'enrolled',
        faceEnrolledAt: _date(m['faceEnrolledAt']),
        addedAt: _date(m['addedAt']),
      );
}

class TeamCompany {
  const TeamCompany({
    required this.businessName,
    this.ownerDisplayName,
    this.industry,
    this.about,
    this.email,
    this.website,
    this.address,
    this.scheduleDays = 0,
    this.catalogItemCount = 0,
    this.catalogCollectionCount = 0,
  });

  final String businessName;
  final String? ownerDisplayName;
  final String? industry;
  final String? about;
  final String? email;
  final String? website;
  final String? address;

  /// Days a week with working hours set.
  final int scheduleDays;
  final int catalogItemCount;
  final int catalogCollectionCount;

  factory TeamCompany.fromMap(Map<String, dynamic> m) {
    final address = readMap(m['address']).values.whereType<String>().map((s) => s.trim()).where((s) => s.isNotEmpty).join(', ');
    final schedule = readMap(m['workSchedule']);
    return TeamCompany(
      businessName: readString(m['businessName']) ?? 'Your business',
      ownerDisplayName: readString(m['ownerDisplayName']),
      industry: readString(m['industry']),
      about: readString(m['about']),
      email: readString(m['email']),
      website: readString(m['website']),
      address: address.isEmpty ? null : address,
      scheduleDays: schedule.values.where((v) => v is Map && v['closed'] != true).length,
      catalogItemCount: readInt(m['catalogItemCount']),
      catalogCollectionCount: readInt(m['catalogCollectionCount']),
    );
  }
}

class TeamDashboard {
  const TeamDashboard({
    required this.businessId,
    required this.plan,
    required this.routing,
    required this.autoAssign,
    required this.company,
    required this.viewerId,
    required this.viewerRole,
    required this.viewerStatus,
    required this.viewerAvailability,
    required this.canManage,
    required this.canViewTeam,
    required this.agents,
    required this.totalAgents,
    required this.activeAgents,
    required this.availableAgents,
    required this.enrolledAgents,
    this.createdAt,
  });

  final String businessId;
  final String plan;
  final String routing;
  final bool autoAssign;
  final DateTime? createdAt;
  final TeamCompany company;
  final String viewerId;
  final MemberRole viewerRole;
  final MemberStatus viewerStatus;
  final AgentAvailability? viewerAvailability;

  /// Owner/admin on their primary device.
  final bool canManage;

  /// Owner/admin on any device (a linked web browser sees, but cannot add).
  final bool canViewTeam;

  /// Managers: everyone. Agents: only themselves.
  final List<TeamAgent> agents;
  final int totalAgents;
  final int activeAgents;
  final int availableAgents;
  final int enrolledAgents;

  TeamAgent? get me => agents.where((a) => a.agentId == viewerId).firstOrNull;

  /// Staff (not the owner), for the team charts.
  List<TeamAgent> get staff => agents.where((a) => a.role != MemberRole.owner).toList();

  factory TeamDashboard.fromMap(Map<String, dynamic> m) {
    final business = readMap(m['business']);
    final settings = readMap(business['settings']);
    final viewer = readMap(m['viewer']);
    final summary = readMap(m['summary']);
    return TeamDashboard(
      businessId: business['businessId'] as String,
      plan: readString(business['plan']) ?? 'free',
      routing: readString(settings['routingStrategy']) ?? 'manual',
      autoAssign: readBool(settings['autoAssign']),
      createdAt: _date(business['createdAt']),
      company: TeamCompany.fromMap(readMap(m['company'])),
      viewerId: viewer['agentId'] as String,
      viewerRole: _enum(MemberRole.values, viewer['role'], MemberRole.agent),
      viewerStatus: _enum(MemberStatus.values, viewer['membershipStatus'], MemberStatus.provisioned),
      viewerAvailability: AgentAvailability.values.where((e) => e.name == viewer['agentStatus']).firstOrNull,
      canManage: readBool(viewer['canManageAgents']),
      canViewTeam: readBool(viewer['canViewTeam'], readBool(viewer['canManageAgents'])),
      agents: [
        for (final a in (m['agents'] as List? ?? const []))
          if (a is Map) TeamAgent.fromMap(Map<String, dynamic>.from(a)),
      ],
      totalAgents: readInt(summary['totalAgents']),
      activeAgents: readInt(summary['activeAgents']),
      availableAgents: readInt(summary['availableAgents']),
      enrolledAgents: readInt(summary['enrolledAgents']),
    );
  }
}

/// My row in memberships/{uid} (business, role, status, names), or null.
class MyMembership {
  const MyMembership({required this.businessId, required this.role, required this.status, this.businessName, this.firstName, this.surname});
  final String businessId;
  final MemberRole role;
  final MemberStatus status;
  final String? businessName;
  final String? firstName;
  final String? surname;

  bool get live => status == MemberStatus.provisioned || status == MemberStatus.active;
  bool get isAgentInvite => live && role == MemberRole.agent;
}

final myMembershipProvider = StreamProvider.autoDispose<MyMembership?>((ref) {
  final uid = ref.watch(currentUidProvider);
  if (uid == null) return Stream.value(null);
  return ref.watch(firestoreProvider).collection('memberships').doc(uid).snapshots().map((d) {
    final m = d.data();
    if (m == null) return null;
    return MyMembership(
      businessId: m['businessId'] as String,
      role: _enum(MemberRole.values, m['role'], MemberRole.agent),
      status: _enum(MemberStatus.values, m['status'], MemberStatus.provisioned),
      businessName: readString(m['businessName']),
      firstName: readString(m['firstName']),
      surname: readString(m['surname']),
    );
  }).handleError((_) {});
});

/// businesses/{id}.rosterVersion: bumped by the functions on every roster or
/// availability change, so open dashboards reload.
final _rosterVersionProvider = StreamProvider.autoDispose.family<int, String>((ref, businessId) => ref
    .watch(firestoreProvider)
    .collection('businesses')
    .doc(businessId)
    .snapshots()
    .map((d) => readInt(d.data()?['rosterVersion']))
    .handleError((_) {}));

class TeamDashboardController extends AsyncNotifier<TeamDashboard> {
  @override
  Future<TeamDashboard> build() async {
    ref.watch(currentUidProvider);
    // Membership changes (added to a team, enrollment finished) reload too.
    final membership = ref.watch(myMembershipProvider).value;
    final dashboard = TeamDashboard.fromMap(await ref.read(functionsApiProvider).getTeamDashboard());
    if (membership == null || membership.businessId == dashboard.businessId) {
      ref.listen(_rosterVersionProvider(dashboard.businessId), (prev, next) {
        if (prev?.value != null && next.value != prev?.value) ref.invalidateSelf();
      });
    }
    return dashboard;
  }

  Future<void> refresh() async {
    state = await AsyncValue.guard(build);
  }

  Future<void> setAvailability(AgentAvailability? status) async {
    final d = state.value;
    if (d == null) return;
    await ref.read(functionsApiProvider).setMyAgentStatus(d.businessId, status?.name);
    await refresh();
  }
}

final teamDashboardProvider = AsyncNotifierProvider.autoDispose<TeamDashboardController, TeamDashboard>(TeamDashboardController.new);

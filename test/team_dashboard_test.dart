import 'package:chitchat/core/firebase/firebase_providers.dart';
import 'package:chitchat/features/business/data/team_repository.dart';
import 'package:chitchat/features/business/screens/team_dashboard.dart';
import 'package:chitchat/features/chats/data/presence_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, dynamic> _agent(String id, String name, String role, {String status = 'active', String? avail, bool enrolled = true}) => {
      'agentId': id,
      'displayName': name,
      'firstName': name.split(' ').first,
      'surname': name.split(' ').last,
      'phoneNumber': '+27820000001',
      'role': role,
      'membershipStatus': status,
      'agentStatus': avail,
      'faceEnrollmentStatus': enrolled ? 'enrolled' : 'pending',
      'addedAt': DateTime.now().subtract(const Duration(days: 40)).toIso8601String(),
    };

TeamDashboard _dashboard({required bool manager, bool linkedDevice = false}) => TeamDashboard.fromMap({
      'business': {
        'businessId': '6f1c0e0e-0000-4000-8000-000000000001',
        'plan': 'free',
        'createdAt': '2026-12-01T10:00:00Z',
        'settings': {'autoAssign': false, 'routingStrategy': 'round-robin'},
      },
      'company': {
        'businessName': 'Shimmy Edhost Trading and Consulting Services',
        'ownerDisplayName': 'Shimmy',
        'industry': 'Consulting',
        'email': 'hello@example.com',
        'address': {'line1': '12 Main Rd', 'city': 'Johannesburg'},
        'workSchedule': {'mon': {'open': '08:00', 'close': '17:00', 'closed': false}},
        'catalogItemCount': 3,
        'catalogCollectionCount': 1,
      },
      'viewer': {
        'agentId': manager ? 'owner' : 'a1',
        'role': manager ? 'owner' : 'agent',
        'membershipStatus': 'active',
        'agentStatus': 'available',
        'canManageAgents': manager && !linkedDevice,
        'canViewTeam': manager,
      },
      'agents': manager
          ? [
              _agent('owner', 'Shimmy Owner', 'owner', enrolled: false),
              _agent('a1', 'Ann Agent', 'agent', avail: 'available'),
              _agent('a2', 'Bongani Very-Long-Surname-For-Layout', 'agent', avail: 'busy'),
              _agent('a3', 'Cara New', 'agent', status: 'provisioned', enrolled: false),
            ]
          : [_agent('a1', 'Ann Agent', 'agent', avail: 'available')],
      'summary': manager
          ? {'totalAgents': 3, 'activeAgents': 2, 'availableAgents': 1, 'enrolledAgents': 2}
          : {'totalAgents': 0, 'activeAgents': 0, 'availableAgents': 0, 'enrolledAgents': 0},
    });

Future<void> _pump(WidgetTester tester, TeamDashboard d) async {
  tester.view.physicalSize = const Size(360, 780);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      presenceProvider.overrideWith((ref, uid) => const Stream.empty()),
      isCompanionProvider.overrideWithValue(false),
    ],
    child: MaterialApp(
      home: Scaffold(
        body: Consumer(builder: (context, ref, _) => ListView(children: teamDashboardSections(context, ref, d))),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('owner view: overview, roster and Add agent, no overflow', (tester) async {
    await _pump(tester, _dashboard(manager: true));
    expect(tester.takeException(), isNull);
    expect(find.text('TEAM OVERVIEW'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Add agent'), 200);
    expect(find.text('Add agent'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Cara New'), 200);
    expect(find.text('Setup pending'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('agent view: own workspace only, no team tools', (tester) async {
    await _pump(tester, _dashboard(manager: false));
    expect(tester.takeException(), isNull);
    expect(find.text('Add agent', skipOffstage: false), findsNothing);
    expect(find.text('TEAM OVERVIEW', skipOffstage: false), findsNothing);
    expect(find.text('Your personal agent dashboard'), findsOneWidget);
    expect(find.text('My agent workspace'), findsOneWidget);
  });

  testWidgets('owner on a linked browser: sees the team, cannot add agents', (tester) async {
    await _pump(tester, _dashboard(manager: true, linkedDevice: true));
    expect(tester.takeException(), isNull);
    expect(find.text('TEAM OVERVIEW'), findsOneWidget);
    expect(find.text('Add agent', skipOffstage: false), findsNothing);
    await tester.scrollUntilVisible(find.text('Ann Agent'), 200);
    expect(find.text('Ann Agent'), findsOneWidget);
  });
}

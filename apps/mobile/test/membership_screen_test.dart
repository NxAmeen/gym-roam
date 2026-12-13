import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Future<void> openMembership(WidgetTester tester, FakeMembershipService service) async {
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: service, workoutService: FakeWorkoutService(),
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Profile'));
  await tester.pumpAndSettle();
  final button = find.text('My membership');
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

// Noon UTC, so the date is the same in any time zone the test runs in.
final active = Membership(
  isMember: true,
  validUntil: DateTime.utc(2027, 1, 9, 12),
  planName: 'Monthly, unlimited (sample price)',
  price: 299,
  currency: 'AED',
);

void main() {
  testWidgets('an active member sees the end date, plan and price', (tester) async {
    await openMembership(tester, FakeMembershipService(membership: active));

    expect(find.text('Active until 9 January 2027'), findsOneWidget);
    expect(find.text('Monthly, unlimited (sample price)'), findsOneWidget);
    expect(find.text('AED 299 per month'), findsOneWidget);
    expect(find.text('Payments are not open yet.'), findsOneWidget);
  });

  testWidgets('someone without a membership sees the plan on offer', (tester) async {
    await openMembership(
      tester,
      FakeMembershipService(
        membership: const Membership(
          isMember: false,
          planName: 'Monthly, unlimited (sample price)',
          price: 299,
          currency: 'AED',
        ),
      ),
    );

    expect(find.text('No active membership'), findsOneWidget);
    expect(find.text('AED 299 per month'), findsOneWidget);
    expect(find.textContaining('Active until'), findsNothing);
  });

  testWidgets('a membership without a plan shows no price', (tester) async {
    await openMembership(
      tester,
      FakeMembershipService(
        membership: Membership(isMember: true, validUntil: DateTime.utc(2027, 1, 9, 12)),
      ),
    );

    expect(find.text('Active until 9 January 2027'), findsOneWidget);
    expect(find.textContaining('per month'), findsNothing);
  });

  testWidgets('a price with fils shows two decimals', (tester) async {
    await openMembership(
      tester,
      FakeMembershipService(
        membership: const Membership(
            isMember: false, planName: 'Test', price: 99.5, currency: 'AED'),
      ),
    );

    expect(find.text('AED 99.50 per month'), findsOneWidget);
  });

  testWidgets('a failed load shows a message without the raw error', (tester) async {
    await openMembership(tester, FakeMembershipService(error: Exception('boom')));

    expect(find.text('Could not load your membership.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
    expect(find.textContaining('No active membership'), findsNothing);
  });
}

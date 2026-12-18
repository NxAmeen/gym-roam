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
    expect(find.text('Payments are not open yet.'), findsNothing);
    // Unlimited: no allowance line.
    expect(find.textContaining('visits left'), findsNothing);
  });

  testWidgets('a limited plan shows the visits left this period', (tester) async {
    await openMembership(
      tester,
      FakeMembershipService(
        membership: Membership(
          isMember: true,
          validUntil: DateTime.utc(2027, 1, 9, 12),
          planName: 'Eight visits',
          visitLimit: 8,
          visitsUsed: 3,
        ),
      ),
    );

    expect(find.text('5 of 8 visits left this period'), findsOneWidget);
  });

  testWidgets('a used-up allowance shows none left', (tester) async {
    await openMembership(
      tester,
      FakeMembershipService(
        membership: Membership(
          isMember: true,
          validUntil: DateTime.utc(2027, 1, 9, 12),
          visitLimit: 8,
          visitsUsed: 8,
        ),
      ),
    );

    expect(find.text('0 of 8 visits left this period'), findsOneWidget);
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

  group('join screen', () {
    const offer = Membership(
      isMember: false,
      planName: 'Monthly, unlimited (sample price)',
      price: 299,
      currency: 'AED',
    );

    testWidgets('someone without a membership sees what is included', (tester) async {
      await openMembership(tester, FakeMembershipService(membership: offer));

      expect(find.text('One membership, every partner gym'), findsOneWidget);
      expect(find.text('Monthly, unlimited (sample price)'), findsOneWidget);
      expect(find.text('Check in at any partner gym in all seven Emirates'), findsOneWidget);
      expect(find.text('Show one code at the desk. No paper cards'), findsOneWidget);
      expect(find.text('Workouts, history and weekly streaks'), findsOneWidget);
    });

    testWidgets('the Join button is switched on', (tester) async {
      await openMembership(tester, FakeMembershipService(membership: offer));

      final join = find.widgetWithText(FilledButton, 'Join');
      await tester.ensureVisible(join);
      expect(tester.widget<FilledButton>(join).onPressed, isNotNull);
      expect(find.text('Payments are not open yet.'), findsNothing);
    });

    testWidgets('a member sees no Join button', (tester) async {
      await openMembership(tester, FakeMembershipService(membership: active));

      expect(find.widgetWithText(FilledButton, 'Join'), findsNothing);
      expect(find.text('One membership, every partner gym'), findsNothing);
    });

    testWidgets('fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await openMembership(tester, FakeMembershipService(membership: offer));

      expect(tester.takeException(), isNull);
      // The list builds lazily, so scroll down until the button is built.
      await tester.scrollUntilVisible(
        find.widgetWithText(FilledButton, 'Join'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

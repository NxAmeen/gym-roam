import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const marina = StaffLocation(id: 'loc-1', name: 'Sample Marina');

Future<void> pumpMember(WidgetTester tester, FakeCheckInService service) async {
  await tester.pumpWidget(MaterialApp(
    home: MemberCodeScreen(
      checkInService: service,
      authService: FakeAuthService(),
      membershipService: FakeMembershipService(),
    ),
  ));
  await tester.pump();
}

Future<void> pumpStaff(WidgetTester tester, FakeCheckInService service) async {
  await tester.pumpWidget(MaterialApp(
    home: StaffCheckInScreen(checkInService: service, locations: const [marina]),
  ));
}

Future<void> submit(WidgetTester tester, String code) async {
  await tester.enterText(find.widgetWithText(TextField, 'Member code'), code);
  await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
  await tester.pumpAndSettle();
}

Future<void> seconds(WidgetTester tester, int count) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(seconds: 1));
  }
}

void main() {
  group('member code', () {
    testWidgets('shows the code in two groups with a countdown', (tester) async {
      await pumpMember(tester, FakeCheckInService());

      expect(find.text('ABCD EFG1'), findsOneWidget);
      expect(find.text('Valid for 60 s'), findsOneWidget);
      await seconds(tester, 1);
      expect(find.text('Valid for 59 s'), findsOneWidget);
    });

    testWidgets('a screen reader hears the time left, not a bare number', (tester) async {
      final semantics = tester.ensureSemantics();
      await pumpMember(tester, FakeCheckInService());

      expect(find.semantics.byLabel('Valid for 60 s'), findsOne);
      expect(find.semantics.byValue(RegExp(r'^\d+%?$')), findsNothing);
      semantics.dispose();
    });

    testWidgets('replaces the code when it expires', (tester) async {
      final service = FakeCheckInService();
      await pumpMember(tester, service);

      await seconds(tester, 60);
      await tester.pump();

      expect(service.issued, 2);
      expect(find.text('ABCD EFG2'), findsOneWidget);
    });

    testWidgets('stops replacing after five, until asked', (tester) async {
      final service = FakeCheckInService();
      await pumpMember(tester, service);

      await seconds(tester, 60 * 7);

      expect(service.issued, 6);
      expect(find.text('Code expired'), findsOneWidget);
      await tester.tap(find.text('Get new code'));
      await tester.pump();
      expect(service.issued, 7);
    });

    testWidgets('explains a missing membership', (tester) async {
      await pumpMember(tester, FakeCheckInService(issueError: NoActiveSubscription()));

      expect(find.text("You don't have an active membership."), findsOneWidget);
    });

    testWidgets('explains that the current terms must be agreed first', (tester) async {
      await pumpMember(tester, FakeCheckInService(issueError: ConsentRequired()));

      expect(
        find.text('Agree to the current terms first. Reopen the app to see them.'),
        findsOneWidget,
      );
    });

    testWidgets('explains that the visits for this period are used', (tester) async {
      await pumpMember(tester, FakeCheckInService(issueError: VisitLimitReached()));

      expect(find.text("You've used all your visits for this period."), findsOneWidget);
    });

    testWidgets('can retry after another error', (tester) async {
      final service = FakeCheckInService(issueError: Exception('boom'));
      await pumpMember(tester, service);
      expect(find.text('Could not get a code. Try again.'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);

      service.issueError = null;
      await tester.tap(find.text('Try again'));
      await tester.pump();

      expect(find.text('ABCD EFG1'), findsOneWidget);
    });
  });

  group('staff check-in', () {
    testWidgets('admits and clears the field', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service);

      await submit(tester, 'abcd efgh');

      expect(service.lastCode, 'abcd efgh');
      expect(service.lastLocationId, 'loc-1');
      expect(find.text('Admitted: Member M'), findsOneWidget);
      expect(find.text('abcd efgh'), findsNothing);
    });

    const refusals = {
      'invalid_code': 'Code not recognised.',
      'expired': 'Code has expired. Ask for a new one.',
      'already_used': 'Code was already used.',
      'no_active_subscription': 'No active membership.',
      'own_code': 'You cannot check yourself in.',
      'too_many_attempts': 'Too many wrong codes. Wait a minute.',
      'location_unavailable': 'This gym cannot admit members right now.',
      'not_staff': 'You are not staff at this gym.',
      'visit_limit_reached': 'Visit limit reached for this period.',
      'something_new': 'Not admitted.',
    };
    refusals.forEach((result, message) {
      testWidgets('explains $result', (tester) async {
        await pumpStaff(tester, FakeCheckInService(redeemResult: RedeemResult(result)));

        await submit(tester, 'ABCDEFGH');

        expect(find.text(message), findsOneWidget);
        expect(find.textContaining('Admitted'), findsNothing);
      });
    });

    testWidgets('does nothing for an empty code', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service);

      await submit(tester, '   ');

      expect(service.redeemCalls, 0);
    });

    testWidgets('never shows admitted when the check fails', (tester) async {
      await pumpStaff(tester, FakeCheckInService(redeemError: Exception('boom')));

      await submit(tester, 'ABCDEFGH');

      expect(find.text('Could not check the code. Try again.'), findsOneWidget);
      expect(find.textContaining('Admitted'), findsNothing);
    });
  });

  group('home', () {
    Future<void> pumpHome(WidgetTester tester, FakeCheckInService service) async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          authService: FakeAuthService(profile: {'full_name': 'Member M'}),
          gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
          checkInService: service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('members can show a code but not verify', (tester) async {
      await pumpHome(tester, FakeCheckInService());

      expect(find.text('Check in'), findsOneWidget);
      expect(find.text('Verify a member'), findsNothing);
    });

    testWidgets('staff can also verify', (tester) async {
      await pumpHome(tester, FakeCheckInService(locations: const [marina]));

      await tester.tap(find.text('Verify a member'));
      await tester.pumpAndSettle();

      expect(find.text('Member code'), findsOneWidget);
    });
  });

  testWidgets('a code on screen is replaced after the phone was locked', (tester) async {
    final service = FakeCheckInService();
    await pumpMember(tester, service);
    expect(find.text('ABCD EFG1'), findsOneWidget);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    await tester.pump();

    expect(service.issued, 2);
    expect(find.text('ABCD EFG2'), findsOneWidget);
    expect(find.text('Valid for 60 s'), findsOneWidget);
  });
}

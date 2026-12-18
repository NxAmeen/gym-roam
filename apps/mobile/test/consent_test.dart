// A member who has not agreed to the current consent wording sees it first,
// and can agree or carry on without (their rights stay reachable; the server
// refuses codes and workouts until they agree).
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/auth/consent.dart';
import 'package:gym_mobile/auth/consent_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Future<void> pumpHome(WidgetTester tester, FakeAuthService auth) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: auth,
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(),
      workoutService: FakeWorkoutService(),
    ),
  ));
  await tester.pumpAndSettle();
}

FakeAuthService mustAgree(String current) => FakeAuthService(profile: {'full_name': 'Member A'})
  ..consentStatusValue =
      ConsentStatus(currentVersion: current, myVersion: null, needsConsent: true);

void main() {
  testWidgets('a member who has agreed goes straight to home', (tester) async {
    await pumpHome(tester, FakeAuthService(profile: {'full_name': 'Member A'}));

    expect(find.byType(ConsentScreen), findsNothing);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('a member who must agree sees the wording, and agreeing saves it', (tester) async {
    final auth = mustAgree(consentVersion);
    await pumpHome(tester, auth);

    expect(find.byType(ConsentScreen), findsOneWidget);
    expect(find.text(consentText), findsOneWidget);

    // As at sign-up, the box must be ticked.
    await tester.tap(find.widgetWithText(FilledButton, 'I agree'));
    await tester.pumpAndSettle();
    expect(find.text('Tick the box to agree.'), findsOneWidget);
    expect(auth.giveConsentCalls, 0);

    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.widgetWithText(FilledButton, 'I agree'));
    await tester.pumpAndSettle();

    expect(auth.giveConsentCalls, 1);
    expect(auth.lastConsentGiven, consentVersion);
    expect(find.byType(ConsentScreen), findsNothing);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('Not now goes to home without agreeing', (tester) async {
    final auth = mustAgree(consentVersion);
    await pumpHome(tester, auth);

    await tester.tap(find.widgetWithText(TextButton, 'Not now'));
    await tester.pumpAndSettle();

    expect(find.byType(ConsentScreen), findsNothing);
    expect(auth.giveConsentCalls, 0);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('an app with older wording asks for an update, not agreement', (tester) async {
    await pumpHome(tester, mustAgree('draft-99'));

    expect(find.byType(ConsentScreen), findsOneWidget);
    expect(find.text('Update the app to see the new terms.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'I agree'), findsNothing);
    expect(find.text(consentText), findsNothing);
    expect(find.widgetWithText(TextButton, 'Not now'), findsOneWidget);
  });

  testWidgets('if the check cannot load, home is not blocked', (tester) async {
    final auth = FakeAuthService(profile: {'full_name': 'Member A'})
      ..consentStatusError = Exception('offline');
    await pumpHome(tester, auth);

    expect(find.byType(ConsentScreen), findsNothing);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('a failed save says so and keeps the screen', (tester) async {
    final auth = mustAgree(consentVersion)..giveConsentError = Exception('offline');
    await pumpHome(tester, auth);

    await tester.tap(find.byType(Checkbox));
    await tester.tap(find.widgetWithText(FilledButton, 'I agree'));
    await tester.pumpAndSettle();

    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(find.byType(ConsentScreen), findsOneWidget);
  });
}

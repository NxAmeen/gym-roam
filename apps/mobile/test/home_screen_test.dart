import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Future<void> pumpScreen(WidgetTester tester, FakeAuthService service) async {
  await tester.pumpWidget(MaterialApp(home: HomeScreen(authService: service, gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(), checkInService: FakeCheckInService())));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows a welcome message with the member name', (tester) async {
    await pumpScreen(tester, FakeAuthService(profile: {'full_name': 'Member A'}));

    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('shows a plain welcome when the name is empty', (tester) async {
    await pumpScreen(tester, FakeAuthService(profile: {'full_name': '  '}));

    expect(find.text('Welcome'), findsOneWidget);
  });

  testWidgets('shows "No profile yet." when the member has no row', (tester) async {
    await pumpScreen(tester, FakeAuthService(profile: null));

    expect(find.text('No profile yet.'), findsOneWidget);
  });

  testWidgets('shows an error message when loading fails', (tester) async {
    await pumpScreen(tester, FakeAuthService(profileError: Exception('boom')));

    expect(find.text('Could not load your profile.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('sign out button calls signOut', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Member A'});
    await pumpScreen(tester, service);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pump();

    expect(service.signOutCalls, 1);
  });

  testWidgets('signing out with no connection does not raise an error', (tester) async {
    final service = FakeAuthService(
      profile: {'full_name': 'Member A'},
      signOutError: Exception('no connection'),
    );
    await pumpScreen(tester, service);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await tester.pumpAndSettle();

    expect(service.signOutCalls, 1);
    // An unhandled error from the tap would be reported here.
    expect(tester.takeException(), isNull);
  });
}

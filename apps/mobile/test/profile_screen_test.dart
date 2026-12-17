import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/profile/change_email_screen.dart';
import 'package:gym_mobile/profile/profile_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Future<void> pumpProfile(WidgetTester tester, FakeAuthService service) async {
  await tester.pumpWidget(MaterialApp(home: ProfileScreen(
    authService: service,
    membershipService: FakeMembershipService(),
  )));
  await tester.pumpAndSettle();
}

Finder get nameField => find.widgetWithText(TextFormField, 'Name');
Finder get saveButton => find.widgetWithText(FilledButton, 'Save');

void main() {
  testWidgets('offers a copy of the data, even while deletion is pending', (tester) async {
    await pumpProfile(
      tester,
      FakeAuthService(
        profile: {'deletion_requested_at': '2026-12-10T12:00:00Z'},
        dataError: Exception('offline'),
      ),
    );

    await tester.tap(find.text('Get a copy of my data'));
    await tester.pumpAndSettle();

    expect(find.text('My data'), findsOneWidget);
  });

  testWidgets('shows the saved name and Emirate', (tester) async {
    await pumpProfile(
      tester,
      FakeAuthService(profile: {'full_name': 'Member A', 'emirate_of_residence': 'Dubai'}),
    );

    expect(find.text('Member A'), findsOneWidget);
    expect(find.text('Dubai'), findsOneWidget);
  });

  testWidgets('saves the trimmed name and chosen Emirate', (tester) async {
    final service = FakeAuthService(profile: {'full_name': null});
    await pumpProfile(tester, service);

    await tester.enterText(nameField, '  Member B  ');
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sharjah').last);
    await tester.pumpAndSettle();
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(service.updateCalls, 1);
    expect(service.lastFullName, 'Member B');
    expect(service.lastEmirate, 'Sharjah');
  });

  testWidgets('saves empty fields as null, because both are optional', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Old Name'});
    await pumpProfile(tester, service);

    await tester.enterText(nameField, '   ');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(service.updateCalls, 1);
    expect(service.lastFullName, isNull);
    expect(service.lastEmirate, isNull);
  });

  testWidgets('shows a generic message when saving fails', (tester) async {
    final service = FakeAuthService(
      profile: {'full_name': 'Member A'},
      updateError: Exception('boom'),
    );
    await pumpProfile(tester, service);

    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('does not offer to save when loading fails', (tester) async {
    await pumpProfile(tester, FakeAuthService(profileError: Exception('boom')));

    expect(find.text('Could not load your profile.'), findsOneWidget);
    expect(saveButton, findsNothing);
  });

  testWidgets('home screen shows the new name after editing', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Member A'});
    await tester.pumpWidget(MaterialApp(home: HomeScreen(authService: service, gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(), checkInService: FakeCheckInService())));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.enterText(nameField, 'Member Z');
    await tester.tap(saveButton);
    await tester.pumpAndSettle();

    expect(find.text('Hi Member Z'), findsOneWidget);
  });

  testWidgets('shows the email and opens the change screen', (tester) async {
    await pumpProfile(tester, FakeAuthService(profile: {'email': 'old@example.test'}));

    expect(find.text('old@example.test'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Change email'));
    await tester.pumpAndSettle();

    expect(find.byType(ChangeEmailScreen), findsOneWidget);
  });

  testWidgets('says when a new email is waiting to be confirmed', (tester) async {
    await pumpProfile(
      tester,
      FakeAuthService(profile: {'email': 'old@example.test'}, pendingEmailValue: 'new@example.test'),
    );

    expect(
      find.text('Waiting for you to confirm new@example.test. Check that inbox for the link.'),
      findsOneWidget,
    );
  });

  testWidgets('still loads when the waiting email cannot be checked', (tester) async {
    await pumpProfile(
      tester,
      FakeAuthService(profile: {'email': 'old@example.test'}, pendingEmailError: Exception('offline')),
    );

    expect(find.text('old@example.test'), findsOneWidget);
    expect(find.textContaining('Waiting for you'), findsNothing);
  });

  testWidgets('shows the waiting email after sending a change', (tester) async {
    final service = FakeAuthService(profile: {'email': 'old@example.test'});
    await pumpProfile(tester, service);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Change email'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'New email'), 'new@example.test');
    await tester.enterText(find.widgetWithText(TextFormField, 'Current password'), 'my-password');
    await tester.tap(find.widgetWithText(FilledButton, 'Send confirmation link'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Done'));
    await tester.pumpAndSettle();

    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.textContaining('Waiting for you to confirm new@example.test'), findsOneWidget);
  });
}

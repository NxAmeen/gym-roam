import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Future<void> pumpHome(WidgetTester tester, FakeAuthService service) async {
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: service,
      gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
      checkInService: FakeCheckInService(),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> openConfirmation(WidgetTester tester) async {
  await tapVisible(tester, find.text('Profile'));
  await tapVisible(tester, find.text('Edit profile'));
  await tapVisible(tester, find.widgetWithText(TextButton, 'Delete account'));
}

// Noon UTC, so the date is the same in any time zone the test runs in.
const requestedAt = '2026-12-10T12:00:00Z';
const notice = 'Your account will be deleted on 20 December 2026.';

void main() {
  testWidgets('asks for confirmation and explains what happens', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Member A'});
    await pumpHome(tester, service);

    await openConfirmation(tester);

    expect(find.textContaining('10 days'), findsOneWidget);
    expect(find.textContaining('subscription ends'), findsOneWidget);
    expect(service.deletionRequests, 0);
  });

  testWidgets('going back from the confirmation deletes nothing', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Member A'});
    await pumpHome(tester, service);

    await openConfirmation(tester);
    await tapVisible(tester, find.widgetWithText(TextButton, 'Go back'));

    expect(service.deletionRequests, 0);
  });

  testWidgets('confirming requests deletion and shows the date at home', (tester) async {
    final service = FakeAuthService(profile: {'full_name': 'Member A'});
    await pumpHome(tester, service);

    await openConfirmation(tester);
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Delete my account'));

    expect(service.deletionRequests, 1);
    expect(find.text(notice), findsOneWidget);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('no notice when nothing was requested', (tester) async {
    await pumpHome(tester, FakeAuthService(profile: {'full_name': 'Member A'}));

    expect(find.textContaining('will be deleted'), findsNothing);
    expect(find.text('Keep my account'), findsNothing);
  });

  testWidgets('a pending request can be cancelled', (tester) async {
    final service = FakeAuthService(
        profile: {'full_name': 'Member A', 'deletion_requested_at': requestedAt});
    await pumpHome(tester, service);
    expect(find.text(notice), findsOneWidget);

    await tapVisible(tester, find.text('Keep my account'));

    expect(service.deletionCancels, 1);
    expect(find.textContaining('will be deleted'), findsNothing);
  });

  testWidgets('the delete button is hidden while a request is pending', (tester) async {
    await pumpHome(
        tester,
        FakeAuthService(
            profile: {'full_name': 'Member A', 'deletion_requested_at': requestedAt}));

    await tapVisible(tester, find.text('Profile'));
  await tapVisible(tester, find.text('Edit profile'));

    expect(find.text('Delete account'), findsNothing);
  });

  testWidgets('a failed request shows a message and stays', (tester) async {
    final service = FakeAuthService(
        profile: {'full_name': 'Member A'}, deletionError: Exception('boom'));
    await pumpHome(tester, service);

    await openConfirmation(tester);
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Delete my account'));

    expect(find.text('Could not request deletion. Try again.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('a failed cancel keeps the notice and says so', (tester) async {
    final service = FakeAuthService(
        profile: {'full_name': 'Member A', 'deletion_requested_at': requestedAt},
        deletionError: Exception('boom'));
    await pumpHome(tester, service);

    await tapVisible(tester, find.text('Keep my account'));

    expect(find.text('Could not cancel. Try again.'), findsOneWidget);
    expect(find.text(notice), findsOneWidget);
  });
}

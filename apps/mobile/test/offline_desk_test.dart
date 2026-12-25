import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const marina = StaffLocation(id: 'loc-1', name: 'Sample Marina');
const saved = 'Saved, not yet confirmed. Let them in.';

Future<void> pumpDesk(
  WidgetTester tester,
  FakeCheckInService service, {
  DateTime Function()? now,
}) async {
  // A new key each time, like opening the screen again.
  await tester.pumpWidget(MaterialApp(
    home: StaffCheckInScreen(
      key: UniqueKey(),
      checkInService: service,
      locations: const [marina],
      now: now ?? DateTime.now,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> submit(WidgetTester tester, String code) async {
  await tester.enterText(find.widgetWithText(TextField, 'Member code'), code);
  await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
  await tester.pumpAndSettle();
}

Future<void> sendNow(WidgetTester tester) async {
  await tester.tap(find.text('Send now'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('saves the code and admits when there is no connection', (tester) async {
    await pumpDesk(tester, FakeCheckInService()..offline = true);

    await submit(tester, 'abcd efgh');

    expect(find.text(saved), findsOneWidget);
    expect(find.text('1 waiting to send'), findsOneWidget);
    expect(find.text('abcd efgh'), findsNothing);
    expect(find.textContaining('Admitted'), findsNothing);
  });

  testWidgets('does not save something that is not a code', (tester) async {
    await pumpDesk(tester, FakeCheckInService()..offline = true);

    await submit(tester, 'hello');

    expect(find.text('That is not a check-in code.'), findsOneWidget);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('does not save the same code twice', (tester) async {
    await pumpDesk(tester, FakeCheckInService()..offline = true);

    await submit(tester, 'ABCDEFGH');
    await submit(tester, 'abcd-efgh');

    expect(find.text('This code is already saved. Ask for a new one.'), findsOneWidget);
    expect(find.text(saved), findsNothing);
    expect(find.text('1 waiting to send'), findsOneWidget);
  });

  testWidgets('does not save when the server answers with an error', (tester) async {
    await pumpDesk(tester, FakeCheckInService(redeemError: Exception('boom')));

    await submit(tester, 'ABCDEFGH');

    expect(find.text('Could not check the code. Try again.'), findsOneWidget);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('sends the saved visit with what the desk saw', (tester) async {
    var time = DateTime.utc(2026, 12, 10, 12);
    final service = FakeCheckInService()..offline = true;
    await pumpDesk(tester, service, now: () => time);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    time = time.add(const Duration(hours: 2));
    await sendNow(tester);

    final (visit, sentAt) = service.sent.single;
    expect(visit.code, 'ABCDEFGH');
    expect(visit.locationId, 'loc-1');
    expect(visit.method, VerificationMethod.shortCode);
    expect(visit.id, matches(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'));
    expect(visit.seenAt, DateTime.utc(2026, 12, 10, 12));
    expect(sentAt, DateTime.utc(2026, 12, 10, 14));
    expect(find.text('Sent 1.'), findsOneWidget);
    expect(find.text(saved), findsNothing);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('records when the code was entered, not when the request gave up',
      (tester) async {
    var time = DateTime.utc(2026, 12, 10, 12);
    final service = FakeCheckInService()
      ..offline = true
      ..whileWaiting = () => time = time.add(const Duration(seconds: 15));
    await pumpDesk(tester, service, now: () => time);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    await sendNow(tester);

    expect(service.sent.single.$1.seenAt, DateTime.utc(2026, 12, 10, 12));
  });

  testWidgets('keeps the id of the online attempt, so a lost reply is not flagged',
      (tester) async {
    final service = FakeCheckInService()..offline = true;
    await pumpDesk(tester, service);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    await sendNow(tester);

    expect(service.sent.single.$1.id, service.attemptIds.single);
  });

  testWidgets('gives each attempt its own id', (tester) async {
    final service = FakeCheckInService();
    await pumpDesk(tester, service);

    await submit(tester, 'ABCDEFGH');
    await submit(tester, 'ABCDEFGH');

    expect(service.attemptIds.toSet(), hasLength(2));
  });

  testWidgets('never sends a time before the seen time', (tester) async {
    var time = DateTime.utc(2026, 12, 10, 12);
    final service = FakeCheckInService()..offline = true;
    await pumpDesk(tester, service, now: () => time);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    time = time.subtract(const Duration(hours: 1));
    await sendNow(tester);

    final (visit, sentAt) = service.sent.single;
    expect(sentAt, visit.seenAt);
  });

  testWidgets('says how many were flagged', (tester) async {
    final service = FakeCheckInService()
      ..offline = true
      ..offlineAnswer = 'expired';
    await pumpDesk(tester, service);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    await sendNow(tester);

    expect(find.text('Sent 1. 1 flagged for review.'), findsOneWidget);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('keeps visits while there is still no connection', (tester) async {
    await pumpDesk(tester, FakeCheckInService()..offline = true);
    await submit(tester, 'ABCDEFGH');

    await sendNow(tester);

    expect(find.text('Still no connection.'), findsOneWidget);
    expect(find.text('1 waiting to send'), findsOneWidget);
  });

  for (final answer in ['too_many_attempts', 'not_staff']) {
    testWidgets('keeps visits when the server says $answer', (tester) async {
      final service = FakeCheckInService()
        ..offline = true
        ..offlineAnswer = answer;
      await pumpDesk(tester, service);
      await submit(tester, 'ABCDEFGH');

      service.offline = false;
      await sendNow(tester);

      expect(find.text('Could not send yet. Try again later.'), findsOneWidget);
      expect(find.text('1 waiting to send'), findsOneWidget);
    });
  }

  testWidgets('sends saved visits when the screen is opened again', (tester) async {
    final service = FakeCheckInService()..offline = true;
    await pumpDesk(tester, service);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    await pumpDesk(tester, service);

    expect(service.sent, hasLength(1));
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('sends saved visits after an online check-in', (tester) async {
    final service = FakeCheckInService()..offline = true;
    await pumpDesk(tester, service);
    await submit(tester, 'ABCDEFGH');

    service.offline = false;
    await submit(tester, 'JKMNPQRS');

    expect(service.sent, hasLength(1));
    expect(find.text('Admitted: Member M'), findsOneWidget);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('another staff account does not send them', (tester) async {
    await pumpDesk(tester, FakeCheckInService()..offline = true);
    await submit(tester, 'ABCDEFGH');

    final other = FakeCheckInService(userId: 'staff-2');
    await pumpDesk(tester, other);

    expect(other.sent, isEmpty);
    expect(find.textContaining('waiting to send'), findsNothing);
  });

  testWidgets('an app opened without a connection can still verify', (tester) async {
    Future<void> pumpHome(FakeCheckInService service, {Object? profileError}) async {
      await tester.pumpWidget(MaterialApp(
        home: HomeScreen(
          key: UniqueKey(),
          authService: FakeAuthService(
              profile: {'full_name': 'Member M'}, profileError: profileError),
          gymService: FakeGymService(),
          membershipService: FakeMembershipService(),
          workoutService: FakeWorkoutService(),
          checkInService: service,
        ),
      ));
      await tester.pumpAndSettle();
    }

    await pumpHome(FakeCheckInService(locations: const [marina]));
    await pumpHome(FakeCheckInService()..offline = true, profileError: Exception('offline'));

    expect(find.text('Could not load your profile.'), findsOneWidget);
    await tester.tap(find.text('Verify a member'));
    await tester.pumpAndSettle();
    expect(find.text('Sample Marina'), findsOneWidget);
  });

  testWidgets('saves for the gym chosen when the code was checked', (tester) async {
    final service = FakeCheckInService()..offline = true;
    await tester.pumpWidget(MaterialApp(
      home: StaffCheckInScreen(
        checkInService: service,
        locations: const [marina, StaffLocation(id: 'loc-2', name: 'Sample Creek')],
      ),
    ));
    await tester.pumpAndSettle();
    // Someone changes the gym on screen while the request is waiting.
    service.whileWaiting = () => tester
        .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .onChanged!('loc-2');

    await submit(tester, 'ABCDEFGH');
    expect(find.text(saved), findsOneWidget);

    service
      ..whileWaiting = null
      ..offline = false;
    await sendNow(tester);
    expect(service.sent.single.$1.locationId, 'loc-1');
  });

  testWidgets('home sends saved visits when the app comes back to the front', (tester) async {
    final service = FakeCheckInService(locations: const [marina])..offline = true;
    await pumpDesk(tester, service);
    await submit(tester, 'ABCDEFGH');

    // The gyms are remembered from an earlier visit with a connection.
    SharedPreferences.setMockInitialValues({
      'staff_gyms_staff-1': '[{"id":"loc-1","name":"Sample Marina"}]',
      'offline_visits_staff-1':
          (await SharedPreferences.getInstance()).getStringList('offline_visits_staff-1')!,
    });
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        authService: FakeAuthService(profile: {'full_name': 'Staff S'}),
        gymService: FakeGymService(),
        checkInService: service,
        membershipService: FakeMembershipService(),
        workoutService: FakeWorkoutService(),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 visit not sent yet.'), findsOneWidget);
    expect(service.sent, isEmpty);

    service.offline = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(service.sent.single.$1.code, 'ABCDEFGH');
    expect(find.textContaining('not sent yet'), findsNothing);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/home/home_tab.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/theme.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const desk = StaffLocation(id: 'loc-1', name: 'Sample Marina');

Progress streak(int current, int longest, {int workouts = 2, int visits = 1}) =>
    Progress(
      currentStreak: current,
      longestStreak: longest,
      weekWorkouts: workouts,
      weekVisits: visits,
      totalWorkouts: 12,
      totalMinutes: 340,
      totalVisits: 8,
    );

Future<void> pumpHome(
  WidgetTester tester, {
  FakeWorkoutService? workouts,
  FakeMembershipService? membership,
  FakeCheckInService? checkIn,
  FakeAuthService? auth,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: appTheme(),
    home: HomeScreen(
      authService: auth ?? FakeAuthService(profile: {'full_name': 'Sara'}),
      gymService: FakeGymService(),
      checkInService: checkIn ?? FakeCheckInService(),
      membershipService: membership ?? FakeMembershipService(),
      workoutService: workouts ?? FakeWorkoutService(),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

StreakTrack track(WidgetTester tester) =>
    tester.widget<StreakTrack>(find.byType(StreakTrack));

void main() {
  testWidgets('the streak is a big number with a track to the best', (tester) async {
    await pumpHome(tester, workouts: FakeWorkoutService(progress: streak(3, 5)));

    expect(find.text('Hi Sara'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);
    expect(find.text('weeks\nin a row'), findsOneWidget);
    expect(find.text('Your best is 5 weeks. 3 more to beat it.'), findsOneWidget);
    expect(track(tester).filled, 3);
    expect(track(tester).total, 6);
  });

  testWidgets('one week that is the best run says so', (tester) async {
    await pumpHome(tester, workouts: FakeWorkoutService(progress: streak(1, 1)));

    expect(find.text('week\nin a row'), findsOneWidget);
    expect(find.text('This is your best run yet.'), findsOneWidget);
  });

  testWidgets('no streak says how to start one and keeps the best', (tester) async {
    await pumpHome(tester, workouts: FakeWorkoutService(progress: streak(0, 1)));

    expect(find.text('Train this week to start a streak'), findsOneWidget);
    expect(find.text('Your best is 1 week.'), findsOneWidget);
    expect(find.byType(StreakTrack), findsNothing);
  });

  testWidgets('a long streak hides the track', (tester) async {
    await pumpHome(tester, workouts: FakeWorkoutService(progress: streak(4, 20)));

    expect(find.byType(StreakTrack), findsNothing);
    expect(find.text('Your best is 20 weeks. 17 more to beat it.'), findsOneWidget);
  });

  testWidgets('home counts this week', (tester) async {
    await pumpHome(tester, workouts: FakeWorkoutService(progress: streak(3, 5)));

    expect(find.text('workouts this week'), findsOneWidget);
    expect(find.text('gym visit this week'), findsOneWidget);
  });

  testWidgets('failed progress hides the streak and the counts', (tester) async {
    await pumpHome(
      tester,
      workouts: FakeWorkoutService(progressError: Exception('boom')),
    );

    expect(find.text('Hi Sara'), findsOneWidget);
    expect(find.textContaining('this week'), findsNothing);
    expect(find.textContaining('streak'), findsNothing);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('the check-in card shows the code', (tester) async {
    await pumpHome(tester);
    expect(find.text('Show your code at the desk'), findsOneWidget);

    await tapText(tester, 'Check in');

    expect(find.text('Show this at the desk'), findsOneWidget);
  });

  testWidgets('home shows the plan and end date, and opens membership', (tester) async {
    await pumpHome(
      tester,
      membership: FakeMembershipService(
        membership: Membership(
          isMember: true,
          validUntil: DateTime.utc(2027, 1, 9, 12),
          planName: 'Monthly',
        ),
      ),
    );

    await tapText(tester, 'Monthly. Active until 9 January 2027.');

    expect(find.text('My membership'), findsOneWidget);
  });

  testWidgets('home says when there is no membership', (tester) async {
    await pumpHome(tester);

    expect(find.text('No active membership'), findsOneWidget);
  });

  testWidgets('a failed membership load hides the line', (tester) async {
    await pumpHome(
      tester,
      membership: FakeMembershipService(error: Exception('boom')),
    );

    expect(find.textContaining('membership'), findsNothing);
    expect(find.text('Check in'), findsOneWidget);
  });

  testWidgets('the desk card is above the greeting for staff', (tester) async {
    await pumpHome(tester, checkIn: FakeCheckInService(locations: const [desk]));

    expect(
      tester.getTopLeft(find.text('Verify a member')).dy,
      lessThan(tester.getTopLeft(find.text('Hi Sara')).dy),
    );
  });

  testWidgets('the bottom menu switches between the four places', (tester) async {
    await pumpHome(tester);

    await tapText(tester, 'Gyms');
    expect(find.text('One pass, seven Emirates'), findsOneWidget);

    await tapText(tester, 'Profile');
    expect(find.text('Edit profile'), findsOneWidget);
    expect(find.text('My membership'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);

    await tapText(tester, 'Home');
    expect(find.text('Hi Sara'), findsOneWidget);
  });

  testWidgets('the back button returns to Home first', (tester) async {
    await pumpHome(tester);
    await tapText(tester, 'Gyms');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Hi Sara'), findsOneWidget);
  });

  testWidgets('home and profile fit a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await pumpHome(
      tester,
      workouts: FakeWorkoutService(progress: streak(11, 11, workouts: 12, visits: 7)),
      checkIn: FakeCheckInService(locations: const [desk]),
      auth: FakeAuthService(profile: {'full_name': 'A Member With A Rather Long Name'}),
    );
    expect(tester.takeException(), isNull);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const threeWeeks = Progress(
  currentStreak: 3,
  longestStreak: 5,
  weekWorkouts: 2,
  weekVisits: 1,
  totalWorkouts: 12,
  totalMinutes: 340,
  totalVisits: 8,
);

Future<void> pumpHome(WidgetTester tester, FakeWorkoutService service) async {
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(),
      workoutService: service,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> openHistory(WidgetTester tester, FakeWorkoutService service) async {
  await pumpHome(tester, service);
  await tapVisible(tester, 'Workouts');
  await tapVisible(tester, 'History');
}

void main() {
  testWidgets('home shows the streak in weeks', (tester) async {
    await pumpHome(tester, FakeWorkoutService(progress: threeWeeks));

    expect(find.text('3'), findsOneWidget);
    expect(find.text('weeks\nin a row'), findsOneWidget);
  });

  testWidgets('home shows how to start a streak when there is none', (tester) async {
    await pumpHome(tester, FakeWorkoutService());

    expect(find.text('Train this week to start a streak'), findsOneWidget);
  });

  testWidgets('a failed load hides the streak and keeps home working', (tester) async {
    await pumpHome(tester, FakeWorkoutService(progressError: Exception('boom')));

    expect(find.text('Hi Member A'), findsOneWidget);
    expect(find.textContaining('streak'), findsNothing);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('the streak updates after coming back from workouts', (tester) async {
    final service = FakeWorkoutService();
    await pumpHome(tester, service);
    expect(find.text('Train this week to start a streak'), findsOneWidget);

    service.progress = const Progress(
      currentStreak: 1,
      longestStreak: 1,
      weekWorkouts: 1,
      weekVisits: 0,
      totalWorkouts: 1,
      totalMinutes: 30,
      totalVisits: 0,
    );
    await tapVisible(tester, 'Workouts');
    await tapVisible(tester, 'Home');

    expect(find.text('week\nin a row'), findsOneWidget);
  });

  testWidgets('history shows this week, the streaks and the totals', (tester) async {
    await openHistory(tester, FakeWorkoutService(progress: threeWeeks));

    expect(find.text('This week: 2 workouts, 1 gym visit'), findsOneWidget);
    expect(find.text('Streak: 3 weeks. Longest: 5 weeks'), findsOneWidget);
    expect(find.text('All time: 12 workouts (340 min), 8 gym visits'), findsOneWidget);
  });

  testWidgets('history uses singular words for one', (tester) async {
    await openHistory(
      tester,
      FakeWorkoutService(
        progress: const Progress(
          currentStreak: 1,
          longestStreak: 1,
          weekWorkouts: 1,
          weekVisits: 0,
          totalWorkouts: 1,
          totalMinutes: 20,
          totalVisits: 1,
        ),
      ),
    );

    expect(find.text('This week: 1 workout, 0 gym visits'), findsOneWidget);
    expect(find.text('Streak: 1 week. Longest: 1 week'), findsOneWidget);
    expect(find.text('All time: 1 workout (20 min), 1 gym visit'), findsOneWidget);
  });

  testWidgets('a failed load hides the figures and still lists history', (tester) async {
    await openHistory(
      tester,
      FakeWorkoutService(
        progressError: Exception('boom'),
        history: [
          WorkoutRecord(
            title: 'Sample: Easy cardio',
            completedAt: DateTime.utc(2027, 1, 9, 12),
            durationMin: 20,
          ),
        ],
      ),
    );

    expect(find.text('Sample: Easy cardio'), findsOneWidget);
    expect(find.textContaining('This week'), findsNothing);
    expect(find.textContaining('boom'), findsNothing);
  });
}

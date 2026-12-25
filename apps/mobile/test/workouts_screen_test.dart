import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const starter = Workout(
  id: 'w1',
  title: 'Sample: Full body starter',
  level: 'beginner',
  durationMin: 30,
  category: 'Strength',
);

const exercises = [
  Exercise(name: 'Bodyweight squat', sets: 3, reps: '10'),
  Exercise(name: 'Brisk walk', sets: 1, reps: '10 minutes'),
];

Future<void> tapVisible(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> openWorkouts(WidgetTester tester, FakeWorkoutService service) async {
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
  await tapVisible(tester, 'Workouts');
}

Future<void> openStarter(WidgetTester tester, FakeWorkoutService service) async {
  await openWorkouts(tester, service);
  await tapVisible(tester, 'Sample: Full body starter');
}

void main() {
  testWidgets('a member sees the workouts', (tester) async {
    await openWorkouts(tester, FakeWorkoutService(workouts: [starter]));

    expect(find.text('Sample: Full body starter'), findsOneWidget);
    expect(find.text('Strength, beginner, 30 min'), findsOneWidget);
  });

  testWidgets('without a membership no workouts are listed', (tester) async {
    await openWorkouts(
      tester,
      FakeWorkoutService(member: false, workouts: [starter]),
    );

    expect(find.text('Workouts come with a membership.'), findsOneWidget);
    expect(find.text('Sample: Full body starter'), findsNothing);
  });

  testWidgets('an empty list says so', (tester) async {
    await openWorkouts(tester, FakeWorkoutService());

    expect(find.text('No workouts yet.'), findsOneWidget);
  });

  testWidgets('a failed load shows a message without the raw error', (tester) async {
    await openWorkouts(tester, FakeWorkoutService(loadError: Exception('boom')));

    expect(find.text('Could not load workouts.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('a failed load can be tried again', (tester) async {
    final service = FakeWorkoutService(loadError: Exception('boom'), workouts: [starter]);
    await openWorkouts(tester, service);

    service.loadError = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text(starter.title), findsOneWidget);
  });

  testWidgets('a workout shows its exercises and the safety notice', (tester) async {
    await openStarter(
      tester,
      FakeWorkoutService(workouts: [starter], exercises: exercises),
    );

    expect(find.text('Bodyweight squat'), findsOneWidget);
    expect(find.text('3 sets of 10'), findsOneWidget);
    expect(find.text('1 set of 10 minutes'), findsOneWidget);
    expect(find.textContaining('not medical advice'), findsOneWidget);
  });

  testWidgets('marking as done logs it once', (tester) async {
    final service = FakeWorkoutService(workouts: [starter], exercises: exercises);
    await openStarter(tester, service);

    await tapVisible(tester, 'Mark as done');
    await tester.tap(find.byType(FilledButton), warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(service.logged, ['w1']);
    expect(find.text('Saved to your history'), findsOneWidget);
  });

  testWidgets('a failed save can be tried again', (tester) async {
    final service = FakeWorkoutService(
      workouts: [starter],
      exercises: exercises,
      logError: Exception('boom'),
    );
    await openStarter(tester, service);

    await tapVisible(tester, 'Mark as done');

    expect(find.text('Could not save. Try again.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );

    // The same id again: the first try may have been saved with its reply lost.
    await tapVisible(tester, 'Mark as done');
    expect(service.logIds, hasLength(2));
    expect(service.logIds.toSet(), hasLength(1));
  });

  testWidgets('history lists what was done', (tester) async {
    await openWorkouts(
      tester,
      FakeWorkoutService(history: [
        WorkoutRecord(
          title: 'Sample: Easy cardio',
          completedAt: DateTime.utc(2027, 1, 9, 12),
          durationMin: 20,
        ),
      ]),
    );
    await tapVisible(tester, 'History');

    expect(find.text('Sample: Easy cardio'), findsOneWidget);
    // The date is isolated left-to-right (U+2066 ... U+2069) for Arabic layouts.
    expect(find.text('\u20669 January 2027\u2069, 20 min'), findsOneWidget);
  });

  testWidgets('history stays open without a membership', (tester) async {
    await openWorkouts(tester, FakeWorkoutService(member: false));
    await tapVisible(tester, 'History');

    expect(find.text('Nothing logged yet.'), findsOneWidget);
  });
}

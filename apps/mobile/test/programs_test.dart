import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const squats = Workout(
  id: 'w1',
  title: 'Squats',
  level: 'beginner',
  durationMin: 20,
  category: 'Strength',
);
const cardio = Workout(
  id: 'w2',
  title: 'Easy cardio',
  level: 'beginner',
  durationMin: 20,
  category: 'Cardio',
);

const starter = Program(id: 'p1', title: 'Starter Plan', level: 'beginner', weeks: 2);
const cardioPlan = Program(id: 'p2', title: 'Cardio Plan', level: 'beginner', weeks: 1);

const slots = {
  'p1': [
    ProgramSlot(week: 1, position: 1, workout: squats),
    ProgramSlot(week: 1, position: 2, workout: cardio),
    ProgramSlot(week: 2, position: 1, workout: squats),
  ],
  'p2': [ProgramSlot(week: 1, position: 1, workout: cardio)],
};

const midway = MyProgram(
  programId: 'p1',
  title: 'Starter Plan',
  level: 'beginner',
  weeks: 2,
  done: 5,
  total: 12,
  nextWeek: 2,
  nextTitle: 'Easy cardio',
  available: true,
);

FakeWorkoutService service({MyProgram? current, bool member = true, Object? programError}) =>
    FakeWorkoutService(
      member: member,
      workouts: const [squats, cardio],
      programs: const [starter, cardioPlan],
      programSlots: slots,
      myProgram: current,
      programError: programError,
    );

Future<void> openWorkouts(WidgetTester tester, FakeWorkoutService workouts) async {
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(),
      workoutService: workouts,
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Workouts').last);
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the program card shows the next workout and how far along', (tester) async {
    await openWorkouts(tester, service(current: midway));

    expect(find.text('Your program'), findsOneWidget);
    expect(find.text('Starter Plan'), findsWidgets);
    expect(find.text('Week 2, next: Easy cardio'), findsOneWidget);
    expect(find.text('5 of 12 done'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('a finished program says so', (tester) async {
    await openWorkouts(
      tester,
      service(
        current: const MyProgram(
          programId: 'p1',
          title: 'Starter Plan',
          level: 'beginner',
          weeks: 2,
          done: 3,
          total: 3,
          available: true,
        ),
      ),
    );

    expect(find.text('Finished. Choose another program below.'), findsOneWidget);
    expect(find.textContaining('next:'), findsNothing);
  });

  testWidgets('a paused program says it is not available right now', (tester) async {
    await openWorkouts(
      tester,
      service(
        current: const MyProgram(
          programId: 'p1',
          title: 'Starter Plan',
          level: 'beginner',
          weeks: 2,
          done: 1,
          total: 3,
          nextWeek: 1,
          nextTitle: 'Easy cardio',
          available: false,
        ),
      ),
    );

    expect(find.text('This program is not available right now.'), findsOneWidget);
  });

  testWidgets('programs are listed above the workouts', (tester) async {
    await openWorkouts(tester, service());

    expect(find.text('Your program'), findsNothing);
    expect(find.text('Programs'), findsOneWidget);
    expect(find.text('beginner, 2 weeks'), findsOneWidget);
    expect(find.text('beginner, 1 week'), findsOneWidget);
    final programsTop = tester.getTopLeft(find.text('Programs')).dy;
    final workoutsTop = tester.getTopLeft(find.text('Squats')).dy;
    expect(programsTop, lessThan(workoutsTop));
  });

  testWidgets('a program page shows its weeks and opens a workout', (tester) async {
    await openWorkouts(tester, service());
    await tapVisible(tester, find.text('Starter Plan'));

    expect(find.text('Week 1'), findsOneWidget);
    expect(find.text('Week 2'), findsOneWidget);
    expect(find.text('Squats'), findsNWidgets(2));
    await tapVisible(tester, find.text('Easy cardio'));
    expect(find.text('Mark as done'), findsOneWidget);
  });

  testWidgets('starting a program puts it on the card', (tester) async {
    final workouts = service();
    await openWorkouts(tester, workouts);
    await tapVisible(tester, find.text('Starter Plan'));
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Start program'));

    expect(workouts.started, ['p1']);
    expect(find.text('Your program'), findsOneWidget);
    expect(find.text('Week 1, next: Squats'), findsOneWidget);
  });

  testWidgets('starting another program asks first', (tester) async {
    final workouts = service(current: midway);
    await openWorkouts(tester, workouts);
    await tapVisible(tester, find.text('Cardio Plan'));
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Start this instead'));

    expect(find.text('Start Cardio Plan instead?'), findsOneWidget);
    expect(find.text('You will stop following Starter Plan.'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(workouts.started, isEmpty);

    await tapVisible(tester, find.widgetWithText(FilledButton, 'Start this instead'));
    await tester.tap(find.widgetWithText(TextButton, 'Start'));
    await tester.pumpAndSettle();
    expect(workouts.started, ['p2']);
    expect(find.text('Week 1, next: Easy cardio'), findsOneWidget);
  });

  testWidgets('a member can stop their program from its page', (tester) async {
    final workouts = service(current: midway);
    await openWorkouts(tester, workouts);
    await tapVisible(tester, find.text('Week 2, next: Easy cardio'));
    await tapVisible(tester, find.widgetWithText(OutlinedButton, 'Stop this program'));

    expect(workouts.stops, 1);
    expect(find.text('Your program'), findsNothing);
  });

  testWidgets('a failed start shows a message', (tester) async {
    final workouts = FakeWorkoutService(
      workouts: const [squats],
      programs: const [starter],
      programSlots: slots,
      startError: Exception('boom'),
    );
    await openWorkouts(tester, workouts);
    await tapVisible(tester, find.text('Starter Plan'));
    await tapVisible(tester, find.widgetWithText(FilledButton, 'Start program'));

    expect(find.text('Could not start the program. Try again.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('without a membership: no programs, but past progress stays', (tester) async {
    await openWorkouts(tester, service(member: false, current: midway));

    expect(find.text('Workouts come with a membership.'), findsOneWidget);
    expect(find.text('Programs'), findsNothing);
    expect(find.text('5 of 12 done'), findsOneWidget);
  });

  testWidgets('a failed load shows a message without the raw error', (tester) async {
    await openWorkouts(tester, service(programError: Exception('boom')));

    expect(find.text('Could not load workouts.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openWorkouts(tester, service(current: midway));
    expect(tester.takeException(), isNull);
    await tapVisible(tester, find.text('Week 2, next: Easy cardio'));
    expect(tester.takeException(), isNull);
  });
}

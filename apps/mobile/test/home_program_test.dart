import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/membership/membership_service.dart';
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

const slots = {
  'p1': [
    ProgramSlot(week: 1, position: 1, workout: squats),
    ProgramSlot(week: 2, position: 1, workout: cardio),
  ],
};

MyProgram progressAt(int done, {String? nextId = 'w2', bool available = true}) => MyProgram(
      programId: 'p1',
      title: 'Starter Plan',
      level: 'beginner',
      weeks: 2,
      done: done,
      total: 12,
      nextWeek: nextId == null ? null : 2,
      nextWorkoutId: nextId,
      nextTitle: nextId == null ? null : 'Easy cardio',
      available: available,
    );

// Noon UTC, so the date is the same in any time zone the test runs in.
final active = Membership(
  isMember: true,
  validUntil: DateTime.utc(2027, 1, 9, 12),
  planName: 'Monthly',
  price: 299,
  currency: 'AED',
);

FakeWorkoutService workouts({MyProgram? current, Object? programError}) => FakeWorkoutService(
      workouts: const [squats, cardio],
      programs: const [starter],
      programSlots: slots,
      myProgram: current,
      myProgramError: programError,
    );

Future<void> openHome(
  WidgetTester tester,
  FakeWorkoutService workoutService, {
  Membership? membership,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: HomeScreen(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(membership: membership ?? active),
      workoutService: workoutService,
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the program card sits below the check-in card', (tester) async {
    await openHome(tester, workouts(current: progressAt(5)));

    expect(find.text('Your program'), findsOneWidget);
    expect(find.text('Week 2, next: Easy cardio'), findsOneWidget);
    expect(find.text('5 of 12 done'), findsOneWidget);
    final checkIn = tester.getTopLeft(find.text('Check in')).dy;
    final card = tester.getTopLeft(find.text('Your program')).dy;
    expect(card, greaterThan(checkIn));
  });

  testWidgets('without a program, Home has no program card', (tester) async {
    await openHome(tester, workouts());

    expect(find.text('Your program'), findsNothing);
    expect(find.text('Check in'), findsOneWidget);
  });

  testWidgets('a failed program load hides only the card', (tester) async {
    await openHome(tester, workouts(programError: Exception('boom')));

    expect(find.text('Your program'), findsNothing);
    expect(find.textContaining('boom'), findsNothing);
    expect(find.text('Check in'), findsOneWidget);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('tapping the card opens the next workout', (tester) async {
    await openHome(tester, workouts(current: progressAt(5)));
    await tapVisible(tester, find.text('Week 2, next: Easy cardio'));

    expect(find.widgetWithText(AppBar, 'Easy cardio'), findsOneWidget);
    expect(find.text('Mark as done'), findsOneWidget);
  });

  testWidgets('a finished program opens the program page', (tester) async {
    await openHome(tester, workouts(current: progressAt(12, nextId: null)));
    await tapVisible(tester, find.text('Finished. Choose another program in Workouts.'));

    expect(find.widgetWithText(AppBar, 'Starter Plan'), findsOneWidget);
    expect(find.text('Week 1'), findsOneWidget);
  });

  testWidgets('a paused program opens the program page', (tester) async {
    await openHome(tester, workouts(current: progressAt(5, available: false)));
    await tapVisible(tester, find.text('This program is not available right now.'));

    expect(find.widgetWithText(AppBar, 'Starter Plan'), findsOneWidget);
    expect(find.text('Mark as done'), findsNothing);
  });

  testWidgets('after a membership ends, the card shows but does not open', (tester) async {
    await openHome(
      tester,
      workouts(current: progressAt(5)),
      membership: const Membership(isMember: false),
    );
    await tapVisible(tester, find.text('Week 2, next: Easy cardio'));

    expect(find.text('Mark as done'), findsNothing);
    expect(find.text('Your program'), findsOneWidget);
  });

  testWidgets('coming back after Mark as done updates the card', (tester) async {
    final service = workouts(current: progressAt(5));
    await openHome(tester, service);
    await tapVisible(tester, find.text('Week 2, next: Easy cardio'));
    await tapVisible(tester, find.text('Mark as done'));
    expect(service.logged, ['w2']);

    service.myProgram = progressAt(6);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('6 of 12 done'), findsOneWidget);
  });

  testWidgets('fits a small phone with large text', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await openHome(tester, workouts(current: progressAt(5)));
    await tester.ensureVisible(find.text('5 of 12 done'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('a screen reader hears the program card without a bare number', (tester) async {
    final semantics = tester.ensureSemantics();
    await openHome(tester, workouts(current: progressAt(1)));
    await tester.pumpAndSettle();

    expect(find.semantics.byLabel(RegExp('1 of 12 done')), findsOne);
    expect(find.semantics.byValue(RegExp(r'^\d+%?$')), findsNothing);
    semantics.dispose();
  });
}

// The app laid out right-to-left, ready for Arabic later. The text is still
// English, so only placement and direction are checked here.
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/sign_in_screen.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/home/home_tab.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Widget rtl(Widget home) => MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: TextDirection.rtl, child: child!),
      home: home,
    );

TextDirection? fieldDirection(WidgetTester tester, Type fieldType, String label) => tester
    .widget<EditableText>(find.descendant(
      of: find.widgetWithText(fieldType, label),
      matching: find.byType(EditableText),
    ))
    .textDirection;

const squats = Workout(
  id: 'w1',
  title: 'Squats',
  level: 'beginner',
  durationMin: 20,
  category: 'Strength',
);

FakeWorkoutService workouts() => FakeWorkoutService(
      workouts: const [squats],
      programs: const [Program(id: 'p1', title: 'Starter Plan', level: 'beginner', weeks: 1)],
      programSlots: const {
        'p1': [ProgramSlot(week: 1, position: 1, workout: squats)],
      },
      myProgram: const MyProgram(
        programId: 'p1',
        title: 'Starter Plan',
        level: 'beginner',
        weeks: 1,
        done: 0,
        total: 1,
        nextWeek: 1,
        nextWorkoutId: 'w1',
        nextTitle: 'Squats',
        available: true,
      ),
      progress: const Progress(
        currentStreak: 2,
        longestStreak: 4,
        weekWorkouts: 1,
        weekVisits: 1,
        totalWorkouts: 5,
        totalMinutes: 100,
        totalVisits: 3,
      ),
    );

Widget home({bool member = true}) => HomeScreen(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(
        membership: member
            ? Membership(isMember: true, validUntil: DateTime.utc(2027, 1, 9, 12))
            : const Membership(isMember: false, planName: 'Monthly', price: 299, currency: 'AED'),
      ),
      workoutService: workouts(),
    );

Future<void> tapVisible(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('sign-in email and password stay left-to-right', (tester) async {
    await tester.pumpWidget(rtl(SignInScreen(authService: FakeAuthService())));

    expect(fieldDirection(tester, TextFormField, 'Email'), TextDirection.ltr);
    expect(fieldDirection(tester, TextFormField, 'Password'), TextDirection.ltr);
  });

  testWidgets('sign-up email and password stay left-to-right', (tester) async {
    await tester.pumpWidget(rtl(SignInScreen(authService: FakeAuthService())));
    await tester.tap(find.widgetWithText(TextButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(fieldDirection(tester, TextFormField, 'Email'), TextDirection.ltr);
    expect(fieldDirection(tester, TextFormField, 'Password'), TextDirection.ltr);
  });

  testWidgets('the desk code field stays left-to-right', (tester) async {
    await tester.pumpWidget(rtl(StaffCheckInScreen(
      checkInService: FakeCheckInService(),
      locations: const [StaffLocation(id: 'loc-1', name: 'Sample Marina')],
    )));
    await tester.pumpAndSettle();

    expect(fieldDirection(tester, TextField, 'Member code'), TextDirection.ltr);
  });

  testWidgets('the check-in code reads left-to-right', (tester) async {
    await tester.pumpWidget(rtl(MemberCodeScreen(
      checkInService: FakeCheckInService(),
      authService: FakeAuthService(),
      membershipService: FakeMembershipService(),
    )));
    await tester.pump();

    expect(tester.widget<Text>(find.text('ABCD EFG1')).textDirection, TextDirection.ltr);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home mirrors: check-in icon on the left, no overflow', (tester) async {
    await tester.pumpWidget(rtl(home()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    final icon = tester.getCenter(find.byIcon(Icons.qr_code_2)).dx;
    final title = tester.getCenter(find.text('Check in')).dx;
    expect(icon, lessThan(title));
  });

  testWidgets('the streak bars lean with the reading direction', (tester) async {
    double lean(WidgetTester tester) => tester
        .widget<Container>(find.descendant(
          of: find.byType(StreakTrack),
          matching: find.byType(Container),
        ).first)
        .transform!
        .entry(0, 1);

    await tester.pumpWidget(MaterialApp(home: home()));
    await tester.pumpAndSettle();
    final leftToRight = lean(tester);

    await tester.pumpWidget(rtl(KeyedSubtree(key: UniqueKey(), child: home())));
    await tester.pumpAndSettle();
    final rightToLeft = lean(tester);

    expect(leftToRight, lessThan(0));
    expect(rightToLeft, closeTo(-leftToRight, 0.0001));
  });

  testWidgets('Workouts, a program page and Join fit right-to-left', (tester) async {
    tester.view.physicalSize = const Size(640, 1136);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(rtl(home()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Workouts').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await tapVisible(tester, find.text('Following'));
    expect(find.text('Week 1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    // A new key, so the app starts over: no pages left open, non-member data.
    await tester.pumpWidget(KeyedSubtree(key: UniqueKey(), child: rtl(home(member: false))));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.textContaining('No active membership', findRichText: true));
    // The list builds lazily, so scroll down until the button is built.
    await tester.scrollUntilVisible(
      find.widgetWithText(FilledButton, 'Join'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(tester.takeException(), isNull);
  });
}

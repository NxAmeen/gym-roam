// The app laid out right-to-left, ready for Arabic later. The text is still
// English, so only placement and direction are checked here.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/forgot_password_screen.dart';
import 'package:gym_mobile/auth/sign_in_screen.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/home/home_tab.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/profile/change_email_screen.dart';
import 'package:gym_mobile/profile/my_data_screen.dart';
import 'package:gym_mobile/workouts/history_screen.dart';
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

  // Lines that start with a date: the date is isolated left-to-right, between
  // the Unicode marks U+2066 and U+2069, so it does not get jumbled.
  const lri = '\u2066';
  const pdi = '\u2069';

  testWidgets('workout history keeps its date left-to-right', (tester) async {
    await tester.pumpWidget(rtl(HistoryScreen(
      workoutService: FakeWorkoutService(history: [
        WorkoutRecord(
          title: 'Sample: Easy cardio',
          completedAt: DateTime.utc(2027, 1, 9, 12),
          durationMin: 20,
        ),
      ]),
    )));
    await tester.pumpAndSettle();

    expect(find.text('${lri}9 January 2027$pdi, 20 min'), findsOneWidget);
  });

  final Map<String, dynamic> myData = {
    'profile': {'full_name': 'Member A', 'created_at': '2026-01-01T08:00:00Z'},
    'memberships': [
      {
        'plan': 'Monthly',
        'status': 'active',
        'period_start': '2026-01-01T08:00:00Z',
        'period_end': '2026-02-01T08:00:00Z',
      },
    ],
    'visits': [
      {
        'gym': 'Marina Test',
        'emirate': 'Dubai',
        'checked_in_at': '2026-01-05T08:00:00Z',
        'method': 'short_code',
      },
    ],
    'workouts': [
      {'title': 'Squats', 'completed_at': '2026-01-06T08:00:00Z', 'duration_min': 30},
    ],
  };

  Future<void> pumpMyData(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(rtl(MyDataScreen(authService: FakeAuthService(data: myData))));
    await tester.pumpAndSettle();
  }

  // Times depend on the device's time zone, so only the shape is checked.
  Finder isolatedThen(String rest) => find.byWidgetPredicate((widget) {
        if (widget is! Text) return false;
        final text = widget.data ?? '';
        return text.startsWith(lri) &&
            text.endsWith('$pdi, $rest') &&
            RegExp('^$lri[^$lri$pdi]+$pdi, ').hasMatch(text);
      });

  testWidgets('My data keeps dates that start a line left-to-right', (tester) async {
    await pumpMyData(tester);

    expect(
      find.text('${lri}1 January 2026$pdi to ${lri}1 February 2026$pdi, active'),
      findsOneWidget,
    );
    expect(isolatedThen('Short code'), findsOneWidget);
    expect(isolatedThen('30 minutes'), findsOneWidget);
  });

  testWidgets('the report screen keeps the record dates left-to-right', (tester) async {
    final service = FakeAuthService(data: {
      ...myData,
      'memberships': [
        {...(myData['memberships'] as List<dynamic>).first as Map<String, dynamic>, 'id': 'm1'},
      ],
    });
    tester.view.physicalSize = const Size(800, 3000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(rtl(MyDataScreen(authService: service)));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Report a problem'));
    await tester.pumpAndSettle();

    expect(
      find.text('${lri}1 January 2026$pdi to ${lri}1 February 2026$pdi, active'),
      findsOneWidget,
    );
  });

  testWidgets('My data copies text without direction marks', (tester) async {
    String? clipboard;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map<dynamic, dynamic>)['text'] as String;
        }
        return null;
      },
    );
    await pumpMyData(tester);

    await tester.ensureVisible(find.text('Copy all'));
    await tester.tap(find.text('Copy all'));
    await tester.pump();

    expect(clipboard, isNotNull);
    expect(clipboard!.contains(lri) || clipboard!.contains(pdi), isFalse);
  });

  testWidgets('password reset fields stay left-to-right', (tester) async {
    await tester.pumpWidget(rtl(ForgotPasswordScreen(authService: FakeAuthService())));
    expect(fieldDirection(tester, TextFormField, 'Email'), TextDirection.ltr);

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'member@example.test');
    await tester.tap(find.widgetWithText(FilledButton, 'Send code'));
    await tester.pumpAndSettle();

    for (final label in ['Code', 'New password', 'New password again']) {
      expect(fieldDirection(tester, TextFormField, label), TextDirection.ltr, reason: label);
    }
  });

  testWidgets('change email fields stay left-to-right', (tester) async {
    await tester.pumpWidget(rtl(ChangeEmailScreen(
      authService: FakeAuthService(),
      currentEmail: 'old@example.test',
    )));

    expect(fieldDirection(tester, TextFormField, 'New email'), TextDirection.ltr);
    expect(fieldDirection(tester, TextFormField, 'Current password'), TextDirection.ltr);
  });
}

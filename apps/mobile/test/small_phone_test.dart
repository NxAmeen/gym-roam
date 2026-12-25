// Every screen on a small phone with the text size turned up, with long names.
// A layout that does not fit fails the test by itself.
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/auth/consent_screen.dart';
import 'package:gym_mobile/auth/forgot_password_screen.dart';
import 'package:gym_mobile/auth/sign_in_screen.dart';
import 'package:gym_mobile/auth/sign_up_screen.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/gyms/gyms_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:gym_mobile/membership/membership_screen.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/profile/change_email_screen.dart';
import 'package:gym_mobile/profile/my_data_screen.dart';
import 'package:gym_mobile/profile/profile_screen.dart';
import 'package:gym_mobile/profile/report_record_screen.dart';
import 'package:gym_mobile/theme.dart';
import 'package:gym_mobile/workouts/history_screen.dart';
import 'package:gym_mobile/workouts/program_screen.dart';
import 'package:gym_mobile/workouts/workout_detail_screen.dart';
import 'package:gym_mobile/workouts/workout_service.dart';
import 'package:gym_mobile/workouts/workouts_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const long = 'Extraordinarily Long Strength and Conditioning Name';
const email = 'a.very.long.member.address@example-company.test';

const workout = Workout(id: 'w1', title: long, level: 'intermediate', durationMin: 45, category: long);
const program = Program(id: 'p1', title: long, level: 'intermediate', weeks: 12);
const gym = Gym(name: long, emirate: 'Umm Al Quwain', address: '$long, $long');
const branch = StaffLocation(id: 'l1', name: long);

FakeAuthService auth() => FakeAuthService(
      profile: {'full_name': long, 'email': email, 'emirate_of_residence': 'Umm Al Quwain'},
    );

FakeWorkoutService workouts() => FakeWorkoutService(
      workouts: const [workout],
      programs: const [program],
      programSlots: const {
        'p1': [ProgramSlot(week: 1, position: 1, workout: workout)],
      },
      history: [WorkoutRecord(title: long, completedAt: DateTime(2026, 12, 1), durationMin: 45)],
      exercises: const [Exercise(name: long, sets: 10, reps: '$long each side')],
    );

FakeMembershipService membership() =>
    FakeMembershipService(membership: const Membership(isMember: true, planName: long));

Map<String, Widget Function()> screens() => {
      'sign in': () => SignInScreen(authService: auth()),
      'sign up': () => SignUpScreen(authService: auth()),
      'forgot password': () => ForgotPasswordScreen(authService: auth()),
      'consent': () => ConsentScreen(authService: auth(), status: const ConsentStatus(currentVersion: 'draft-1', myVersion: null, needsConsent: true)),
      'member code': () => MemberCodeScreen(
            checkInService: FakeCheckInService(),
            authService: auth(),
            membershipService: membership(),
          ),
      'desk': () => StaffCheckInScreen(
            checkInService: FakeCheckInService(locations: const [branch]),
            locations: const [branch],
          ),
      'gyms': () => GymsScreen(gymService: FakeGymService(gyms: const [gym])),
      'home': () => HomeScreen(
            authService: auth(),
            gymService: FakeGymService(gyms: const [gym]),
            checkInService: FakeCheckInService(locations: const [branch]),
            membershipService: membership(),
            workoutService: workouts(),
          ),
      'membership': () => MembershipScreen(membershipService: membership()),
      'change email': () => ChangeEmailScreen(authService: auth(), currentEmail: email),
      'my data': () => MyDataScreen(authService: auth()),
      'profile': () => ProfileScreen(authService: auth(), membershipService: membership()),
      'report': () => ReportRecordScreen(
            authService: auth(),
            kind: 'visit',
            recordId: 'r1',
            title: long,
            detail: long,
          ),
      'workouts': () => WorkoutsScreen(workoutService: workouts()),
      'workout': () => WorkoutDetailScreen(workoutService: workouts(), workout: workout),
      'program': () => ProgramScreen(workoutService: workouts(), program: program),
      'history': () => HistoryScreen(workoutService: workouts()),
    };

void main() {
  for (final MapEntry(key: name, value: build) in screens().entries) {
    testWidgets('$name fits a small phone with large text', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(MaterialApp(theme: appTheme(), home: build()));
      // Not pumpAndSettle: the check-in code counts down for a minute.
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      // Lists build lower rows only when they are scrolled to.
      for (var i = 0; i < 12 && find.byType(Scrollable).evaluate().isNotEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400),
            warnIfMissed: false);
        await tester.pump(const Duration(milliseconds: 200));
      }
      // Stops any countdown before the test ends.
      await tester.pumpWidget(const SizedBox());
    });
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/gyms/gyms_screen.dart';
import 'package:gym_mobile/main.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const marina = Gym(name: 'Sample Marina', emirate: 'Dubai', address: '1 Example Street');

const member = Membership(isMember: true, planName: 'Monthly');

/// The check-in screen is opened from another screen, so Done can return there.
Future<void> openCode(
  WidgetTester tester, {
  FakeAuthService? auth,
  FakeMembershipService? membership,
}) async {
  await tester.pumpWidget(MaterialApp(
    theme: appTheme(),
    home: Builder(
      builder: (context) => TextButton(
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => MemberCodeScreen(
              checkInService: FakeCheckInService(),
              authService: auth ?? FakeAuthService(profile: {'full_name': 'Sara'}),
              membershipService: membership ?? FakeMembershipService(membership: member),
            ),
          ),
        ),
        child: const Text('open'),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

/// A small phone with the text size turned up.
void smallPhone(WidgetTester tester) {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

void main() {
  testWidgets('the app uses its name and font', (tester) async {
    await tester.pumpWidget(GymApp(
      authService: FakeAuthService(),
      gymService: FakeGymService(),
      checkInService: FakeCheckInService(),
      membershipService: FakeMembershipService(),
      workoutService: FakeWorkoutService(),
      authChanges: const Stream<bool>.empty(),
      initiallySignedIn: false,
    ));

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, appName);
    expect(app.theme!.textTheme.bodyMedium!.fontFamily, 'Barlow');
  });

  testWidgets('the pass shows the member and plan', (tester) async {
    await openCode(tester);

    expect(find.text('Show this at the desk'), findsOneWidget);
    expect(find.text('Sara'), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('ABCD EFG1'), findsOneWidget);
    expect(find.byType(PrettyQrView), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
  });

  testWidgets('the code still shows when name and plan cannot load', (tester) async {
    await openCode(
      tester,
      auth: FakeAuthService(profileError: Exception('boom')),
      membership: FakeMembershipService(error: Exception('boom')),
    );

    expect(find.text('ABCD EFG1'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);
  });

  testWidgets('Done goes back', (tester) async {
    await openCode(tester);

    await tester.ensureVisible(find.text('Done'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text('open'), findsOneWidget);
    expect(find.text('ABCD EFG1'), findsNothing);
  });

  testWidgets('the pass fits a small phone with large text', (tester) async {
    smallPhone(tester);
    await openCode(
      tester,
      auth: FakeAuthService(profile: {'full_name': 'A Member With A Rather Long Name'}),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('ABCD EFG1'), findsOneWidget);
  });

  testWidgets('the gym list shows a count and an initial', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: GymsScreen(gymService: FakeGymService(gyms: [marina])),
    ));
    await tester.pumpAndSettle();

    expect(find.text('One pass, seven Emirates'), findsOneWidget);
    expect(find.text('1 gym'), findsOneWidget);
    expect(find.text('S'), findsOneWidget);
  });

  testWidgets('the gym list fits a small phone with large text', (tester) async {
    smallPhone(tester);
    await tester.pumpWidget(MaterialApp(
      theme: appTheme(),
      home: GymsScreen(
        gymService: FakeGymService(gyms: const [
          Gym(
            name: 'A Gym With A Very Long Name Indeed',
            emirate: 'Ras Al Khaimah',
            address: 'A very long street address in a very long district',
          ),
        ]),
      ),
    ));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });
}

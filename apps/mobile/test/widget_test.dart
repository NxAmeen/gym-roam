import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/main.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

void main() {
  testWidgets('shows the sign-in screen when signed out', (tester) async {
    final controller = StreamController<bool>();
    addTearDown(controller.close);

    await tester.pumpWidget(GymApp(
      authService: FakeAuthService(),
      gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
      checkInService: FakeCheckInService(),
      authChanges: controller.stream,
      initiallySignedIn: false,
    ));

    expect(find.text('Sign in'), findsWidgets);
    expect(find.text('Home'), findsNothing);
  });

  testWidgets('switches to the home screen after sign-in', (tester) async {
    final controller = StreamController<bool>();
    addTearDown(controller.close);

    await tester.pumpWidget(GymApp(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
      checkInService: FakeCheckInService(),
      authChanges: controller.stream,
      initiallySignedIn: false,
    ));

    controller.add(true);
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Hi Member A'), findsOneWidget);
  });

  testWidgets('starts on the home screen when already signed in', (tester) async {
    final controller = StreamController<bool>();
    addTearDown(controller.close);

    await tester.pumpWidget(GymApp(
      authService: FakeAuthService(profile: null),
      gymService: FakeGymService(), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
      checkInService: FakeCheckInService(),
      authChanges: controller.stream,
      initiallySignedIn: true,
    ));
    await tester.pumpAndSettle();

    expect(find.text('Home'), findsOneWidget);
    expect(find.text('No profile yet.'), findsOneWidget);
  });

  testWidgets('closes an open screen when the sign-in ends', (tester) async {
    final controller = StreamController<bool>();
    addTearDown(controller.close);
    await tester.pumpWidget(GymApp(
      authService: FakeAuthService(profile: {'full_name': 'Member A'}),
      gymService: FakeGymService(),
      membershipService: FakeMembershipService(),
      workoutService: FakeWorkoutService(),
      checkInService: FakeCheckInService(),
      authChanges: controller.stream,
      initiallySignedIn: true,
    ));
    await tester.pumpAndSettle();
    unawaited(tester
        .state<NavigatorState>(find.byType(Navigator))
        .push(MaterialPageRoute<void>(builder: (_) => const Text('Private details'))));
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsOneWidget);

    // Signing in again on the same account must not close anything.
    controller.add(true);
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsOneWidget);

    controller.add(false);
    await tester.pumpAndSettle();
    expect(find.text('Private details'), findsNothing);
    expect(find.text('Sign in'), findsWidgets);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/gyms/gyms_screen.dart';
import 'package:gym_mobile/home/home_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

const marina = Gym(name: 'Sample Marina', emirate: 'Dubai', address: '1 Example Street');
const corniche = Gym(name: 'Sample Corniche', emirate: 'Abu Dhabi', address: '2 Example Street');

Future<void> pumpGyms(WidgetTester tester, FakeGymService service) async {
  await tester.pumpWidget(MaterialApp(home: GymsScreen(gymService: service)));
  await tester.pumpAndSettle();
}

Future<void> chooseEmirate(WidgetTester tester, String choice) async {
  await tester.tap(find.byType(DropdownButtonFormField<String>));
  await tester.pumpAndSettle();
  await tester.tap(find.text(choice).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists gyms with their address and Emirate', (tester) async {
    await pumpGyms(tester, FakeGymService(gyms: [marina, corniche]));

    expect(find.text('Sample Marina'), findsOneWidget);
    expect(find.text('1 Example Street, Dubai'), findsOneWidget);
    expect(find.text('Sample Corniche'), findsOneWidget);
  });

  testWidgets('filters by Emirate, and can show all again', (tester) async {
    final service = FakeGymService(gyms: [marina, corniche]);
    await pumpGyms(tester, service);

    await chooseEmirate(tester, 'Dubai');
    expect(service.lastEmirate, 'Dubai');
    expect(find.text('Sample Marina'), findsOneWidget);
    expect(find.text('Sample Corniche'), findsNothing);

    await chooseEmirate(tester, 'All Emirates');
    expect(service.lastEmirate, isNull);
    expect(find.text('Sample Corniche'), findsOneWidget);
  });

  testWidgets('says so when there are no gyms', (tester) async {
    await pumpGyms(tester, FakeGymService(gyms: []));

    expect(find.text('No gyms here yet.'), findsOneWidget);
  });

  testWidgets('shows a generic error and can retry', (tester) async {
    final service = FakeGymService(gyms: [marina], error: Exception('boom'));
    await pumpGyms(tester, service);

    expect(find.text('Could not load gyms.'), findsOneWidget);
    expect(find.textContaining('boom'), findsNothing);

    service.error = null;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Sample Marina'), findsOneWidget);
  });

  testWidgets('home screen opens the gym list', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        authService: FakeAuthService(profile: {'full_name': 'Member A'}),
        gymService: FakeGymService(gyms: [marina]), membershipService: FakeMembershipService(), workoutService: FakeWorkoutService(),
        checkInService: FakeCheckInService(),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Find gyms'));
    await tester.pumpAndSettle();

    expect(find.text('Sample Marina'), findsOneWidget);
  });
}

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/profile/my_data_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

final Map<String, dynamic> copy = {
  'generated_at': '2026-12-11T08:00:00Z',
  'profile': {
    'full_name': 'Member A',
    'email': 'a@example.test',
    'emirate_of_residence': 'Dubai',
    'consent_version': 'test-1',
    'consented_at': '2026-01-01T08:00:00Z',
    'created_at': '2026-01-01T08:00:00Z',
    'deletion_requested_at': null,
  },
  'memberships': [
    {
      'plan': 'Monthly',
      'status': 'active',
      'period_start': '2026-01-01T08:00:00Z',
      'period_end': '2026-02-01T08:00:00Z',
      'price_aed': 300.00,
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
  'workouts': <dynamic>[],
};

Future<void> pumpMyData(WidgetTester tester, FakeAuthService service) async {
  // Tall enough that the whole list is built.
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: MyDataScreen(authService: service)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the profile, memberships and visits', (tester) async {
    await pumpMyData(tester, FakeAuthService(data: copy));

    expect(find.text('Name: Member A'), findsOneWidget);
    expect(find.text('Email: a@example.test'), findsOneWidget);
    expect(find.text('Deletion asked for: No'), findsOneWidget);
    // No phone number is held, so none is listed.
    expect(find.textContaining('Phone'), findsNothing);
    expect(find.text('Monthly, AED 300.00'), findsOneWidget);
    expect(find.text('Marina Test, Dubai'), findsOneWidget);
    expect(find.textContaining('Short code'), findsOneWidget);
  });

  testWidgets('says when a section is empty', (tester) async {
    await pumpMyData(tester, FakeAuthService(data: copy));

    expect(find.text('Workouts (0)'), findsOneWidget);
    expect(find.text('None yet.'), findsOneWidget);
  });

  testWidgets('copies everything as text that can be read back', (tester) async {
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
    await pumpMyData(tester, FakeAuthService(data: copy));

    await tester.tap(find.text('Copy all'));
    await tester.pump();

    expect(jsonDecode(clipboard!), copy);
    expect(find.text('Copied.'), findsOneWidget);
  });

  testWidgets('warns that the clipboard can be read by other apps', (tester) async {
    await pumpMyData(tester, FakeAuthService(data: copy));

    expect(find.textContaining('Other apps may be able to read'), findsOneWidget);
  });

  testWidgets('shows a message without the raw error, and can retry', (tester) async {
    final service = FakeAuthService(dataError: Exception('permission denied'));
    await pumpMyData(tester, service);

    expect(find.text('Could not load your data.'), findsOneWidget);
    expect(find.textContaining('permission denied'), findsNothing);
    expect(find.text('Copy all'), findsNothing);

    service.dataError = null;
    service.data = copy;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(find.text('Name: Member A'), findsOneWidget);
  });
}

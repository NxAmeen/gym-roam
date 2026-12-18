// Members report a visit or membership they think is wrong, from My data, and
// read the administrator's answer there.
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/profile/my_data_screen.dart';
import 'package:gym_mobile/profile/report_record_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

Map<String, dynamic> copy() => {
      'generated_at': '2026-12-11T08:00:00Z',
      'profile': {'full_name': 'Member A', 'created_at': '2026-01-01T08:00:00Z'},
      'memberships': [
        {
          'id': 'm1',
          'plan': 'Monthly',
          'status': 'active',
          'period_start': '2026-01-01T08:00:00Z',
          'period_end': '2026-02-01T08:00:00Z',
          'price_aed': 300.00,
        },
      ],
      'visits': [
        {
          'id': 'v1',
          'gym': 'Marina Test',
          'emirate': 'Dubai',
          'checked_in_at': '2026-01-05T08:00:00Z',
          'method': 'qr',
        },
      ],
      'workouts': <dynamic>[],
    };

Future<void> pumpMyData(WidgetTester tester, FakeAuthService service) async {
  tester.view.physicalSize = const Size(800, 3000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: MyDataScreen(authService: service)));
  await tester.pumpAndSettle();
}

Finder reportButton(String recordText) => find.descendant(
      of: find.widgetWithText(ListTile, recordText),
      matching: find.widgetWithText(TextButton, 'Report a problem'),
    );

Future<void> openVisitReport(WidgetTester tester) async {
  await tester.tap(reportButton('Marina Test, Dubai'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('each visit and membership can be reported', (tester) async {
    await pumpMyData(tester, FakeAuthService(data: copy()));

    expect(reportButton('Marina Test, Dubai'), findsOneWidget);
    expect(reportButton('Monthly, AED 300.00'), findsOneWidget);
    expect(find.text('Your reports (0)'), findsOneWidget);
  });

  testWidgets('a member sends a report and sees it waiting', (tester) async {
    final service = FakeAuthService(data: copy());
    await pumpMyData(tester, service);
    await openVisitReport(tester);

    expect(find.byType(ReportRecordScreen), findsOneWidget);
    expect(find.text('Marina Test, Dubai'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'What is wrong?'), '  I was not there.  ');
    await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
    await tester.pumpAndSettle();

    expect(service.reportCalls, 1);
    expect(service.lastReportKind, 'visit');
    expect(service.lastReportRecord, 'v1');
    expect(service.lastReportNote, 'I was not there.');
    expect(find.byType(ReportRecordScreen), findsNothing);
    expect(find.text('Report sent. The reply will show here.'), findsOneWidget);
    expect(find.text('Your reports (1)'), findsOneWidget);
    expect(find.text('Waiting for a reply'), findsOneWidget);
    // An open report cannot be sent twice.
    expect(reportButton('Marina Test, Dubai'), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Marina Test, Dubai').first,
        matching: find.text('Reported'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('a membership report names the membership', (tester) async {
    final service = FakeAuthService(data: copy());
    await pumpMyData(tester, service);
    await tester.tap(reportButton('Monthly, AED 300.00'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextField, 'What is wrong?'), 'Wrong price.');
    await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
    await tester.pumpAndSettle();

    expect(service.lastReportKind, 'membership');
    expect(service.lastReportRecord, 'm1');
  });

  testWidgets('an empty note is not sent', (tester) async {
    final service = FakeAuthService(data: copy());
    await pumpMyData(tester, service);
    await openVisitReport(tester);

    await tester.enterText(find.widgetWithText(TextField, 'What is wrong?'), '   ');
    await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
    await tester.pumpAndSettle();

    expect(service.reportCalls, 0);
    expect(find.text('Write what is wrong.'), findsOneWidget);
  });

  for (final (problem, message) in [
    (ReportProblem.alreadyReported, 'You already reported this. The reply will show in My data.'),
    (ReportProblem.tooManyOpen, 'You have 5 reports waiting. Send more once one is answered.'),
    (ReportProblem.failed, 'Could not send your report. Try again.'),
  ]) {
    testWidgets('says why a report was refused: ${problem.name}', (tester) async {
      final service = FakeAuthService(data: copy())..reportError = ReportException(problem);
      await pumpMyData(tester, service);
      await openVisitReport(tester);

      await tester.enterText(find.widgetWithText(TextField, 'What is wrong?'), 'Wrong.');
      await tester.tap(find.widgetWithText(FilledButton, 'Send report'));
      await tester.pumpAndSettle();

      expect(find.text(message), findsOneWidget);
      expect(find.byType(ReportRecordScreen), findsOneWidget);
    });
  }

  testWidgets('shows the answer to a report', (tester) async {
    final service = FakeAuthService(data: copy())
      ..reports = [
        {
          'id': 'r1',
          'kind': 'visit',
          'record_id': 'v1',
          'note': 'I was not there.',
          'status': 'not_a_mistake',
          'reply': 'The desk scanned your code at 12:00.',
          'created_at': '2026-12-10T08:00:00Z',
          'resolved_at': '2026-12-11T08:00:00Z',
        },
      ];
    await pumpMyData(tester, service);

    expect(find.text('Your reports (1)'), findsOneWidget);
    expect(find.text('Not a mistake: The desk scanned your code at 12:00.'), findsOneWidget);
    expect(find.text('You wrote: I was not there.'), findsOneWidget);
    // Answered, so the visit can be reported again.
    expect(reportButton('Marina Test, Dubai'), findsOneWidget);
  });

  testWidgets('the data still shows when reports cannot load', (tester) async {
    final service = FakeAuthService(data: copy())..reportsError = Exception('offline');
    await pumpMyData(tester, service);

    expect(find.text('Marina Test, Dubai'), findsWidgets);
    expect(find.text('Could not load your reports.'), findsOneWidget);
  });

  testWidgets('records without an id show no report button', (tester) async {
    final data = copy();
    ((data['visits'] as List<dynamic>).first as Map<String, dynamic>).remove('id');
    await pumpMyData(tester, FakeAuthService(data: data));

    expect(reportButton('Marina Test, Dubai'), findsNothing);
  });
}

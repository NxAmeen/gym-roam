import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/checkin/member_code_screen.dart';
import 'package:gym_mobile/checkin/staff_checkin_screen.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pretty_qr_code/pretty_qr_code.dart';

import 'fake_checkin.dart';
import 'fakes.dart';

Widget codeScreen() => MaterialApp(
      home: MemberCodeScreen(
        checkInService: FakeCheckInService(),
        authService: FakeAuthService(),
        membershipService: FakeMembershipService(),
      ),
    );

const marina = StaffLocation(id: 'loc-1', name: 'Sample Marina');

/// Stands in for the camera: returns [scanned] without opening anything.
Future<void> pumpStaff(
  WidgetTester tester,
  FakeCheckInService service, {
  String? scanned,
}) async {
  await tester.pumpWidget(MaterialApp(
    home: StaffCheckInScreen(
      checkInService: service,
      locations: const [marina],
      scanCode: (_) async => scanned,
    ),
  ));
}

Future<void> tapScan(WidgetTester tester) async {
  await tester.tap(find.text('Scan QR'));
  await tester.pumpAndSettle();
}

void main() {
  group('member QR', () {
    testWidgets('carries the same code, and follows it when replaced', (tester) async {
      await tester.pumpWidget(codeScreen());
      await tester.pump();

      expect(find.byType(PrettyQrView), findsOneWidget);
      expect(find.byKey(const ValueKey('qr-ABCDEFG1')), findsOneWidget);

      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      await tester.pump();

      expect(find.byKey(const ValueKey('qr-ABCDEFG2')), findsOneWidget);
    });

    testWidgets('is not shown once the code has expired', (tester) async {
      await tester.pumpWidget(codeScreen());
      await tester.pump();

      for (var i = 0; i < 60 * 7; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(find.text('Code expired'), findsOneWidget);
      expect(find.byType(PrettyQrView), findsNothing);
    });
  });

  group('staff scanning', () {
    testWidgets('a scanned code is checked at once and recorded as qr', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service, scanned: 'ABCDEFGH');

      await tapScan(tester);

      expect(service.lastCode, 'ABCDEFGH');
      expect(service.lastMethod, VerificationMethod.qr);
      expect(find.text('Admitted: Member M'), findsOneWidget);
    });

    testWidgets('a typed code is recorded as short code', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service);

      await tester.enterText(find.widgetWithText(TextField, 'Member code'), 'ABCDEFGH');
      await tester.tap(find.widgetWithText(FilledButton, 'Check in'));
      await tester.pumpAndSettle();

      expect(service.lastMethod, VerificationMethod.shortCode);
    });

    testWidgets('closing the camera without a scan does nothing', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service);

      await tapScan(tester);

      expect(service.redeemCalls, 0);
    });

    testWidgets('some other QR code is not sent to the server', (tester) async {
      final service = FakeCheckInService();
      await pumpStaff(tester, service, scanned: 'https://example.test/menu');

      await tapScan(tester);

      expect(service.redeemCalls, 0);
      expect(find.text('That is not a check-in code.'), findsOneWidget);
    });
  });
}

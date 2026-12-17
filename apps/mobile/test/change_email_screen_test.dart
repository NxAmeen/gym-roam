import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/profile/change_email_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

Future<void> pumpChangeEmail(WidgetTester tester, FakeAuthService service) async {
  await tester.pumpWidget(MaterialApp(
    home: ChangeEmailScreen(authService: service, currentEmail: 'old@example.test'),
  ));
  await tester.pumpAndSettle();
}

Finder get newEmailField => find.widgetWithText(TextFormField, 'New email');
Finder get passwordField => find.widgetWithText(TextFormField, 'Current password');
Finder get sendButton => find.widgetWithText(FilledButton, 'Send confirmation link');

Future<void> fillAndSend(WidgetTester tester, String email, String password) async {
  await tester.enterText(newEmailField, email);
  await tester.enterText(passwordField, password);
  await tester.tap(sendButton);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('shows the current email', (tester) async {
    await pumpChangeEmail(tester, FakeAuthService());
    expect(find.textContaining('old@example.test'), findsOneWidget);
  });

  testWidgets('sends the trimmed new email with the password', (tester) async {
    final service = FakeAuthService();
    await pumpChangeEmail(tester, service);

    await fillAndSend(tester, '  new@example.test ', 'my-password');

    expect(service.changeEmailCalls, 1);
    expect(service.lastNewEmail, 'new@example.test');
    expect(service.lastCurrentPassword, 'my-password');
    expect(
      find.text('Check new@example.test and tap the link to confirm. '
          'Your email stays the same until then.'),
      findsOneWidget,
    );
  });

  testWidgets('hides the password field', (tester) async {
    await pumpChangeEmail(tester, FakeAuthService());
    final field = tester.widget<TextField>(
      find.descendant(of: passwordField, matching: find.byType(TextField)),
    );
    expect(field.obscureText, isTrue);
  });

  final refused = {
    'not-an-email': 'Enter a valid email address.',
    'OLD@example.test': 'That is already your email.',
  };
  for (final entry in refused.entries) {
    testWidgets('refuses "${entry.key}" without asking the server', (tester) async {
      final service = FakeAuthService();
      await pumpChangeEmail(tester, service);

      await fillAndSend(tester, entry.key, 'my-password');

      expect(service.changeEmailCalls, 0);
      expect(find.text(entry.value), findsOneWidget);
    });
  }

  testWidgets('asks for the password before sending', (tester) async {
    final service = FakeAuthService();
    await pumpChangeEmail(tester, service);

    await fillAndSend(tester, 'new@example.test', '');

    expect(service.changeEmailCalls, 0);
    expect(find.text('Enter your current password.'), findsOneWidget);
  });

  final problems = {
    ChangeEmailProblem.wrongPassword: 'That password is not right.',
    ChangeEmailProblem.emailTaken: 'That email is used by another account.',
    ChangeEmailProblem.invalidEmail: 'Enter a valid email address.',
    ChangeEmailProblem.failed: 'Could not send the link. Try again.',
  };
  for (final entry in problems.entries) {
    testWidgets('explains ${entry.key.name}', (tester) async {
      final service = FakeAuthService(changeEmailError: ChangeEmailException(entry.key));
      await pumpChangeEmail(tester, service);

      await fillAndSend(tester, 'new@example.test', 'my-password');

      expect(find.text(entry.value), findsOneWidget);
      expect(sendButton, findsOneWidget);
    });
  }

  testWidgets('treats an unexpected error as a general failure', (tester) async {
    final service = FakeAuthService(changeEmailError: Exception('offline'));
    await pumpChangeEmail(tester, service);

    await fillAndSend(tester, 'new@example.test', 'my-password');

    expect(find.text('Could not send the link. Try again.'), findsOneWidget);
  });
}

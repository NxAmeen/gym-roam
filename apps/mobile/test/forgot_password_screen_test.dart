import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/auth/forgot_password_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

Future<void> pumpForgot(WidgetTester tester, FakeAuthService service, {String? email}) async {
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => ForgotPasswordScreen(authService: service, initialEmail: email),
          )),
          child: const Text('open'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

Finder field(String label) => find.widgetWithText(TextFormField, label);
Finder button(String label) => find.widgetWithText(FilledButton, label);

Future<void> sendCode(WidgetTester tester, String email) async {
  await tester.enterText(field('Email'), email);
  await tester.tap(button('Send code'));
  await tester.pumpAndSettle();
}

Future<void> setPassword(WidgetTester tester,
    {String code = '123456', String password = 'new-password', String? again}) async {
  if (tester.any(field('Code'))) await tester.enterText(field('Code'), code);
  await tester.enterText(field('New password'), password);
  await tester.enterText(field('New password again'), again ?? password);
  await tester.tap(button('Set new password'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('starts with the email typed on sign-in', (tester) async {
    await pumpForgot(tester, FakeAuthService(), email: 'member@example.test');
    expect(find.text('member@example.test'), findsOneWidget);
  });

  testWidgets('sends a code to the trimmed email without saying if it exists', (tester) async {
    final service = FakeAuthService();
    await pumpForgot(tester, service);

    await sendCode(tester, '  member@example.test ');

    expect(service.resetCodeRequests, 1);
    expect(service.lastResetEmail, 'member@example.test');
    expect(
      find.text('If an account uses member@example.test, we sent it a 6-digit code.'),
      findsOneWidget,
    );
  });

  testWidgets('refuses an email without @', (tester) async {
    final service = FakeAuthService();
    await pumpForgot(tester, service);

    await sendCode(tester, 'not-an-email');

    expect(service.resetCodeRequests, 0);
    expect(find.text('Enter a valid email'), findsOneWidget);
  });

  testWidgets('checks the code, sets the password and closes', (tester) async {
    final service = FakeAuthService();
    await pumpForgot(tester, service);
    await sendCode(tester, 'member@example.test');

    await setPassword(tester, code: ' 123456 ');

    expect(service.lastResetCode, '123456');
    expect(service.lastNewPassword, 'new-password');
    expect(service.newPasswordCalls, 1);
    expect(find.byType(ForgotPasswordScreen), findsNothing);
  });

  final refused = {
    'a short code': (code: '123', password: 'new-password', again: 'new-password',
        message: 'Enter the 6-digit code from the email.'),
    'a short password': (code: '123456', password: 'short', again: 'short',
        message: 'Use at least 8 characters.'),
    'passwords that differ': (code: '123456', password: 'new-password', again: 'other-password',
        message: 'The two passwords do not match.'),
  };
  for (final entry in refused.entries) {
    testWidgets('refuses ${entry.key} without asking the server', (tester) async {
      final service = FakeAuthService();
      await pumpForgot(tester, service);
      await sendCode(tester, 'member@example.test');

      final c = entry.value;
      await setPassword(tester, code: c.code, password: c.password, again: c.again);

      expect(service.resetCodeChecks, 0);
      expect(find.text(c.message), findsOneWidget);
    });
  }

  final problems = {
    PasswordResetProblem.badCode: 'That code is wrong or has expired. Ask for a new one.',
    PasswordResetProblem.tooManyRequests: 'Too many tries. Wait a minute, then try again.',
    PasswordResetProblem.failed: 'Something went wrong. Try again.',
  };
  for (final entry in problems.entries) {
    testWidgets('explains a code refused as ${entry.key.name}', (tester) async {
      final service = FakeAuthService(resetCodeError: PasswordResetException(entry.key));
      await pumpForgot(tester, service);
      await sendCode(tester, 'member@example.test');

      await setPassword(tester);

      expect(find.text(entry.value), findsOneWidget);
      expect(service.newPasswordCalls, 0);
    });
  }

  testWidgets('explains when sending the code fails', (tester) async {
    final service = FakeAuthService(
      sendResetCodeError: const PasswordResetException(PasswordResetProblem.tooManyRequests),
    );
    await pumpForgot(tester, service);

    await sendCode(tester, 'member@example.test');

    expect(find.text('Too many tries. Wait a minute, then try again.'), findsOneWidget);
    expect(field('Code'), findsNothing);
  });

  final passwordProblems = {
    PasswordResetProblem.weakPassword: 'Choose a stronger password.',
    PasswordResetProblem.samePassword: 'Choose a password different from your old one.',
  };
  for (final entry in passwordProblems.entries) {
    testWidgets('retries only the password after ${entry.key.name}', (tester) async {
      final service = FakeAuthService(newPasswordErrors: [PasswordResetException(entry.key)]);
      await pumpForgot(tester, service);
      await sendCode(tester, 'member@example.test');

      await setPassword(tester);
      expect(find.text(entry.value), findsOneWidget);
      expect(field('Code'), findsNothing);

      await setPassword(tester, password: 'another-password');

      expect(service.resetCodeChecks, 1);
      expect(service.newPasswordCalls, 2);
      expect(service.lastNewPassword, 'another-password');
      expect(find.byType(ForgotPasswordScreen), findsNothing);
    });
  }

  testWidgets('can ask for a new code', (tester) async {
    final service = FakeAuthService();
    await pumpForgot(tester, service);
    await sendCode(tester, 'member@example.test');

    await tester.tap(find.widgetWithText(TextButton, 'Send a new code'));
    await tester.pumpAndSettle();

    expect(service.resetCodeRequests, 2);
  });

  testWidgets('hides both password fields', (tester) async {
    await pumpForgot(tester, FakeAuthService());
    await sendCode(tester, 'member@example.test');

    for (final label in ['New password', 'New password again']) {
      final input = tester.widget<TextField>(
        find.descendant(of: field(label), matching: find.byType(TextField)),
      );
      expect(input.obscureText, isTrue, reason: label);
    }
  });
}

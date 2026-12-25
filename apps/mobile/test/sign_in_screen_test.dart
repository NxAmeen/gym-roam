import 'package:gym_mobile/auth/auth_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/forgot_password_screen.dart';
import 'package:gym_mobile/auth/sign_in_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

Future<void> pumpScreen(WidgetTester tester, FakeAuthService service) {
  return tester.pumpWidget(MaterialApp(home: SignInScreen(authService: service)));
}

void main() {
  testWidgets('empty form shows validation errors and does not sign in', (tester) async {
    final service = FakeAuthService();
    await pumpScreen(tester, service);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Enter your password'), findsOneWidget);
    expect(service.signInCalls, 0);
  });

  testWidgets('email without @ is rejected', (tester) async {
    final service = FakeAuthService();
    await pumpScreen(tester, service);

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'not-an-email');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();

    expect(find.text('Enter a valid email'), findsOneWidget);
    expect(service.signInCalls, 0);
  });

  testWidgets('valid form calls signIn with trimmed email and the password', (tester) async {
    final service = FakeAuthService();
    await pumpScreen(tester, service);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'), '  member@example.test  ');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(service.signInCalls, 1);
    expect(service.lastEmail, 'member@example.test');
    expect(service.lastPassword, 'secret');
  });

  testWidgets('failed sign-in shows a generic message', (tester) async {
    final service = FakeAuthService(signInError: Exception('invalid login'));
    await pumpScreen(tester, service);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Email'), 'member@example.test');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'wrong');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('Sign-in failed. Check your email and password.'), findsOneWidget);
    // The raw error must not leak to the screen.
    expect(find.textContaining('invalid login'), findsNothing);
  });

  testWidgets('Forgot password? opens the reset with the typed email', (tester) async {
    await pumpScreen(tester, FakeAuthService());

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), ' member@example.test ');
    await tester.tap(find.widgetWithText(TextButton, 'Forgot password?'));
    await tester.pumpAndSettle();

    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    expect(find.text('member@example.test'), findsOneWidget);
  });

  testWidgets('says when there is no connection, not that the password is wrong', (tester) async {
    await pumpScreen(tester, FakeAuthService(signInError: AuthOffline()));

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), 'a@example.test');
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'secret');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pumpAndSettle();

    expect(find.text('No connection. Try again.'), findsOneWidget);
    expect(find.textContaining('Check your email and password'), findsNothing);
  });

  testWidgets('every button stays in reach on a small phone with large text', (tester) async {
    tester.view
      ..physicalSize = const Size(320, 480)
      ..devicePixelRatio = 1
      // The space the keyboard takes.
      ..viewInsets = const FakeViewPadding(bottom: 220);
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, FakeAuthService());
    // An overflow would fail the test by itself.
    await tester.ensureVisible(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(find.byType(ForgotPasswordScreen), findsOneWidget);
  });
}

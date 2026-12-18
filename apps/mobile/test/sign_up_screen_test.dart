import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/auth/sign_in_screen.dart';
import 'package:gym_mobile/auth/sign_up_screen.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

/// Opens the sign-up screen the way a person does, from the sign-in screen.
Future<void> openSignUp(WidgetTester tester, FakeAuthService service) async {
  await tester.pumpWidget(MaterialApp(home: SignInScreen(authService: service)));
  await tester.tap(find.widgetWithText(TextButton, 'Create account'));
  await tester.pumpAndSettle();
}

Future<void> enter(WidgetTester tester, String label, String text) async {
  final field = find.widgetWithText(TextFormField, label);
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> tickConsent(WidgetTester tester) =>
    tapVisible(tester, find.byType(Checkbox));

Future<void> submit(WidgetTester tester) =>
    tapVisible(tester, find.widgetWithText(FilledButton, 'Create account'));

void main() {
  testWidgets('sign-in screen opens the sign-up screen', (tester) async {
    await openSignUp(tester, FakeAuthService());

    expect(find.byType(SignUpScreen), findsOneWidget);
    expect(find.textContaining('DRAFT'), findsOneWidget);
  });

  testWidgets('empty form shows errors and creates nothing', (tester) async {
    final service = FakeAuthService();
    await openSignUp(tester, service);

    await submit(tester);

    expect(find.text('Enter your email'), findsOneWidget);
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(find.text('Tick the box to continue'), findsOneWidget);
    expect(service.signUpCalls, 0);
  });

  testWidgets('a 7 character password is rejected', (tester) async {
    final service = FakeAuthService();
    await openSignUp(tester, service);

    await enter(tester, 'Email', 'new@example.test');
    await enter(tester, 'Password', 'abcdefg');
    await tickConsent(tester);
    await submit(tester);

    expect(find.text('Use at least 8 characters'), findsOneWidget);
    expect(service.signUpCalls, 0);
  });

  testWidgets('an unticked box blocks sign-up', (tester) async {
    final service = FakeAuthService();
    await openSignUp(tester, service);

    await enter(tester, 'Email', 'new@example.test');
    await enter(tester, 'Password', 'abcdefgh');
    await submit(tester);

    expect(find.text('Tick the box to continue'), findsOneWidget);
    expect(service.signUpCalls, 0);
  });

  testWidgets('name and Emirate are optional', (tester) async {
    final service = FakeAuthService();
    await openSignUp(tester, service);

    await enter(tester, 'Email', '  new@example.test  ');
    await enter(tester, 'Password', 'abcdefgh');
    await tickConsent(tester);
    await submit(tester);

    expect(service.signUpCalls, 1);
    expect(service.lastEmail, 'new@example.test');
    expect(service.lastPassword, 'abcdefgh');
    expect(service.lastFullName, isNull);
    expect(service.lastEmirate, isNull);
    expect(service.lastConsentVersion, 'draft-1');
  });

  testWidgets('name and Emirate are sent, and the screen closes', (tester) async {
    final service = FakeAuthService();
    await openSignUp(tester, service);

    await enter(tester, 'Email', 'new@example.test');
    await enter(tester, 'Password', 'abcdefgh');
    await enter(tester, 'Name (optional)', '  Test Member  ');
    await tapVisible(tester, find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('Dubai').last);
    await tester.pumpAndSettle();
    await tickConsent(tester);
    await submit(tester);

    expect(service.lastFullName, 'Test Member');
    expect(service.lastEmirate, 'Dubai');
    // It must close, so the home screen underneath can be seen.
    expect(find.byType(SignUpScreen), findsNothing);
  });

  testWidgets('when the server wants an email confirmation, says to check the email',
      (tester) async {
    final service = FakeAuthService(signUpSignsIn: false);
    await openSignUp(tester, service);

    await enter(tester, 'Email', 'new@example.test');
    await enter(tester, 'Password', 'abcdefgh');
    await tickConsent(tester);
    await submit(tester);

    // Nobody is signed in, so the screen stays and tells them what to do.
    expect(find.byType(SignUpScreen), findsOneWidget);
    expect(
      find.text('Check your email to confirm your account, then sign in.'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Create account'), findsNothing);

    await tapVisible(tester, find.widgetWithText(FilledButton, 'Back to sign in'));
    expect(find.byType(SignUpScreen), findsNothing);
    expect(find.byType(SignInScreen), findsOneWidget);
  });

  testWidgets('a failed sign-up shows a generic message and stays', (tester) async {
    final service = FakeAuthService(signUpError: Exception('user already registered'));
    await openSignUp(tester, service);

    await enter(tester, 'Email', 'new@example.test');
    await enter(tester, 'Password', 'abcdefgh');
    await tickConsent(tester);
    await submit(tester);

    expect(
      find.text('Could not create the account. Check your details, or try signing in.'),
      findsOneWidget,
    );
    expect(find.textContaining('already registered'), findsNothing);
    expect(find.byType(SignUpScreen), findsOneWidget);
  });
}

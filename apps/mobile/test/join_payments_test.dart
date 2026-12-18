import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/link_opener.dart';
import 'package:gym_mobile/membership/membership_screen.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

/// Records the links the screen asks to open, instead of opening a browser.
class FakeLinkOpener implements LinkOpener {
  FakeLinkOpener({this.opens = true});

  final bool opens;
  final List<Uri> opened = [];

  @override
  Future<bool> open(Uri link) async {
    opened.add(link);
    return opens;
  }
}

Future<void> pumpMembership(
  WidgetTester tester,
  FakeMembershipService service, [
  FakeLinkOpener? opener,
]) async {
  await tester.pumpWidget(MaterialApp(
    home: MembershipScreen(
      membershipService: service,
      linkOpener: opener ?? FakeLinkOpener(),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapVisible(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const offer = Membership(
  isMember: false,
  planName: 'Monthly, unlimited (sample price)',
  price: 299,
  currency: 'AED',
);

// Noon UTC, so the date is the same in any time zone the test runs in.
final periodEnd = DateTime.utc(2027, 1, 14, 12);

Membership paying(Billing billing) => Membership(
      isMember: true,
      validUntil: periodEnd,
      planName: 'Monthly, unlimited (sample price)',
      price: 299,
      currency: 'AED',
      billing: billing,
    );

Finder get joinButton => find.widgetWithText(FilledButton, 'Join');
Finder get manageButton => find.widgetWithText(OutlinedButton, 'Manage or cancel');

void main() {
  group('join', () {
    testWidgets('Join opens the payment page', (tester) async {
      final service = FakeMembershipService(
        membership: offer,
        checkoutLink: Uri.parse('https://checkout.example.test/pay'),
      );
      final opener = FakeLinkOpener();
      await pumpMembership(tester, service, opener);

      await tapVisible(tester, joinButton);

      expect(service.checkoutCalls, 1);
      expect(opener.opened, [Uri.parse('https://checkout.example.test/pay')]);
      expect(find.text('Payments are not open yet.'), findsNothing);
    });

    testWidgets('says how payment works', (tester) async {
      await pumpMembership(tester, FakeMembershipService(membership: offer));

      await tester.scrollUntilVisible(joinButton, 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text('You pay on Stripe\'s page. It renews every month until you cancel.'),
          findsOneWidget);
    });

    final refusals = {
      'already_paying': 'You already have a membership.',
      'account_closing': 'Your account is being deleted. Keep your account to join.',
      'consent_required': 'Agree to the current terms first. Reopen the app to see them.',
      'not_on_sale': 'Membership is not on sale yet.',
      'something_else': 'Could not start payment. Try again.',
    };
    for (final MapEntry(key: code, value: message) in refusals.entries) {
      testWidgets('a refusal ($code) shows a plain message', (tester) async {
        final opener = FakeLinkOpener();
        await pumpMembership(
          tester,
          FakeMembershipService(membership: offer, checkoutError: BillingException(code)),
          opener,
        );

        await tapVisible(tester, joinButton);

        expect(find.text(message), findsOneWidget);
        expect(opener.opened, isEmpty);
      });
    }

    testWidgets('a connection failure shows a message without the raw error',
        (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(membership: offer, checkoutError: Exception('boom')),
      );

      await tapVisible(tester, joinButton);

      expect(find.text('Could not start payment. Try again.'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
    });

    testWidgets('says so when the browser cannot open', (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: offer,
          checkoutLink: Uri.parse('https://checkout.example.test/pay'),
        ),
        FakeLinkOpener(opens: false),
      );

      await tapVisible(tester, joinButton);

      expect(find.text('Could not open the payment page.'), findsOneWidget);
    });

    testWidgets('Join is switched off while the payment page is starting',
        (tester) async {
      final service = FakeMembershipService(membership: offer, holdCheckout: true);
      await pumpMembership(tester, service);

      await tester.scrollUntilVisible(joinButton, 200,
          scrollable: find.byType(Scrollable).last);
      await tester.tap(joinButton);
      await tester.pump();

      expect(tester.widget<FilledButton>(joinButton).onPressed, isNull);
      service.releaseCheckout();
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(joinButton).onPressed, isNotNull);
    });
  });

  group('back from the browser', () {
    testWidgets('reloads the membership when the app returns', (tester) async {
      final service = FakeMembershipService(membership: offer);
      await pumpMembership(tester, service);
      expect(service.loads, 1);

      service.membership = paying(const Billing(status: BillingStatus.active));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(service.loads, 2);
      expect(find.text('Active until 14 January 2027'), findsOneWidget);
      expect(joinButton, findsNothing);
    });
  });

  group('billing status', () {
    testWidgets('a renewing member sees the renewal date', (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: paying(Billing(status: BillingStatus.active, periodEnd: periodEnd)),
        ),
      );

      expect(find.text('Renews on 14 January 2027'), findsOneWidget);
      expect(manageButton, findsOneWidget);
      expect(find.text('Payments are not open yet.'), findsNothing);
    });

    testWidgets('renewal switched off shows the end date', (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: paying(Billing(
            status: BillingStatus.active,
            cancelAtPeriodEnd: true,
            periodEnd: periodEnd,
          )),
        ),
      );

      expect(find.text('Ends on 14 January 2027'), findsOneWidget);
      expect(find.textContaining('Renews'), findsNothing);
    });

    testWidgets('a failed payment asks for a new card', (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: paying(Billing(status: BillingStatus.pastDue, periodEnd: periodEnd)),
        ),
      );

      expect(find.text('Payment failed. Update your card in Manage or cancel.'),
          findsOneWidget);
      expect(manageButton, findsOneWidget);
    });

    testWidgets('a failed payment after the period ended offers Manage, not Join',
        (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: const Membership(
            isMember: false,
            planName: 'Monthly, unlimited (sample price)',
            price: 299,
            currency: 'AED',
            billing: Billing(status: BillingStatus.pastDue),
          ),
        ),
      );

      expect(find.text('Payment failed. Update your card in Manage or cancel.'),
          findsOneWidget);
      expect(joinButton, findsNothing);
      await tester.scrollUntilVisible(manageButton, 200,
          scrollable: find.byType(Scrollable).last);
      expect(manageButton, findsOneWidget);
    });

    testWidgets('a member given a membership without billing sees no button',
        (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: Membership(isMember: true, validUntil: periodEnd),
        ),
      );

      expect(manageButton, findsNothing);
      expect(find.textContaining('Renews'), findsNothing);
    });

    testWidgets('Manage or cancel opens the billing page', (tester) async {
      final service = FakeMembershipService(
        membership: paying(Billing(status: BillingStatus.active, periodEnd: periodEnd)),
        billingLink: Uri.parse('https://billing.example.test/portal'),
      );
      final opener = FakeLinkOpener();
      await pumpMembership(tester, service, opener);

      await tapVisible(tester, manageButton);

      expect(opener.opened, [Uri.parse('https://billing.example.test/portal')]);
    });

    testWidgets('a failed billing page shows a message without the raw error',
        (tester) async {
      await pumpMembership(
        tester,
        FakeMembershipService(
          membership: paying(Billing(status: BillingStatus.active, periodEnd: periodEnd)),
          billingError: Exception('boom'),
        ),
      );

      await tapVisible(tester, manageButton);

      expect(find.text('Could not open the billing page. Try again.'), findsOneWidget);
      expect(find.textContaining('boom'), findsNothing);
    });
  });
}

import 'package:gym_mobile/auth/auth_service.dart';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gym_mobile/checkin/checkin_service.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// A gateway's own error page, which is not JSON.
class _Html {
  const _Html();
}

/// The real services against a tiny server on this machine, for the answers a
/// healthy database never gives.
void main() {
  late HttpServer server;
  late SupabaseClient client;
  late int status;
  late Object? body;
  late List<String> paths;
  // True: the server takes the request and never answers.
  late bool stalled;

  setUp(() async {
    status = 200;
    body = null;
    paths = [];
    stalled = false;
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      paths.add(request.uri.path);
      await request.drain<void>();
      if (stalled) return;
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(body is _Html ? '<html>Bad gateway</html>' : jsonEncode(body));
      await request.response.close();
    });
    client = SupabaseClient(
      'http://127.0.0.1:${server.port}',
      'test-key',
      authOptions: const AuthClientOptions(
        autoRefreshToken: false,
        authFlowType: AuthFlowType.implicit,
      ),
    );
  });

  tearDown(() async {
    await client.dispose();
    await server.close(force: true);
  });

  Future<RedeemResult> redeem() => SupabaseCheckInService(client).redeem(
        code: 'ABCDEFGH',
        locationId: 'loc-1',
        method: VerificationMethod.qr,
        attemptId: 'attempt-1',
      );

  group('at the desk', () {
    for (final code in [502, 503, 504]) {
      test('a $code from the gateway means no connection', () async {
        status = code;
        body = {'message': 'upstream', 'code': '$code'};
        await expectLater(redeem(), throwsA(isA<NoConnection>()));
      });
    }

    test('a gateway error page means no connection', () async {
      status = 502;
      body = const _Html();
      await expectLater(redeem(), throwsA(isA<NoConnection>()));
    });

    test('an unreachable server means no connection', () async {
      await server.close(force: true);
      await expectLater(redeem(), throwsA(isA<NoConnection>()));
    });

    test('a refusal is never mistaken for being offline', () async {
      status = 403;
      body = {'message': 'not_signed_in', 'code': '42501'};
      await expectLater(
        redeem(),
        throwsA(isA<PostgrestException>().having((e) => e.message, 'message', 'not_signed_in')),
      );
    });
  });

  group('a stalled connection', () {
    const wait = Duration(milliseconds: 300);

    test('does not leave the code screen waiting', () async {
      stalled = true;
      await expectLater(
        SupabaseCheckInService(client, timeout: wait).issueCode(),
        throwsA(isA<NoConnection>()),
      );
    }, timeout: const Timeout(Duration(seconds: 5)));

    test('does not leave the payment button waiting', () async {
      stalled = true;
      await expectLater(
        SupabaseMembershipService(client, timeout: wait).startCheckout(),
        throwsA(isA<BillingException>().having((e) => e.code, 'code', 'no_connection')),
      );
    }, timeout: const Timeout(Duration(seconds: 5)));
  });

  group('joining', () {
    test('opens the payment link the server gives', () async {
      body = {'url': 'https://checkout.example.test/pay'};
      final link = await SupabaseMembershipService(client).startCheckout();
      expect(link.toString(), 'https://checkout.example.test/pay');
      expect(paths.single, endsWith('/create-checkout-session'));
    });

    test('managing billing and stopping renewal call their own functions', () async {
      body = {'url': 'https://billing.example.test/manage'};
      final service = SupabaseMembershipService(client);
      await service.billingPage();
      await service.stopRenewal();
      expect(paths[0], endsWith('/create-portal-session'));
      expect(paths[1], endsWith('/cancel-billing'));
    });

    for (final bad in <Object?>[
      {'url': 'http://checkout.example.test/pay'},
      {'url': 'javascript:alert(1)'},
      {'url': 7},
      <String, Object>{},
    ]) {
      test('refuses a link that is not https: $bad', () async {
        body = bad;
        await expectLater(
          SupabaseMembershipService(client).startCheckout(),
          throwsA(isA<BillingException>().having((e) => e.code, 'code', 'no_link')),
        );
      });
    }

    test('passes on why the server refused', () async {
      status = 409;
      body = {'error': 'already_paying'};
      await expectLater(
        SupabaseMembershipService(client).startCheckout(),
        throwsA(isA<BillingException>().having((e) => e.code, 'code', 'already_paying')),
      );
    });

    test('an answer with no reason is a plain failure', () async {
      status = 500;
      body = 'broken';
      await expectLater(
        SupabaseMembershipService(client).startCheckout(),
        throwsA(isA<BillingException>().having((e) => e.code, 'code', 'failed')),
      );
    });
  });

  test('signing in without a server is told apart from a wrong password', () async {
    final auth = SupabaseAuthService(client);
    status = 400;
    body = {'code': 'invalid_credentials', 'msg': 'Invalid login credentials'};
    await expectLater(
      auth.signIn(email: 'a@example.test', password: 'x'),
      throwsA(isNot(isA<AuthOffline>())),
    );

    await server.close(force: true);
    await expectLater(
      auth.signIn(email: 'a@example.test', password: 'x'),
      throwsA(isA<AuthOffline>()),
    );
  });
}

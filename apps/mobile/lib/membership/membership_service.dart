import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Where the member's Stripe billing stands, as the server last heard.
enum BillingStatus { incomplete, active, pastDue, canceled }

/// The member's billing. No Stripe ids or card details reach the app.
class Billing {
  const Billing({required this.status, this.cancelAtPeriodEnd = false, this.periodEnd});

  final BillingStatus status;
  final bool cancelAtPeriodEnd;
  final DateTime? periodEnd;

  /// Paying now, with renewal switched off.
  bool get renewalOff =>
      cancelAtPeriodEnd &&
      (status == BillingStatus.active || status == BillingStatus.pastDue);
}

/// A payment request the server refused, with its reason code.
class BillingException implements Exception {
  const BillingException(this.code);

  final String code;

  @override
  String toString() => 'BillingException($code)';
}

/// The signed-in person's membership. For someone who is not a member, the plan
/// fields describe the plan on offer.
class Membership {
  const Membership({
    required this.isMember,
    this.validUntil,
    this.planName,
    this.price,
    this.currency,
    this.billing,
    this.visitLimit,
    this.visitsUsed,
  });

  final bool isMember;
  final DateTime? validUntil;
  final String? planName;
  final num? price;
  final String? currency;

  /// Visits the plan allows each membership period. Null: unlimited.
  final int? visitLimit;

  /// Visits admitted in the current period. Null for someone not a member.
  final int? visitsUsed;

  /// Null when the member has never started paying.
  final Billing? billing;
}

abstract class MembershipService {
  Future<Membership> load();

  /// The link to Stripe's payment page for the plan on sale.
  Future<Uri> startCheckout();

  /// The link to Stripe's page for changing the card or cancelling.
  Future<Uri> billingPage();

  /// Stops renewal at the end of the paid period. Does nothing if not paying.
  Future<void> stopRenewal();
}

class SupabaseMembershipService implements MembershipService {
  /// Longer than a check-in: the server has to reach Stripe first.
  SupabaseMembershipService(this._client, {this._timeout = const Duration(seconds: 30)});

  final SupabaseClient _client;
  final Duration _timeout;

  @override
  Future<Membership> load() async {
    // The server decides who is a member. The app only shows the answer.
    final rows = await _client.rpc<List<dynamic>>('my_membership');
    final row = rows.single as Map<String, dynamic>;
    final isMember = row['is_member'] as bool;

    Map<String, dynamic>? plan = row;
    var planName = row['plan_name'] as String?;
    if (!isMember) {
      // Row-level security returns only plans that are on sale.
      plan = await _client
          .from('plans')
          .select('name, price, currency')
          .order('price', ascending: true)
          .limit(1)
          .maybeSingle();
      planName = plan?['name'] as String?;
    }

    final billingRows = await _client.rpc<List<dynamic>>('my_billing');

    return Membership(
      isMember: isMember,
      validUntil: DateTime.tryParse((row['valid_until'] as String?) ?? ''),
      planName: planName,
      price: plan?['price'] as num?,
      currency: plan?['currency'] as String?,
      visitLimit: isMember ? row['visit_limit'] as int? : null,
      visitsUsed: isMember ? row['visits_used'] as int? : null,
      billing: billingRows.isEmpty
          ? null
          : _billing(billingRows.single as Map<String, dynamic>),
    );
  }

  @override
  Future<Uri> startCheckout() => _link('create-checkout-session');

  @override
  Future<Uri> billingPage() => _link('create-portal-session');

  @override
  Future<void> stopRenewal() => _call('cancel-billing');

  Future<Uri> _link(String function) async {
    final data = await _call(function);
    final url = data is Map ? data['url'] : null;
    final link = url is String ? Uri.tryParse(url) : null;
    if (link == null || link.scheme != 'https') {
      throw const BillingException('no_link');
    }
    return link;
  }

  Future<dynamic> _call(String function) async {
    try {
      final response = await _client.functions.invoke(function).timeout(_timeout);
      return response.data;
    } on FunctionException catch (e) {
      final details = e.details;
      final code = details is Map ? details['error'] : null;
      throw BillingException(code is String ? code : 'failed');
    } on TimeoutException {
      throw const BillingException('no_connection');
    }
  }
}

Billing _billing(Map<String, dynamic> row) => Billing(
      status: switch (row['status']) {
        'active' => BillingStatus.active,
        'past_due' => BillingStatus.pastDue,
        'canceled' => BillingStatus.canceled,
        _ => BillingStatus.incomplete,
      },
      cancelAtPeriodEnd: row['cancel_at_period_end'] as bool? ?? false,
      periodEnd: DateTime.tryParse((row['current_period_end'] as String?) ?? ''),
    );

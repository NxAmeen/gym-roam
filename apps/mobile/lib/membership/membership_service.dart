import 'package:supabase_flutter/supabase_flutter.dart';

/// The signed-in person's membership. For someone who is not a member, the plan
/// fields describe the plan on offer.
class Membership {
  const Membership({
    required this.isMember,
    this.validUntil,
    this.planName,
    this.price,
    this.currency,
  });

  final bool isMember;
  final DateTime? validUntil;
  final String? planName;
  final num? price;
  final String? currency;
}

abstract class MembershipService {
  Future<Membership> load();
}

class SupabaseMembershipService implements MembershipService {
  SupabaseMembershipService(this._client);

  final SupabaseClient _client;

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

    return Membership(
      isMember: isMember,
      validUntil: DateTime.tryParse((row['valid_until'] as String?) ?? ''),
      planName: planName,
      price: plan?['price'] as num?,
      currency: plan?['currency'] as String?,
    );
  }
}

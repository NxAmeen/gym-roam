import 'package:supabase_flutter/supabase_flutter.dart';

/// How long the server keeps a code valid.
const codeLifetime = Duration(seconds: 60);

/// A code to show at the gym desk. It lives in memory only.
class IssuedCode {
  const IssuedCode(this.code, this.validFor);

  final String code;
  final Duration validFor;
}

/// The server's answer to a staff check-in attempt.
class RedeemResult {
  const RedeemResult(this.result, {this.memberName});

  final String result;
  final String? memberName;
}

/// A gym where the signed-in user may verify members.
class StaffLocation {
  const StaffLocation({required this.id, required this.name});

  final String id;
  final String name;
}

class NoActiveSubscription implements Exception {}

/// How the staff member received the code. Recorded with each visit.
enum VerificationMethod {
  qr('qr'),
  shortCode('short_code');

  const VerificationMethod(this.wireName);

  final String wireName;
}

abstract class CheckInService {
  /// A new single-use code. Throws [NoActiveSubscription].
  Future<IssuedCode> issueCode();

  Future<RedeemResult> redeem({
    required String code,
    required String locationId,
    required VerificationMethod method,
  });

  /// Empty for members who are not gym staff.
  Future<List<StaffLocation>> staffLocations();
}

class SupabaseCheckInService implements CheckInService {
  SupabaseCheckInService(this._client);

  final SupabaseClient _client;

  @override
  Future<IssuedCode> issueCode() async {
    // Count from before the request, so the screen never promises more time
    // than the server gives. This does not depend on the phone's clock.
    final elapsed = Stopwatch()..start();
    try {
      final rows = await _client.rpc('issue_access_token') as List<dynamic>;
      final row = rows.first as Map<String, dynamic>;
      return IssuedCode(row['code'] as String, codeLifetime - elapsed.elapsed);
    } on PostgrestException catch (error) {
      if (error.message == 'no_active_subscription') throw NoActiveSubscription();
      rethrow;
    }
  }

  @override
  Future<RedeemResult> redeem({
    required String code,
    required String locationId,
    required VerificationMethod method,
  }) async {
    final rows = await _client.rpc('redeem_access_token', params: {
      'p_code': code,
      'p_location': locationId,
      'p_method': method.wireName,
    }) as List<dynamic>;
    final row = rows.first as Map<String, dynamic>;
    return RedeemResult(row['result'] as String, memberName: row['member_name'] as String?);
  }

  @override
  Future<List<StaffLocation>> staffLocations() async {
    // Row-level security returns only this user's own assignments.
    final assignments = await _client.from('gym_staff').select('gym_location_id');
    if (assignments.isEmpty) return const [];
    final ids = [for (final row in assignments) row['gym_location_id'] as String];
    final locations = await _client
        .from('gym_locations')
        .select('id, name')
        .inFilter('id', ids)
        .order('name', ascending: true);
    return [
      for (final row in locations)
        StaffLocation(id: row['id'] as String, name: row['name'] as String),
    ];
  }
}

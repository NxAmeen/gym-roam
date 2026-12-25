import 'dart:async';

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

/// The member has not agreed to the current consent wording.
class ConsentRequired implements Exception {}

/// The plan's visits for this membership period are all used.
class VisitLimitReached implements Exception {}

/// The server could not be reached.
class NoConnection implements Exception {}

/// Long enough for a slow connection. A request that times out is treated as
/// having no connection.
const _requestTimeout = Duration(seconds: 15);

/// How the staff member received the code. Recorded with each visit.
enum VerificationMethod {
  qr('qr'),
  shortCode('short_code');

  const VerificationMethod(this.wireName);

  final String wireName;
}

/// A code the desk saw while it had no connection, waiting to be sent.
class PendingVisit {
  const PendingVisit({
    required this.id,
    required this.code,
    required this.locationId,
    required this.method,
    required this.seenAt,
  });

  factory PendingVisit.fromJson(Map<String, dynamic> json) => PendingVisit(
        id: json['id'] as String,
        code: json['code'] as String,
        locationId: json['location_id'] as String,
        method: VerificationMethod.values
            .firstWhere((m) => m.wireName == json['method']),
        seenAt: DateTime.parse(json['seen_at'] as String),
      );

  /// Made on the phone, so a resend is not counted twice.
  final String id;
  final String code;
  final String locationId;
  final VerificationMethod method;
  final DateTime seenAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'code': code,
        'location_id': locationId,
        'method': method.wireName,
        'seen_at': seenAt.toUtc().toIso8601String(),
      };
}

abstract class CheckInService {
  /// The signed-in account, used to keep each person's saved data apart.
  String get userId;

  /// A new single-use code. Throws [NoActiveSubscription], [ConsentRequired],
  /// [VisitLimitReached] or [NoConnection].
  Future<IssuedCode> issueCode();

  Future<RedeemResult> redeem({
    required String code,
    required String locationId,
    required VerificationMethod method,
    required String attemptId,
  });

  /// Sends a saved visit. Returns the server's answer. Throws [NoConnection].
  Future<String> redeemOffline(PendingVisit visit, {required DateTime sentAt});

  /// Empty for members who are not gym staff.
  Future<List<StaffLocation>> staffLocations();
}

class SupabaseCheckInService implements CheckInService {
  SupabaseCheckInService(this._client, {this._timeout = _requestTimeout});

  final SupabaseClient _client;
  final Duration _timeout;

  @override
  String get userId => _client.auth.currentUser?.id ?? '';

  /// Turns a failure to reach the server into [NoConnection]. A refusal from
  /// the server is passed on, so it is never mistaken for being offline.
  Future<T> _reach<T>(Future<T> Function() request) async {
    try {
      return await request().timeout(_timeout);
    } on PostgrestException catch (error) {
      // A gateway error means the database was not reached.
      if (const {'502', '503', '504'}.contains(error.code)) throw NoConnection();
      rethrow;
    } on AuthRetryableFetchException {
      throw NoConnection();
    } on AuthException {
      rethrow;
    } on Exception {
      throw NoConnection();
    }
  }

  @override
  Future<IssuedCode> issueCode() async {
    // Count from before the request, so the screen never promises more time
    // than the server gives. This does not depend on the phone's clock.
    final elapsed = Stopwatch()..start();
    try {
      final rows = await _reach(() async => await _client.rpc('issue_access_token'))
          as List<dynamic>;
      final row = rows.first as Map<String, dynamic>;
      return IssuedCode(row['code'] as String, codeLifetime - elapsed.elapsed);
    } on PostgrestException catch (error) {
      if (error.message == 'no_active_subscription') throw NoActiveSubscription();
      if (error.message == 'consent_required') throw ConsentRequired();
      if (error.message == 'visit_limit_reached') throw VisitLimitReached();
      rethrow;
    }
  }

  @override
  Future<RedeemResult> redeem({
    required String code,
    required String locationId,
    required VerificationMethod method,
    required String attemptId,
  }) async {
    final rows = await _reach(() async => await _client.rpc('redeem_access_token', params: {
          'p_code': code,
          'p_location': locationId,
          'p_method': method.wireName,
          'p_attempt_id': attemptId,
        })) as List<dynamic>;
    final row = rows.first as Map<String, dynamic>;
    return RedeemResult(row['result'] as String, memberName: row['member_name'] as String?);
  }

  @override
  Future<String> redeemOffline(PendingVisit visit, {required DateTime sentAt}) async {
    final answer = await _reach(() async => await _client.rpc('redeem_offline_code', params: {
          'p_offline_id': visit.id,
          'p_code': visit.code,
          'p_location': visit.locationId,
          'p_method': visit.method.wireName,
          'p_seen_at': visit.seenAt.toUtc().toIso8601String(),
          'p_sent_at': sentAt.toUtc().toIso8601String(),
        }));
    return answer as String;
  }

  @override
  Future<List<StaffLocation>> staffLocations() => _reach(_loadStaffLocations);

  Future<List<StaffLocation>> _loadStaffLocations() async {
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

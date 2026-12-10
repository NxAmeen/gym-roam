import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

import 'checkin_service.dart';

/// What happened when saved visits were sent.
class SendSummary {
  const SendSummary({
    this.sent = 0,
    this.flagged = 0,
    this.noConnection = false,
    this.refused = false,
  });

  final int sent;
  final int flagged;
  final bool noConnection;

  /// The server would not take them yet. They are kept.
  final bool refused;
}

class CodeAlreadySaved implements Exception {}

/// What a gym desk keeps on the phone so it can work without a connection:
/// visits still to be sent, and the staff member's gyms. Both are kept per
/// account, so one person's saves are never sent as another's.
class OfflineDesk {
  OfflineDesk(this._service, {this._now = DateTime.now});

  final CheckInService _service;
  final DateTime Function() _now;

  String get _visitsKey => 'offline_visits_${_service.userId}';
  String get _gymsKey => 'staff_gyms_${_service.userId}';

  List<PendingVisit> _read(SharedPreferences prefs) => [
        for (final text in prefs.getStringList(_visitsKey) ?? const <String>[])
          PendingVisit.fromJson(jsonDecode(text) as Map<String, dynamic>),
      ];

  Future<bool> _store(SharedPreferences prefs, List<PendingVisit> visits) =>
      prefs.setStringList(_visitsKey, [for (final v in visits) jsonEncode(v.toJson())]);

  Future<int> pendingCount() async => _read(await SharedPreferences.getInstance()).length;

  /// Throws [CodeAlreadySaved] for a code that is still waiting, which also
  /// catches a screenshot shown a second time at the same desk.
  Future<void> save({
    required String code,
    required String locationId,
    required VerificationMethod method,
    required DateTime seenAt,
    required String id,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final visits = _read(prefs);
    if (visits.any((v) => v.code == code)) throw CodeAlreadySaved();
    visits.add(PendingVisit(
      id: id,
      code: code,
      locationId: locationId,
      method: method,
      seenAt: seenAt.toUtc(),
    ));
    if (!await _store(prefs, visits)) throw StateError('not saved');
  }

  Future<SendSummary> send() async {
    final prefs = await SharedPreferences.getInstance();
    var sent = 0;
    var flagged = 0;
    var refused = false;
    for (final visit in _read(prefs)) {
      final now = _now().toUtc();
      final String answer;
      try {
        // A clock set back must not make the send time earlier than the visit.
        answer = await _service.redeemOffline(
          visit,
          sentAt: now.isBefore(visit.seenAt) ? visit.seenAt : now,
        );
      } on NoConnection {
        return SendSummary(sent: sent, flagged: flagged, noConnection: true);
      } catch (_) {
        refused = true;
        continue;
      }
      if (answer == 'too_many_attempts' || answer == 'not_staff') {
        refused = true;
        continue;
      }
      sent++;
      if (answer != 'admitted') flagged++;
      // Read again: another visit may have been saved while this one was sent.
      await _store(prefs, [
        for (final other in _read(prefs))
          if (other.id != visit.id) other,
      ]);
    }
    return SendSummary(sent: sent, flagged: flagged, refused: refused);
  }

  Future<void> _remember(List<StaffLocation> locations) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        _gymsKey,
        jsonEncode([for (final l in locations) {'id': l.id, 'name': l.name}]),
      );
    } catch (_) {
      // The gyms are still shown; only the offline copy is missing.
    }
  }

  /// The staff member's gyms, remembered for when there is no connection.
  Future<List<StaffLocation>> staffLocations() async {
    try {
      final locations = await _service.staffLocations();
      // Not waited for: remembering them must not delay or hide them now.
      unawaited(_remember(locations));
      return locations;
    } on NoConnection {
      final prefs = await SharedPreferences.getInstance();
      final rows = jsonDecode(prefs.getString(_gymsKey) ?? '[]') as List<dynamic>;
      return [
        for (final row in rows.cast<Map<String, dynamic>>())
          StaffLocation(id: row['id'] as String, name: row['name'] as String),
      ];
    }
  }
}

/// A random version 4 UUID for one check-in attempt. The server uses it to
/// recognise a resend, including after a reply was lost.
String newAttemptId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  final hex = [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
      '${hex.substring(16, 20)}-${hex.substring(20)}';
}

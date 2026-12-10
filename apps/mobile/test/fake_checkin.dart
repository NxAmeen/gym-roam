import 'package:gym_mobile/checkin/checkin_service.dart';

/// A fake check-in backend for widget tests.
class FakeCheckInService implements CheckInService {
  FakeCheckInService({
    this.issueError,
    this.redeemError,
    this.redeemResult = const RedeemResult('admitted', memberName: 'Member M'),
    this.locations = const [],
    this.userId = 'staff-1',
  });

  Object? issueError;
  final Object? redeemError;
  final RedeemResult redeemResult;
  final List<StaffLocation> locations;

  @override
  final String userId;

  /// Runs while a check-in request is waiting for the server.
  void Function()? whileWaiting;

  /// While true, nothing reaches the server.
  bool offline = false;

  /// The server's answer to a saved visit.
  String offlineAnswer = 'admitted';

  /// Saved visits that reached the server, with the time each was sent.
  final List<(PendingVisit, DateTime)> sent = [];

  int issued = 0;
  int redeemCalls = 0;
  String? lastCode;
  String? lastLocationId;
  VerificationMethod? lastMethod;
  final List<String> attemptIds = [];

  @override
  Future<IssuedCode> issueCode() async {
    if (issueError != null) throw issueError!;
    issued++;
    return IssuedCode('ABCDEFG$issued', const Duration(seconds: 60));
  }

  @override
  Future<RedeemResult> redeem({
    required String code,
    required String locationId,
    required VerificationMethod method,
    required String attemptId,
  }) async {
    attemptIds.add(attemptId);
    redeemCalls++;
    lastMethod = method;
    lastCode = code;
    lastLocationId = locationId;
    whileWaiting?.call();
    if (offline) throw NoConnection();
    if (redeemError != null) throw redeemError!;
    return redeemResult;
  }

  @override
  Future<String> redeemOffline(PendingVisit visit, {required DateTime sentAt}) async {
    if (offline) throw NoConnection();
    sent.add((visit, sentAt));
    return offlineAnswer;
  }

  @override
  Future<List<StaffLocation>> staffLocations() async {
    if (offline) throw NoConnection();
    return locations;
  }
}

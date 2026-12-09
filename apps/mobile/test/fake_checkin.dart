import 'package:gym_mobile/checkin/checkin_service.dart';

/// A fake check-in backend for widget tests.
class FakeCheckInService implements CheckInService {
  FakeCheckInService({
    this.issueError,
    this.redeemError,
    this.redeemResult = const RedeemResult('admitted', memberName: 'Member M'),
    this.locations = const [],
  });

  Object? issueError;
  final Object? redeemError;
  final RedeemResult redeemResult;
  final List<StaffLocation> locations;

  int issued = 0;
  int redeemCalls = 0;
  String? lastCode;
  String? lastLocationId;
  VerificationMethod? lastMethod;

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
  }) async {
    redeemCalls++;
    lastMethod = method;
    lastCode = code;
    lastLocationId = locationId;
    if (redeemError != null) throw redeemError!;
    return redeemResult;
  }

  @override
  Future<List<StaffLocation>> staffLocations() async => locations;
}

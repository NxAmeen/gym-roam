import 'package:gym_mobile/auth/auth_service.dart';

/// A fake backend for widget tests. It never touches the network.
class FakeAuthService implements AuthService {
  FakeAuthService({this.signInError, this.profile, this.profileError, this.updateError});

  final Object? signInError;
  Map<String, dynamic>? profile;
  final Object? profileError;
  final Object? updateError;

  int signInCalls = 0;
  int signOutCalls = 0;
  int updateCalls = 0;
  String? lastEmail;
  String? lastPassword;
  String? lastFullName;
  String? lastEmirate;

  @override
  Future<void> signIn({required String email, required String password}) async {
    signInCalls++;
    lastEmail = email;
    lastPassword = password;
    if (signInError != null) throw signInError!;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
  }

  @override
  Future<Map<String, dynamic>?> loadOwnProfile() async {
    if (profileError != null) throw profileError!;
    return profile;
  }

  @override
  Future<void> updateOwnProfile({required String? fullName, required String? emirate}) async {
    updateCalls++;
    lastFullName = fullName;
    lastEmirate = emirate;
    if (updateError != null) throw updateError!;
    profile = {...?profile, 'full_name': fullName, 'emirate_of_residence': emirate};
  }
}

import 'package:gym_mobile/auth/auth_service.dart';

/// A fake backend for widget tests. It never touches the network.
class FakeAuthService implements AuthService {
  FakeAuthService({this.signInError, this.profile, this.profileError});

  final Object? signInError;
  final Map<String, dynamic>? profile;
  final Object? profileError;

  int signInCalls = 0;
  int signOutCalls = 0;
  String? lastEmail;
  String? lastPassword;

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
}

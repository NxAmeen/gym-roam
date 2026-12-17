import 'package:supabase_flutter/supabase_flutter.dart';

/// Why an email change was refused, so the screen can say what to fix.
enum ChangeEmailProblem { wrongPassword, emailTaken, invalidEmail, failed }

class ChangeEmailException implements Exception {
  const ChangeEmailException(this.problem);

  final ChangeEmailProblem problem;
}

/// What the screens need from the backend. Screens depend on this interface,
/// so tests can replace it with a fake and never touch the network.
abstract class AuthService {
  Future<void> signIn({required String email, required String password});

  /// Creates an account and signs in. The database saves the name, Emirate and
  /// consent version into the member's own row.
  Future<void> signUp({
    required String email,
    required String password,
    required String? fullName,
    required String? emirate,
    required String consentVersion,
  });

  Future<void> signOut();

  /// Asks for the signed-in member's account to be deleted after 10 days.
  Future<void> requestAccountDeletion();

  Future<void> cancelAccountDeletion();

  /// Everything held about the signed-in member, as the database returns it.
  Future<Map<String, dynamic>> myData();

  /// The signed-in member's own profile row, or null if none exists yet.
  /// Row-level security limits the query to that member's row.
  Future<Map<String, dynamic>?> loadOwnProfile();

  /// Saves the signed-in member's own name and Emirate. Null clears a field.
  Future<void> updateOwnProfile({required String? fullName, required String? emirate});

  /// A new email the member asked for and has not confirmed yet, or null.
  Future<String?> pendingEmail();

  /// Checks the current password, then sends a link to [newEmail]. The email
  /// changes only once that link is clicked; the database then updates the
  /// member's row. Throws [ChangeEmailException].
  Future<void> changeEmail({required String newEmail, required String currentPassword});
}

class SupabaseAuthService implements AuthService {
  SupabaseAuthService(this._client);

  final SupabaseClient _client;

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _client.auth.signInWithPassword(email: email, password: password);
  }

  @override
  Future<void> signUp({
    required String email,
    required String password,
    required String? fullName,
    required String? emirate,
    required String consentVersion,
  }) async {
    await _client.auth.signUp(
      email: email,
      password: password,
      data: {
        'full_name': ?fullName,
        'emirate_of_residence': ?emirate,
        'consent_version': consentVersion,
      },
    );
  }

  @override
  Future<void> signOut() => _client.auth.signOut();

  @override
  Future<void> requestAccountDeletion() async {
    await _client.rpc<dynamic>('request_account_deletion');
  }

  @override
  Future<void> cancelAccountDeletion() async {
    await _client.rpc<dynamic>('cancel_account_deletion');
  }

  @override
  Future<Map<String, dynamic>> myData() => _client.rpc<Map<String, dynamic>>('my_data');

  @override
  Future<Map<String, dynamic>?> loadOwnProfile() async {
    final user = _client.auth.currentUser;
    if (user == null) return null;
    return _client
        .from('members')
        .select('full_name, email, emirate_of_residence, deletion_requested_at')
        .eq('id', user.id)
        .maybeSingle();
  }

  @override
  Future<void> updateOwnProfile({required String? fullName, required String? emirate}) async {
    final user = _client.auth.currentUser;
    if (user == null) throw StateError('Not signed in');
    // select().single() makes the call fail if no row was updated.
    await _client
        .from('members')
        .update({'full_name': fullName, 'emirate_of_residence': emirate})
        .eq('id', user.id)
        .select('id')
        .single();
  }

  @override
  Future<String?> pendingEmail() async {
    // Asks the server, because the copy saved on the phone can be out of date.
    final response = await _client.auth.getUser();
    return response.user?.newEmail;
  }

  @override
  Future<void> changeEmail({required String newEmail, required String currentPassword}) async {
    final email = _client.auth.currentUser?.email;
    if (email == null) throw const ChangeEmailException(ChangeEmailProblem.failed);
    // Supabase does not ask for the password itself, so the app checks it first.
    try {
      await _client.auth.signInWithPassword(email: email, password: currentPassword);
    } on AuthException catch (error) {
      throw ChangeEmailException(
        error.code == 'invalid_credentials'
            ? ChangeEmailProblem.wrongPassword
            : ChangeEmailProblem.failed,
      );
    } catch (_) {
      throw const ChangeEmailException(ChangeEmailProblem.failed);
    }
    try {
      await _client.auth.updateUser(UserAttributes(email: newEmail));
    } on AuthException catch (error) {
      throw ChangeEmailException(switch (error.code) {
        'email_exists' => ChangeEmailProblem.emailTaken,
        'email_address_invalid' || 'validation_failed' => ChangeEmailProblem.invalidEmail,
        _ => ChangeEmailProblem.failed,
      });
    } catch (_) {
      throw const ChangeEmailException(ChangeEmailProblem.failed);
    }
  }
}

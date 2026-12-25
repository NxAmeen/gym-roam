import 'package:supabase_flutter/supabase_flutter.dart';

/// Why a password reset step was refused, so the screen can say what to fix.
enum PasswordResetProblem { badCode, weakPassword, samePassword, tooManyRequests, failed }

class PasswordResetException implements Exception {
  const PasswordResetException(this.problem);

  final PasswordResetProblem problem;
}

PasswordResetException _resetProblem(Object error) {
  if (error is! AuthException) return const PasswordResetException(PasswordResetProblem.failed);
  return PasswordResetException(switch (error.code) {
    'otp_expired' => PasswordResetProblem.badCode,
    'weak_password' => PasswordResetProblem.weakPassword,
    'same_password' => PasswordResetProblem.samePassword,
    'over_email_send_rate_limit' ||
    'over_request_rate_limit' =>
      PasswordResetProblem.tooManyRequests,
    _ => PasswordResetProblem.failed,
  });
}

/// Why an email change was refused, so the screen can say what to fix.
enum ChangeEmailProblem { wrongPassword, emailTaken, invalidEmail, failed }

class ChangeEmailException implements Exception {
  const ChangeEmailException(this.problem);

  final ChangeEmailProblem problem;
}

/// Whether the member has agreed to the consent wording the server calls current.
class ConsentStatus {
  const ConsentStatus({
    required this.currentVersion,
    required this.myVersion,
    required this.needsConsent,
  });

  final String? currentVersion;
  final String? myVersion;
  final bool needsConsent;
}

/// Why a report about a visit or membership was refused.
enum ReportProblem { alreadyReported, tooManyOpen, failed }

class ReportException implements Exception {
  const ReportException(this.problem);

  final ReportProblem problem;
}

/// The server could not be reached, so nothing was wrong with what was typed.
class AuthOffline implements Exception {}

Future<T> _reachAuth<T>(Future<T> Function() request) async {
  try {
    return await request();
  } on AuthRetryableFetchException {
    throw AuthOffline();
  }
}

/// What the screens need from the backend. Screens depend on this interface,
/// so tests can replace it with a fake and never touch the network.
abstract class AuthService {
  /// Throws [AuthOffline] when the server could not be reached.
  Future<void> signIn({required String email, required String password});

  /// Creates an account. The database saves the name, Emirate and consent
  /// version into the member's own row. Returns true when the member is now
  /// signed in, and false when the server wants an email confirmation first.
  /// Throws [AuthOffline] when the server could not be reached.
  Future<bool> signUp({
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

  /// Whether the member must agree to the current consent wording. Without it
  /// the server refuses check-in codes and workouts.
  Future<ConsentStatus> consentStatus();

  /// Records agreement to [version], which must be the current one.
  Future<void> giveConsent(String version);

  /// The member's reports about their visits and memberships, newest first,
  /// with any answer from an administrator.
  Future<List<Map<String, dynamic>>> myReports();

  /// Reports that a visit or membership ([kind] 'visit' or 'membership') is
  /// wrong. Throws [ReportException].
  Future<void> reportRecord({required String kind, required String recordId, required String note});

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

  /// Emails a 6-digit code for a forgotten password. Says nothing about
  /// whether an account uses [email]. Throws [PasswordResetException].
  Future<void> sendPasswordResetCode({required String email});

  /// Checks the code. If it is right, the member is signed in, so the screen
  /// must stay open until [setNewPassword] succeeds.
  /// Throws [PasswordResetException].
  Future<void> verifyPasswordResetCode({required String email, required String code});

  /// Saves a new password for the signed-in member and signs out every other
  /// device. Throws [PasswordResetException].
  Future<void> setNewPassword({required String password});
}

class SupabaseAuthService implements AuthService {
  SupabaseAuthService(this._client);

  final SupabaseClient _client;

  @override
  Future<void> signIn({required String email, required String password}) async {
    await _reachAuth(
      () => _client.auth.signInWithPassword(email: email, password: password),
    );
  }

  @override
  Future<bool> signUp({
    required String email,
    required String password,
    required String? fullName,
    required String? emirate,
    required String consentVersion,
  }) async {
    final response = await _reachAuth(
      () => _client.auth.signUp(
        email: email,
        password: password,
        data: {
          'full_name': ?fullName,
          'emirate_of_residence': ?emirate,
          'consent_version': consentVersion,
        },
      ),
    );
    // No session: the project asks for an email confirmation first.
    return response.session != null;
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
  Future<ConsentStatus> consentStatus() async {
    final rows = await _client.rpc<List<dynamic>>('consent_status');
    final row = rows.single as Map<String, dynamic>;
    return ConsentStatus(
      currentVersion: row['current_version'] as String?,
      myVersion: row['my_version'] as String?,
      needsConsent: row['needs_consent'] as bool? ?? true,
    );
  }

  @override
  Future<void> giveConsent(String version) async {
    await _client.rpc<dynamic>('give_consent', params: {'p_version': version});
  }

  @override
  Future<List<Map<String, dynamic>>> myReports() async {
    final rows = await _client.rpc<List<dynamic>>('my_reports');
    return rows.cast<Map<String, dynamic>>();
  }

  @override
  Future<void> reportRecord({
    required String kind,
    required String recordId,
    required String note,
  }) async {
    try {
      await _client.rpc<dynamic>('report_record', params: {
        'p_kind': kind,
        'p_record': recordId,
        'p_note': note,
      });
    } on PostgrestException catch (error) {
      throw ReportException(switch (error.message) {
        'already_reported' => ReportProblem.alreadyReported,
        'too_many_open' => ReportProblem.tooManyOpen,
        _ => ReportProblem.failed,
      });
    } catch (_) {
      throw const ReportException(ReportProblem.failed);
    }
  }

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

  @override
  Future<void> sendPasswordResetCode({required String email}) async {
    try {
      await _client.auth.resetPasswordForEmail(email);
    } catch (error) {
      throw _resetProblem(error);
    }
  }

  @override
  Future<void> verifyPasswordResetCode({required String email, required String code}) async {
    try {
      await _client.auth.verifyOTP(email: email, token: code, type: OtpType.recovery);
    } catch (error) {
      throw _resetProblem(error);
    }
  }

  @override
  Future<void> setNewPassword({required String password}) async {
    try {
      await _client.auth.updateUser(UserAttributes(password: password));
    } catch (error) {
      throw _resetProblem(error);
    }
    // The password is saved either way. If signing out other devices fails,
    // their sign-in still ends when it next expires.
    try {
      await _client.auth.signOut(scope: SignOutScope.others);
    } catch (_) {}
  }
}

import 'dart:async';

import 'package:gym_mobile/auth/auth_service.dart';
import 'package:gym_mobile/gyms/gym_service.dart';
import 'package:gym_mobile/membership/membership_service.dart';
import 'package:gym_mobile/workouts/workout_service.dart';

/// A fake membership for widget tests.
class FakeMembershipService implements MembershipService {
  FakeMembershipService({
    this.membership = const Membership(isMember: false),
    this.error,
    this.checkoutLink,
    this.checkoutError,
    this.holdCheckout = false,
    this.billingLink,
    this.billingError,
    this.stopRenewalError,
  });

  Membership membership;
  final Object? error;
  int loads = 0;

  final Uri? checkoutLink;
  final Object? checkoutError;
  final bool holdCheckout;
  final _checkoutHeld = Completer<void>();
  int checkoutCalls = 0;

  final Uri? billingLink;
  final Object? billingError;

  final Object? stopRenewalError;
  int stopRenewalCalls = 0;

  @override
  Future<Membership> load() async {
    loads++;
    if (error != null) throw error!;
    return membership;
  }

  /// Lets a held checkout finish.
  void releaseCheckout() => _checkoutHeld.complete();

  @override
  Future<Uri> startCheckout() async {
    checkoutCalls++;
    if (holdCheckout) await _checkoutHeld.future;
    if (checkoutError != null) throw checkoutError!;
    return checkoutLink ?? Uri.parse('https://checkout.example.test/');
  }

  @override
  Future<Uri> billingPage() async {
    if (billingError != null) throw billingError!;
    return billingLink ?? Uri.parse('https://billing.example.test/');
  }

  @override
  Future<void> stopRenewal() async {
    stopRenewalCalls++;
    if (stopRenewalError != null) throw stopRenewalError!;
  }
}

/// A fake gym list for widget tests.
class FakeGymService implements GymService {
  FakeGymService({this.gyms = const [], this.error});

  final List<Gym> gyms;
  Object? error;
  String? lastEmirate;

  @override
  Future<List<Gym>> loadGyms({String? emirate}) async {
    lastEmirate = emirate;
    if (error != null) throw error!;
    return [
      for (final gym in gyms)
        if (emirate == null || gym.emirate == emirate) gym,
    ];
  }
}

/// A fake backend for widget tests. It never touches the network.
class FakeAuthService implements AuthService {
  FakeAuthService({
    this.signInError,
    this.signUpError,
    this.signUpSignsIn = true,
    this.signOutError,
    this.profile,
    this.profileError,
    this.updateError,
    this.deletionError,
    this.data,
    this.dataError,
    this.pendingEmailValue,
    this.pendingEmailError,
    this.changeEmailError,
    this.sendResetCodeError,
    this.resetCodeError,
    List<Object>? newPasswordErrors,
  }) : newPasswordErrors = newPasswordErrors ?? [];

  final Object? sendResetCodeError;
  final Object? resetCodeError;

  /// Thrown one per call, in order, before saving succeeds.
  final List<Object> newPasswordErrors;
  int resetCodeRequests = 0;
  int resetCodeChecks = 0;
  int newPasswordCalls = 0;
  String? lastResetEmail;
  String? lastResetCode;
  String? lastNewPassword;

  @override
  Future<void> sendPasswordResetCode({required String email}) async {
    resetCodeRequests++;
    lastResetEmail = email;
    if (sendResetCodeError != null) throw sendResetCodeError!;
  }

  @override
  Future<void> verifyPasswordResetCode({required String email, required String code}) async {
    resetCodeChecks++;
    lastResetCode = code;
    if (resetCodeError != null) throw resetCodeError!;
  }

  @override
  Future<void> setNewPassword({required String password}) async {
    newPasswordCalls++;
    lastNewPassword = password;
    if (newPasswordErrors.isNotEmpty) throw newPasswordErrors.removeAt(0);
  }

  String? pendingEmailValue;
  final Object? pendingEmailError;
  final Object? changeEmailError;
  int changeEmailCalls = 0;
  String? lastNewEmail;
  String? lastCurrentPassword;

  @override
  Future<String?> pendingEmail() async {
    if (pendingEmailError != null) throw pendingEmailError!;
    return pendingEmailValue;
  }

  @override
  Future<void> changeEmail({required String newEmail, required String currentPassword}) async {
    changeEmailCalls++;
    lastNewEmail = newEmail;
    lastCurrentPassword = currentPassword;
    if (changeEmailError != null) throw changeEmailError!;
    pendingEmailValue = newEmail;
  }

  /// Agreed to the current wording unless a test says otherwise.
  ConsentStatus consentStatusValue =
      const ConsentStatus(currentVersion: 'draft-1', myVersion: 'draft-1', needsConsent: false);
  Object? consentStatusError;
  Object? giveConsentError;
  int giveConsentCalls = 0;
  String? lastConsentGiven;

  @override
  Future<ConsentStatus> consentStatus() async {
    if (consentStatusError != null) throw consentStatusError!;
    return consentStatusValue;
  }

  @override
  Future<void> giveConsent(String version) async {
    giveConsentCalls++;
    lastConsentGiven = version;
    if (giveConsentError != null) throw giveConsentError!;
    consentStatusValue =
        ConsentStatus(currentVersion: version, myVersion: version, needsConsent: false);
  }

  /// The member's reports, newest first, as my_reports returns them.
  List<Map<String, dynamic>> reports = [];
  Object? reportsError;
  Object? reportError;
  int reportCalls = 0;
  String? lastReportKind;
  String? lastReportRecord;
  String? lastReportNote;

  @override
  Future<List<Map<String, dynamic>>> myReports() async {
    if (reportsError != null) throw reportsError!;
    return reports;
  }

  @override
  Future<void> reportRecord({
    required String kind,
    required String recordId,
    required String note,
  }) async {
    reportCalls++;
    lastReportKind = kind;
    lastReportRecord = recordId;
    lastReportNote = note;
    if (reportError != null) throw reportError!;
    reports = [
      {
        'id': 'r$reportCalls',
        'kind': kind,
        'record_id': recordId,
        'note': note,
        'status': 'open',
        'reply': null,
        'created_at': '2026-12-18T08:00:00Z',
        'resolved_at': null,
      },
      ...reports,
    ];
  }

  Map<String, dynamic>? data;
  Object? dataError;

  @override
  Future<Map<String, dynamic>> myData() async {
    if (dataError != null) throw dataError!;
    return data!;
  }

  final Object? deletionError;
  int deletionRequests = 0;
  int deletionCancels = 0;

  @override
  Future<void> requestAccountDeletion() async {
    deletionRequests++;
    if (deletionError != null) throw deletionError!;
    profile = {...?profile, 'deletion_requested_at': '2026-12-10T12:00:00Z'};
  }

  @override
  Future<void> cancelAccountDeletion() async {
    deletionCancels++;
    if (deletionError != null) throw deletionError!;
    profile = {...?profile, 'deletion_requested_at': null};
  }

  final Object? signInError;
  final Object? signUpError;

  /// False when the server wants an email confirmation before signing in.
  final bool signUpSignsIn;
  final Object? signOutError;
  int signUpCalls = 0;
  String? lastConsentVersion;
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
  Future<bool> signUp({
    required String email,
    required String password,
    required String? fullName,
    required String? emirate,
    required String consentVersion,
  }) async {
    signUpCalls++;
    lastEmail = email;
    lastPassword = password;
    lastFullName = fullName;
    lastEmirate = emirate;
    lastConsentVersion = consentVersion;
    if (signUpError != null) throw signUpError!;
    return signUpSignsIn;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    if (signOutError != null) throw signOutError!;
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

/// Fake workouts for widget tests.
class FakeWorkoutService implements WorkoutService {
  FakeWorkoutService({
    this.member = true,
    this.workouts = const [],
    this.exercises = const [],
    this.history = const [],
    this.loadError,
    this.logError,
    this.progress = Progress.none,
    this.progressError,
    this.programs = const [],
    this.programSlots = const {},
    this.myProgram,
    this.programError,
    this.startError,
    this.myProgramError,
  });

  final List<Program> programs;
  final Map<String, List<ProgramSlot>> programSlots;
  MyProgram? myProgram;
  final Object? programError;
  final Object? startError;
  final Object? myProgramError;
  final List<String> started = [];
  int stops = 0;

  @override
  Future<List<Program>> loadPrograms() async {
    if (programError != null) throw programError!;
    return programs;
  }

  @override
  Future<List<ProgramSlot>> loadProgramWorkouts(String programId) async =>
      programSlots[programId] ?? const [];

  @override
  Future<MyProgram?> loadMyProgram() async {
    if (myProgramError != null) throw myProgramError!;
    return myProgram;
  }

  @override
  Future<void> startProgram(String programId) async {
    if (startError != null) throw startError!;
    started.add(programId);
    final program = programs.firstWhere((p) => p.id == programId);
    final slots = programSlots[programId] ?? const [];
    myProgram = MyProgram(
      programId: program.id,
      title: program.title,
      level: program.level,
      weeks: program.weeks,
      done: 0,
      total: slots.length,
      nextWeek: slots.isEmpty ? null : slots.first.week,
      nextWorkoutId: slots.isEmpty ? null : slots.first.workout.id,
      nextTitle: slots.isEmpty ? null : slots.first.workout.title,
      available: true,
    );
  }

  @override
  Future<void> stopProgram() async {
    stops++;
    myProgram = null;
  }

  Progress progress;
  final Object? progressError;

  @override
  Future<Progress> loadProgress() async {
    if (progressError != null) throw progressError!;
    return progress;
  }

  final bool member;
  final List<Workout> workouts;
  final List<Exercise> exercises;
  final List<WorkoutRecord> history;
  Object? loadError;
  final Object? logError;
  final List<String> logged = [];
  final List<String> logIds = [];

  @override
  Future<bool> isMember() async {
    if (loadError != null) throw loadError!;
    return member;
  }

  @override
  Future<List<Workout>> loadWorkouts() async => workouts;

  @override
  Future<List<Exercise>> loadExercises(String workoutId) async => exercises;

  @override
  Future<void> logWorkout(String workoutId, {required String logId}) async {
    logIds.add(logId);
    if (logError != null) throw logError!;
    logged.add(workoutId);
  }

  @override
  Future<List<WorkoutRecord>> loadHistory() async => history;
}
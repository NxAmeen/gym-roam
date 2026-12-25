import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth/auth_service.dart';
import 'auth/sign_in_screen.dart';
import 'checkin/checkin_service.dart';
import 'config.dart';
import 'gyms/gym_service.dart';
import 'home/home_screen.dart';
import 'membership/membership_service.dart';
import 'theme.dart';
import 'workouts/workout_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  if (!AppConfig.isConfigured) {
    runApp(const MissingConfigApp());
    return;
  }

  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabasePublishableKey,
    // On a stalled connection, a screen shows its error instead of waiting.
    postgrestOptions: const PostgrestClientOptions(
      requestTimeout: Duration(seconds: 15),
      retryCount: 1,
    ),
  );
  final client = Supabase.instance.client;
  runApp(GymApp(
    authService: SupabaseAuthService(client),
    gymService: SupabaseGymService(client),
    checkInService: SupabaseCheckInService(client),
    membershipService: SupabaseMembershipService(client),
    workoutService: SupabaseWorkoutService(client),
    // A failed session refresh (no connection) must not look like signing out.
    authChanges: client.auth.onAuthStateChange
        .map((state) => state.session != null)
        .handleError((Object _) {}),
    initiallySignedIn: client.auth.currentSession != null,
  ));
}

/// Root of the app. Shows the sign-in screen or the home screen,
/// following the signed-in state.
class GymApp extends StatelessWidget {
  const GymApp({
    super.key,
    required this.authService,
    required this.gymService,
    required this.checkInService,
    required this.membershipService,
    required this.workoutService,
    required this.authChanges,
    required this.initiallySignedIn,
  });

  final AuthService authService;
  final GymService gymService;
  final CheckInService checkInService;
  final MembershipService membershipService;
  final WorkoutService workoutService;
  final Stream<bool> authChanges;
  final bool initiallySignedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: appName,
      theme: appTheme(),
      home: _SignedInGate(
        changes: authChanges,
        initiallySignedIn: initiallySignedIn,
        builder: (signedIn) => signedIn
            ? HomeScreen(
                authService: authService,
                gymService: gymService,
                checkInService: checkInService,
                membershipService: membershipService,
                workoutService: workoutService,
              )
            : SignInScreen(authService: authService),
      ),
    );
  }
}

/// Follows the signed-in state. When it ends while another screen is open (a
/// new password on another device, or a deleted account), that screen closes
/// too, so nothing personal stays on show.
class _SignedInGate extends StatefulWidget {
  const _SignedInGate({
    required this.changes,
    required this.initiallySignedIn,
    required this.builder,
  });

  final Stream<bool> changes;
  final bool initiallySignedIn;
  final Widget Function(bool signedIn) builder;

  @override
  State<_SignedInGate> createState() => _SignedInGateState();
}

class _SignedInGateState extends State<_SignedInGate> {
  late bool _signedIn = widget.initiallySignedIn;
  late final StreamSubscription<bool> _changes;

  @override
  void initState() {
    super.initState();
    _changes = widget.changes.listen(_follow);
  }

  void _follow(bool signedIn) {
    if (!mounted || signedIn == _signedIn) return;
    if (!signedIn) Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _signedIn = signedIn);
  }

  @override
  void dispose() {
    unawaited(_changes.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_signedIn);
}

/// Shown when the app was built without the Supabase settings.
class MissingConfigApp extends StatelessWidget {
  const MissingConfigApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'App is not configured. Build with SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      ),
    );
  }
}

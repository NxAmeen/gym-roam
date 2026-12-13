import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../checkin/checkin_service.dart';
import '../checkin/member_code_screen.dart';
import '../checkin/offline_desk.dart';
import '../checkin/staff_checkin_screen.dart';
import '../format.dart';
import '../gyms/gym_service.dart';
import '../gyms/gyms_screen.dart';
import '../membership/membership_screen.dart';
import '../membership/membership_service.dart';
import '../profile/profile_screen.dart';
import '../workouts/workout_service.dart';
import '../workouts/workouts_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.authService,
    required this.gymService,
    required this.checkInService,
    required this.membershipService,
    required this.workoutService,
  });

  final AuthService authService;
  final GymService gymService;
  final CheckInService checkInService;
  final MembershipService membershipService;
  final WorkoutService workoutService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<Map<String, dynamic>?> _profile = widget.authService
      .loadOwnProfile();

  // A failure only hides the streak line.
  late Future<Progress?> _progress = _loadProgress();

  Future<Progress?> _loadProgress() => widget.workoutService
      .loadProgress()
      .then<Progress?>((progress) => progress)
      .catchError((Object _) => null);

  Widget _streakLine() {
    return FutureBuilder<Progress?>(
      future: _progress,
      builder: (context, snapshot) {
        final progress = snapshot.data;
        if (progress == null) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            progress.currentStreak == 0
                ? 'Train this week to start a streak'
                : '${progress.currentStreak}-week streak',
          ),
        );
      },
    );
  }

  /// A workout may have been logged there, so the streak is asked for again.
  Future<void> _openWorkouts() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => WorkoutsScreen(workoutService: widget.workoutService),
      ),
    );
    if (!mounted) return;
    setState(() {
      _progress = _loadProgress();
    });
  }

  // A failure here only hides the staff button; the member can still check in.
  // Without a connection, the gyms remembered from last time are used.
  late final Future<List<StaffLocation>> _staffLocations =
      OfflineDesk(widget.checkInService)
          .staffLocations()
          .catchError((Object _) => const <StaffLocation>[]);

  /// Shown only to gym staff.
  Widget _staffButton() {
    return FutureBuilder<List<StaffLocation>>(
      future: _staffLocations,
      builder: (context, staff) {
        final locations = staff.data ?? const <StaffLocation>[];
        if (locations.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FilledButton.tonal(
            onPressed: () => _open(
              StaffCheckInScreen(
                checkInService: widget.checkInService,
                locations: locations,
              ),
            ),
            child: const Text('Verify a member'),
          ),
        );
      },
    );
  }

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> _editProfile() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(authService: widget.authService),
      ),
    );
    if (saved == true && mounted) _reloadProfile();
  }

  void _reloadProfile() {
    setState(() {
      _profile = widget.authService.loadOwnProfile();
    });
  }

  Future<void> _keepAccount() async {
    try {
      await widget.authService.cancelAccountDeletion();
      if (mounted) _reloadProfile();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not cancel. Try again.')),
      );
    }
  }

  /// The notice shown while deletion is pending, or null if none is.
  Widget? _deletionNotice(Map<String, dynamic> profile) {
    final requested = DateTime.tryParse(
      (profile['deletion_requested_at'] as String?) ?? '',
    );
    if (requested == null) return null;
    final due = requested.add(const Duration(days: 10));
    return Card(
      margin: const EdgeInsets.fromLTRB(24, 0, 24, 24),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Text(
              'Your account will be deleted on '
              '${formatDate(due)}.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: _keepAccount,
              child: const Text('Keep my account'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          TextButton(
            onPressed: widget.authService.signOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: Center(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: _profile,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const CircularProgressIndicator();
            }
            if (snapshot.hasError) {
              // Staff must still reach the desk screen without a connection.
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [const Text('Could not load your profile.'), _staffButton()],
              );
            }
            final profile = snapshot.data;
            if (profile == null) {
              return const Text('No profile yet.');
            }
            final name = (profile['full_name'] as String?)?.trim();
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ?_deletionNotice(profile),
                  Text(
                    (name == null || name.isEmpty)
                        ? 'Welcome'
                        : 'Welcome, $name',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  _streakLine(),
                  const SizedBox(height: 16),
                  FilledButton(
                    onPressed: () => _open(
                      MemberCodeScreen(
                        checkInService: widget.checkInService,
                        authService: widget.authService,
                        membershipService: widget.membershipService,
                      ),
                    ),
                    child: const Text('Show check-in code'),
                  ),
                  _staffButton(),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: () => _open(
                      MembershipScreen(
                        membershipService: widget.membershipService,
                      ),
                    ),
                    child: const Text('My membership'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.tonal(
                    onPressed: _openWorkouts,
                    child: const Text('Workouts'),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: _editProfile,
                    child: const Text('Edit profile'),
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            GymsScreen(gymService: widget.gymService),
                      ),
                    ),
                    child: const Text('Find gyms'),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

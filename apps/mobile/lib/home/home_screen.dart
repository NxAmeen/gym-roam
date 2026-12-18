import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../auth/consent_screen.dart';
import '../checkin/checkin_service.dart';
import '../gyms/gym_service.dart';
import '../gyms/gyms_screen.dart';
import '../membership/membership_service.dart';
import '../profile/profile_tab.dart';
import '../workouts/workout_service.dart';
import '../workouts/workouts_screen.dart';
import 'home_tab.dart';

/// The signed-in app: the bottom menu and the four places it leads to.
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
  int _tab = 0;

  /// Replaced after agreeing, so the home tab loads again with its features.
  Key _homeKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    _askForConsentIfNeeded();
  }

  /// Shows the consent screen once, after home appears, if the member has not
  /// agreed to the current wording. If the check fails (for example, no
  /// connection), home is not blocked: the server still enforces consent.
  Future<void> _askForConsentIfNeeded() async {
    ConsentStatus status;
    try {
      status = await widget.authService.consentStatus();
    } catch (_) {
      return;
    }
    if (!status.needsConsent || !mounted) return;
    final agreed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ConsentScreen(authService: widget.authService, status: status),
      ),
    );
    if (agreed == true && mounted) setState(() => _homeKey = UniqueKey());
  }

  void _select(int tab) => setState(() => _tab = tab);

  // Only the chosen tab is built, so each visit shows fresh figures.
  Widget _body() => switch (_tab) {
    1 => GymsScreen(gymService: widget.gymService),
    2 => WorkoutsScreen(workoutService: widget.workoutService),
    3 => ProfileTab(
      authService: widget.authService,
      membershipService: widget.membershipService,
      onProfileChanged: () => _select(0),
    ),
    _ => HomeTab(
      key: _homeKey,
      authService: widget.authService,
      checkInService: widget.checkInService,
      membershipService: widget.membershipService,
      workoutService: widget.workoutService,
    ),
  };

  @override
  Widget build(BuildContext context) {
    // Back leads to Home first, and only then leaves the app.
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(0);
      },
      child: Scaffold(
        body: _body(),
        bottomNavigationBar: NavigationBar(
          backgroundColor: Colors.white,
          selectedIndex: _tab,
          onDestinationSelected: _select,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.home_outlined),
              selectedIcon: Icon(Icons.home),
              label: 'Home',
            ),
            NavigationDestination(
              icon: Icon(Icons.location_on_outlined),
              selectedIcon: Icon(Icons.location_on),
              label: 'Gyms',
            ),
            NavigationDestination(
              icon: Icon(Icons.fitness_center),
              label: 'Workouts',
            ),
            NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Profile',
            ),
          ],
        ),
      ),
    );
  }
}

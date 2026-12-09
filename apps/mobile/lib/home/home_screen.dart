import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../checkin/checkin_service.dart';
import '../checkin/member_code_screen.dart';
import '../checkin/staff_checkin_screen.dart';
import '../gyms/gym_service.dart';
import '../gyms/gyms_screen.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.authService,
    required this.gymService,
    required this.checkInService,
  });

  final AuthService authService;
  final GymService gymService;
  final CheckInService checkInService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<Map<String, dynamic>?> _profile = widget.authService.loadOwnProfile();

  // A failure here only hides the staff button; the member can still check in.
  late final Future<List<StaffLocation>> _staffLocations = widget.checkInService
      .staffLocations()
      .catchError((Object _) => const <StaffLocation>[]);

  void _open(Widget screen) {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  Future<void> _editProfile() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(authService: widget.authService),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _profile = widget.authService.loadOwnProfile();
      });
    }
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
              return const Text('Could not load your profile.');
            }
            final profile = snapshot.data;
            if (profile == null) {
              return const Text('No profile yet.');
            }
            final name = (profile['full_name'] as String?)?.trim();
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  (name == null || name.isEmpty) ? 'Welcome' : 'Welcome, $name',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => _open(MemberCodeScreen(checkInService: widget.checkInService)),
                  child: const Text('Show check-in code'),
                ),
                FutureBuilder<List<StaffLocation>>(
                  future: _staffLocations,
                  builder: (context, staff) {
                    final locations = staff.data ?? const <StaffLocation>[];
                    if (locations.isEmpty) return const SizedBox.shrink();
                    return Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: FilledButton.tonal(
                        onPressed: () => _open(StaffCheckInScreen(
                          checkInService: widget.checkInService,
                          locations: locations,
                        )),
                        child: const Text('Verify a member'),
                      ),
                    );
                  },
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
                      builder: (_) => GymsScreen(gymService: widget.gymService),
                    ),
                  ),
                  child: const Text('Find gyms'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

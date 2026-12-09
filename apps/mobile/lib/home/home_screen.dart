import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../gyms/gym_service.dart';
import '../gyms/gyms_screen.dart';
import '../profile/profile_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.authService, required this.gymService});

  final AuthService authService;
  final GymService gymService;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<Map<String, dynamic>?> _profile = widget.authService.loadOwnProfile();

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

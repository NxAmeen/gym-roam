import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.authService});

  final AuthService authService;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Home'),
        actions: [
          TextButton(
            onPressed: authService.signOut,
            child: const Text('Sign out'),
          ),
        ],
      ),
      body: Center(
        child: FutureBuilder<Map<String, dynamic>?>(
          future: authService.loadOwnProfile(),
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
            return Text(
              (name == null || name.isEmpty) ? 'Welcome' : 'Welcome, $name',
              style: Theme.of(context).textTheme.headlineSmall,
            );
          },
        ),
      ),
    );
  }
}

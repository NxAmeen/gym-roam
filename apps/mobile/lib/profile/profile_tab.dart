import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';
import '../membership/membership_screen.dart';
import '../membership/membership_service.dart';
import 'profile_screen.dart';

/// The account tab: profile, membership and signing out.
class ProfileTab extends StatelessWidget {
  const ProfileTab({
    super.key,
    required this.authService,
    required this.membershipService,
    required this.onProfileChanged,
  });

  final AuthService authService;
  final MembershipService membershipService;

  /// Called after a save or a deletion request.
  final VoidCallback onProfileChanged;

  Future<void> _editProfile(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ProfileScreen(
          authService: authService,
          membershipService: membershipService,
        ),
      ),
    );
    if (saved == true && context.mounted) onProfileChanged();
  }

  /// The phone is signed out first. With no connection the server cannot be
  /// told, which is not worth an error: the session ends there when it expires.
  Future<void> _signOut() async {
    try {
      await authService.signOut();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        children: [
          ListTile(
            leading: const Icon(Icons.person_outline),
            title: const Text('Edit profile'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _editProfile(context),
          ),
          ListTile(
            leading: const Icon(Icons.card_membership_outlined),
            title: const Text('My membership'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    MembershipScreen(membershipService: membershipService),
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            onTap: _signOut,
          ),
        ],
      ),
    );
  }
}

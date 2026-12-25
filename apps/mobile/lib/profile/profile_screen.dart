import 'package:material_ui/material_ui.dart';

import '../load_failed.dart';
import '../auth/auth_service.dart';
import '../emirates.dart';
import '../membership/membership_service.dart';
import '../theme.dart';
import 'change_email_screen.dart';
import 'my_data_screen.dart';

/// Lets a member edit their own name and Emirate (both optional), and change
/// their email on its own screen.
/// Pops with true after a successful save.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.authService,
    required this.membershipService,
  });

  final AuthService authService;
  final MembershipService membershipService;

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _nameController = TextEditingController();
  String? _emirate;
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  bool _deletionPending = false;
  String? _email;
  String? _pendingEmail;
  String? _saveError;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final profile = await widget.authService.loadOwnProfile();
      if (!mounted) return;
      final emirate = profile?['emirate_of_residence'] as String?;
      final pending = await _loadPendingEmail();
      if (!mounted) return;
      setState(() {
        _email = profile?['email'] as String?;
        _pendingEmail = pending;
        _nameController.text = (profile?['full_name'] as String?) ?? '';
        _emirate = emirates.contains(emirate) ? emirate : null;
        _deletionPending = profile?['deletion_requested_at'] != null;
        _loading = false;
      });
    } catch (_) {
      // Without the current values, saving could overwrite them with blanks.
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadFailed = true;
      });
    }
  }

  /// A waiting email is a hint only, so failing to check it is not an error.
  Future<String?> _loadPendingEmail() async {
    try {
      return await widget.authService.pendingEmail();
    } catch (_) {
      return null;
    }
  }

  Future<void> _changeEmail() async {
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => ChangeEmailScreen(
          authService: widget.authService,
          currentEmail: _email,
        ),
      ),
    );
    if (sent != true) return;
    final pending = await _loadPendingEmail();
    if (mounted) setState(() => _pendingEmail = pending);
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _saveError = null;
    });
    final name = _nameController.text.trim();
    try {
      await widget.authService.updateOwnProfile(
        fullName: name.isEmpty ? null : name,
        emirate: _emirate,
      );
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = 'Could not save. Try again.';
        });
      }
    }
  }

  Future<void> _deleteAccount() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete your account?'),
        content: const Text(
          'Your account is deleted after 10 days, and you can cancel before then. '
          'After that it cannot be undone. Your membership ends, and your name '
          'and contact details are erased. Visit records are kept without them.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Go back'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete my account'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.authService.requestAccountDeletion();
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _saveError = 'Could not request deletion. Try again.';
        });
      }
      return;
    }
    // Deletion comes first, so a Stripe problem can never block it.
    var renewalStillOn = false;
    try {
      await widget.membershipService.stopRenewal();
    } catch (_) {
      renewalStillOn = true;
    }
    if (!mounted) return;
    if (renewalStillOn) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: const Icon(Icons.warning_amber_rounded, color: AppColors.tangerine),
          content: const Text(
            'Your account will be deleted, but renewal is still on. '
            'Turn it off in Manage or cancel.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Edit profile')),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_loadFailed) {
      return LoadFailed(
        'Could not load your profile.',
        onRetry: () {
          setState(() {
            _loading = true;
            _loadFailed = false;
          });
          _load();
        },
      );
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        TextFormField(
          controller: _nameController,
          maxLength: 100,
          textCapitalization: TextCapitalization.words,
          autofillHints: const [AutofillHints.name],
          decoration: const InputDecoration(labelText: 'Name'),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          initialValue: _emirate,
          // Without this a long name runs off a narrow phone.
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Emirate'),
          items: [
            for (final emirate in emirates)
              DropdownMenuItem(value: emirate, child: Text(emirate)),
          ],
          onChanged: (value) => _emirate = value,
        ),
        const SizedBox(height: 24),
        if (_saveError != null) ...[
          Text(_saveError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
        ],
        FilledButton(
          onPressed: _saving ? null : _save,
          child: const Text('Save'),
        ),
        const SizedBox(height: 32),
        Text('Email', style: Theme.of(context).textTheme.labelLarge),
        const SizedBox(height: 4),
        Text(_email ?? 'None'),
        if (_pendingEmail != null) ...[
          const SizedBox(height: 8),
          Text(
            'Waiting for you to confirm $_pendingEmail. Check that inbox for the link.',
          ),
        ],
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: _saving ? null : _changeEmail,
          child: const Text('Change email'),
        ),
        const SizedBox(height: 32),
        OutlinedButton(
          onPressed: _saving
              ? null
              : () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MyDataScreen(authService: widget.authService),
                    ),
                  ),
          child: const Text('Get a copy of my data'),
        ),
        if (!_deletionPending) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: _saving ? null : _deleteAccount,
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('Delete account'),
          ),
        ],
      ],
    );
  }
}

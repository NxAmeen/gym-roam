import 'package:material_ui/material_ui.dart';

import 'auth_service.dart';
import 'consent.dart';

/// Asks a member to agree to the current consent wording.
///
/// Pops with true once they agree. "Not now" pops with false: the member can
/// still reach their data copy, reports and deletion, while the server refuses
/// check-in codes and workouts until they agree. When this app's wording is
/// older than the server's, it asks for an update instead.
class ConsentScreen extends StatefulWidget {
  const ConsentScreen({super.key, required this.authService, required this.status});

  final AuthService authService;
  final ConsentStatus status;

  @override
  State<ConsentScreen> createState() => _ConsentScreenState();
}

class _ConsentScreenState extends State<ConsentScreen> {
  bool _ticked = false;
  bool _saving = false;
  String? _message;

  bool get _appIsCurrent => widget.status.currentVersion == consentVersion;

  Future<void> _agree() async {
    if (!_ticked) {
      setState(() => _message = 'Tick the box to agree.');
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    try {
      await widget.authService.giveConsent(consentVersion);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _message = 'Could not save. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return Scaffold(
      appBar: AppBar(title: const Text('Our terms'), automaticallyImplyLeading: false),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_appIsCurrent) ...[
            const Text('Please agree to continue using check-in and workouts.'),
            const SizedBox(height: 16),
            CheckboxListTile(
              value: _ticked,
              onChanged: _saving ? null : (value) => setState(() => _ticked = value ?? false),
              title: const Text(consentText),
              controlAffinity: ListTileControlAffinity.leading,
              contentPadding: EdgeInsets.zero,
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, style: TextStyle(color: error)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _agree,
              child: const Text('I agree'),
            ),
          ] else
            const Text('Update the app to see the new terms.'),
          const SizedBox(height: 8),
          TextButton(
            onPressed: _saving ? null : () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
        ],
      ),
    );
  }
}

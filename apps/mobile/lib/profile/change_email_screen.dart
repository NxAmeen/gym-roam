import 'package:material_ui/material_ui.dart';

import '../auth/auth_service.dart';

/// Lets a member change their sign-in email. They type their password, and a
/// link goes to the new address; nothing changes until it is clicked.
/// Pops with true once the link has been sent.
class ChangeEmailScreen extends StatefulWidget {
  const ChangeEmailScreen({
    super.key,
    required this.authService,
    required this.currentEmail,
  });

  final AuthService authService;
  final String? currentEmail;

  @override
  State<ChangeEmailScreen> createState() => _ChangeEmailScreenState();
}

const _problemText = {
  ChangeEmailProblem.wrongPassword: 'That password is not right.',
  ChangeEmailProblem.emailTaken: 'That email is used by another account.',
  ChangeEmailProblem.invalidEmail: 'Enter a valid email address.',
  ChangeEmailProblem.failed: 'Could not send the link. Try again.',
};

// A light check only. The server decides what is a real address.
final _looksLikeEmail = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

class _ChangeEmailScreenState extends State<ChangeEmailScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _sending = false;
  String? _error;
  String? _sentTo;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final email = _emailController.text.trim();
    final password = _passwordController.text;
    String? problem;
    if (!_looksLikeEmail.hasMatch(email)) {
      problem = 'Enter a valid email address.';
    } else if (email.toLowerCase() == widget.currentEmail?.toLowerCase()) {
      problem = 'That is already your email.';
    } else if (password.isEmpty) {
      problem = 'Enter your current password.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      await widget.authService.changeEmail(newEmail: email, currentPassword: password);
      if (mounted) setState(() => _sentTo = email);
    } catch (error) {
      if (!mounted) return;
      final reason = error is ChangeEmailException ? error.problem : ChangeEmailProblem.failed;
      setState(() {
        _sending = false;
        _error = _problemText[reason];
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Change email')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: _sentTo == null ? _form(context) : _sent(context),
      ),
    );
  }

  List<Widget> _form(BuildContext context) => [
        Text('Current email: ${widget.currentEmail ?? 'none'}'),
        const SizedBox(height: 16),
        TextFormField(
          controller: _emailController,
          // Emails and passwords are typed left-to-right, also in Arabic.
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'New email'),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _passwordController,
          textDirection: TextDirection.ltr,
          obscureText: true,
          autofillHints: const [AutofillHints.password],
          decoration: const InputDecoration(labelText: 'Current password'),
        ),
        const SizedBox(height: 24),
        if (_error != null) ...[
          Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          const SizedBox(height: 16),
        ],
        FilledButton(
          onPressed: _sending ? null : _send,
          child: const Text('Send confirmation link'),
        ),
      ];

  List<Widget> _sent(BuildContext context) => [
        Text(
          'Check $_sentTo and tap the link to confirm. '
          'Your email stays the same until then.',
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Done'),
        ),
      ];
}

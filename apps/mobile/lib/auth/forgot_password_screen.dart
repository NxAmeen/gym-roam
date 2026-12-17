import 'package:material_ui/material_ui.dart';

import 'auth_service.dart';

/// Resets a forgotten password with a 6-digit code sent by email.
///
/// A right code signs the member in, and the app then shows the home screen
/// underneath. This screen stays on top until the new password is saved,
/// then closes.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key, required this.authService, this.initialEmail});

  final AuthService authService;

  /// What the member had typed on the sign-in screen, if anything.
  final String? initialEmail;

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

const _problemText = {
  PasswordResetProblem.badCode: 'That code is wrong or has expired. Ask for a new one.',
  PasswordResetProblem.weakPassword: 'Choose a stronger password.',
  PasswordResetProblem.samePassword: 'Choose a password different from your old one.',
  PasswordResetProblem.tooManyRequests: 'Too many tries. Wait a minute, then try again.',
  PasswordResetProblem.failed: 'Something went wrong. Try again.',
};

/// The server's own minimum (supabase/config.jsonc), checked here first.
const _minimumLength = 8;

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  late final _emailController = TextEditingController(text: widget.initialEmail?.trim());
  final _codeController = TextEditingController();
  final _passwordController = TextEditingController();
  final _againController = TextEditingController();
  String? _sentTo;
  bool _codeAccepted = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _emailController.dispose();
    _codeController.dispose();
    _passwordController.dispose();
    _againController.dispose();
    super.dispose();
  }

  String _messageFor(Object error) =>
      _problemText[error is PasswordResetException ? error.problem : PasswordResetProblem.failed]!;

  Future<void> _sendCode() async {
    final email = _sentTo ?? _emailController.text.trim();
    if (!email.contains('@')) {
      setState(() => _error = 'Enter a valid email');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.authService.sendPasswordResetCode(email: email);
      if (mounted) setState(() => _sentTo = email);
    } catch (error) {
      if (mounted) setState(() => _error = _messageFor(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _setPassword() async {
    final code = _codeController.text.trim();
    final password = _passwordController.text;
    String? problem;
    if (!_codeAccepted && !RegExp(r'^\d{6}$').hasMatch(code)) {
      problem = 'Enter the 6-digit code from the email.';
    } else if (password.length < _minimumLength) {
      problem = 'Use at least $_minimumLength characters.';
    } else if (password != _againController.text) {
      problem = 'The two passwords do not match.';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!_codeAccepted) {
        await widget.authService.verifyPasswordResetCode(email: _sentTo!, code: code);
        // Signed in now: a failed save below must not ask for the code again.
        if (mounted) setState(() => _codeAccepted = true);
      }
      await widget.authService.setNewPassword(password: password);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = _messageFor(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_sentTo == null) ..._askForEmail() else ..._askForCode(),
          if (_error != null) ...[
            const SizedBox(height: 16),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ],
        ],
      ),
    );
  }

  List<Widget> _askForEmail() => [
        const Text('We will email you a 6-digit code to set a new password.'),
        const SizedBox(height: 16),
        TextFormField(
          controller: _emailController,
          // Emails and passwords are typed left-to-right, also in Arabic.
          textDirection: TextDirection.ltr,
          keyboardType: TextInputType.emailAddress,
          autocorrect: false,
          autofillHints: const [AutofillHints.email],
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _sendCode,
          child: const Text('Send code'),
        ),
      ];

  List<Widget> _askForCode() => [
        Text('If an account uses $_sentTo, we sent it a 6-digit code.'),
        const SizedBox(height: 16),
        if (!_codeAccepted) ...[
          TextFormField(
            controller: _codeController,
            textDirection: TextDirection.ltr,
            keyboardType: TextInputType.number,
            autofillHints: const [AutofillHints.oneTimeCode],
            // No length limit: a pasted code with spaces is trimmed instead.
            decoration: const InputDecoration(labelText: 'Code'),
          ),
          const SizedBox(height: 8),
        ],
        TextFormField(
          controller: _passwordController,
          textDirection: TextDirection.ltr,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          decoration: const InputDecoration(labelText: 'New password'),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _againController,
          textDirection: TextDirection.ltr,
          obscureText: true,
          autofillHints: const [AutofillHints.newPassword],
          decoration: const InputDecoration(labelText: 'New password again'),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: _busy ? null : _setPassword,
          child: const Text('Set new password'),
        ),
        if (!_codeAccepted) ...[
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : _sendCode,
            child: const Text('Send a new code'),
          ),
        ],
      ];
}

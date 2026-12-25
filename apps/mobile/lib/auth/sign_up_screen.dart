import 'package:material_ui/material_ui.dart';

import '../emirates.dart';
import 'auth_service.dart';
import 'consent.dart';

/// Creates a member account. Name and Emirate are optional.
/// Closes itself on success, so the home screen underneath shows.
class SignUpScreen extends StatefulWidget {
  const SignUpScreen({super.key, required this.authService});

  final AuthService authService;

  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  String? _emirate;
  bool _busy = false;
  String? _error;

  /// The account exists but nobody is signed in: the server wants the email
  /// confirmed first.
  bool _needsConfirmation = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final name = _nameController.text.trim();
    try {
      final signedIn = await widget.authService.signUp(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        fullName: name.isEmpty ? null : name,
        emirate: _emirate,
        consentVersion: consentVersion,
      );
      if (!mounted) return;
      if (signedIn) {
        Navigator.of(context).pop();
      } else {
        setState(() {
          _busy = false;
          _needsConfirmation = true;
        });
      }
    } on AuthOffline {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = 'No connection. Try again.';
        });
      }
    } catch (_) {
      // Keep the message generic. Do not show the server's error.
      if (mounted) {
        setState(() {
          _busy = false;
          _error =
              'Could not create the account. Check your details, or try signing in.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    if (_needsConfirmation) {
      return Scaffold(
        appBar: AppBar(title: const Text('Create account')),
        body: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Check your email to confirm your account, then sign in.',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Back to sign in'),
              ),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Create account')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _emailController,
                // Emails and passwords are typed left-to-right, also in Arabic.
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: const InputDecoration(labelText: 'Email'),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Enter your email';
                  if (!text.contains('@')) return 'Enter a valid email';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passwordController,
                // Emails and passwords are typed left-to-right, also in Arabic.
                textDirection: TextDirection.ltr,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: const InputDecoration(labelText: 'Password'),
                validator: (value) => (value ?? '').length < 8
                    ? 'Use at least 8 characters'
                    : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                maxLength: 100,
                textCapitalization: TextCapitalization.words,
                autofillHints: const [AutofillHints.name],
                decoration:
                    const InputDecoration(labelText: 'Name (optional)'),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _emirate,
                // Without this a long name runs off a narrow phone.
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'Emirate (optional)'),
                items: [
                  for (final emirate in emirates)
                    DropdownMenuItem(value: emirate, child: Text(emirate)),
                ],
                onChanged: (value) => _emirate = value,
              ),
              const SizedBox(height: 16),
              FormField<bool>(
                initialValue: false,
                validator: (value) =>
                    value == true ? null : 'Tick the box to continue',
                builder: (field) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CheckboxListTile(
                      value: field.value,
                      onChanged: (value) => field.didChange(value),
                      title: const Text(consentText),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: EdgeInsets.zero,
                    ),
                    if (field.errorText != null)
                      Text(field.errorText!,
                          style: TextStyle(color: errorColor)),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: errorColor)),
                const SizedBox(height: 16),
              ],
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: const Text('Create account'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

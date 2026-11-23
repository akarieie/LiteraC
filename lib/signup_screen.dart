import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth.dart';
import 'domain.dart';
import 'auth_layout.dart';

class SignUpScreen extends StatefulWidget {
  const SignUpScreen({
    super.key,
    required this.repository,
    this.finishProfile = false,
  });
  final ReadingRepository repository;
  final bool finishProfile;
  @override
  State<SignUpScreen> createState() => _SignUpScreenState();
}

class _SignUpScreenState extends State<SignUpScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  UserRole _role = UserRole.student;
  bool _busy = false, _obscure = true;
  late bool _finishing = widget.finishProfile;
  String? _error;
  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || widget.repository.isDemo || !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = _finishing
          ? await widget.repository.completeProfile(_name.text.trim(), _role)
          : await widget.repository.signUp(
              _name.text.trim(),
              _email.text.trim(),
              _password.text,
              _role,
            );
      if (!mounted) return;
      if (!_finishing) TextInput.finishAutofillContext(shouldSave: true);
      Navigator.pop(context, user);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        if (e is AuthenticationFailure && e.code == 'profile-incomplete') {
          _finishing = true;
          _password.clear();
          _confirm.clear();
        }
        _error = authenticationMessage(e);
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AuthLayout(
      title: _finishing ? 'Finish profile' : 'Sign up',
      onBack: _busy ? null : () => Navigator.pop(context),
      child: AutofillGroup(
        onDisposeAction: AutofillContextAction.cancel,
        child: Form(
          key: _form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_finishing) ...[
                const Text(
                  'Choose your name and account type to finish setting up your workspace.',
                ),
                const SizedBox(height: 16),
              ],
              TextFormField(
                key: const Key('signup-name'),
                controller: _name,
                enabled: !_busy,
                validator: validateDisplayName,
                autofillHints: const [AutofillHints.name],
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Your name'),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<UserRole>(
                isExpanded: true,
                key: const Key('signup-role'),
                initialValue: _role,
                decoration: const InputDecoration(labelText: 'Account type'),
                items: const [
                  DropdownMenuItem(
                    value: UserRole.student,
                    child: Text('Student'),
                  ),
                  DropdownMenuItem(
                    value: UserRole.teacher,
                    child: Text('Teacher'),
                  ),
                ],
                onChanged: _busy
                    ? null
                    : (role) => setState(() => _role = role!),
              ),
              const SizedBox(height: 8),
              const Text(
                'Choose carefully. Your account type cannot be changed in the app.',
              ),
              if (!_finishing) ...[
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('signup-email'),
                  controller: _email,
                  enabled: !_busy,
                  validator: validateEmail,
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.newUsername],
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Email address'),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('signup-password'),
                  controller: _password,
                  enabled: !_busy,
                  validator: validateRegistrationPassword,
                  obscureText: _obscure,
                  autofillHints: const [AutofillHints.newPassword],
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(
                    labelText: 'Password',
                    helperText: 'At least 8 characters',
                    suffixIcon: IconButton(
                      tooltip: _obscure ? 'Show password' : 'Hide password',
                      onPressed: _busy
                          ? null
                          : () => setState(() => _obscure = !_obscure),
                      icon: Icon(
                        _obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const Key('signup-confirm'),
                  controller: _confirm,
                  enabled: !_busy,
                  obscureText: _obscure,
                  autocorrect: false,
                  enableSuggestions: false,
                  validator: (value) =>
                      value != _password.text || (value?.isEmpty ?? true)
                      ? 'Passwords must match.'
                      : null,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => _submit(),
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                ),
              ],
              if (widget.repository.isDemo) ...[
                const SizedBox(height: 16),
                const Text(
                  'Demo mode. Account creation is available in the connected app only.',
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                onPressed: _busy || widget.repository.isDemo ? null : _submit,
                child: Text(
                  _busy
                      ? 'Saving your account…'
                      : _finishing
                      ? 'Finish setup'
                      : 'Create account',
                ),
              ),
              const SizedBox(height: 16),
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: authInk,
                  side: const BorderSide(color: authInk),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _busy ? null : () => Navigator.pop(context),
                child: const Text('Back to sign in'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

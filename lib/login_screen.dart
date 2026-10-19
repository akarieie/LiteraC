import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'auth.dart';
import 'domain.dart';
import 'screens.dart';
import 'signup_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.repository});
  final ReadingRepository repository;
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false, _restoring = true, _obscure = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _restoreSession();
  }

  Future<void> _restoreSession() async {
    try {
      final user = await widget.repository.currentUser();
      if (!mounted) return;
      setState(() => _restoring = false);
      if (user != null) await _openWorkspace(user);
    } catch (e) {
      if (e is AuthenticationFailure && e.code == 'account-not-provisioned') {
        if (mounted) {
          setState(() => _restoring = false);
          await _register(finishProfile: true);
        }
        return;
      }
      // Do not route an account whose school profile could not be verified.
      try {
        await widget.repository.signOut();
      } catch (_) {
        // The original session/profile failure is shown below.
      }
      if (mounted) {
        setState(() {
          _restoring = false;
          _error = authenticationMessage(e);
        });
      }
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  void _clearError(String _) {
    if (_error != null) setState(() => _error = null);
  }

  void _fillDemo(String email) {
    if (_busy || _restoring) return;
    _form.currentState?.reset();
    _email.text = email;
    _password.text = DemoAccounts.password;
    setState(() {
      _error = null;
      _obscure = true;
    });
  }

  Future<void> _openWorkspace(ReaderUser user) async {
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => HomeScreen(repository: widget.repository, user: user),
      ),
    );
    // Home signs out explicitly; ordinary Back navigation never signs out.
    if (mounted) {
      setState(() {
        _password.clear();
        _obscure = true;
      });
    }
  }

  Future<void> _signIn() async {
    if (_busy || _restoring || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    ReaderUser user;
    try {
      user = await widget.repository.signIn(_email.text.trim(), _password.text);
    } catch (e) {
      if (e is AuthenticationFailure && e.code == 'account-not-provisioned') {
        if (mounted) {
          setState(() => _busy = false);
          await _register(finishProfile: true);
        }
        return;
      }
      if (mounted) {
        setState(() {
          _busy = false;
          _error = authenticationMessage(e);
        });
      }
      return;
    }
    if (!mounted) return;
    if (!widget.repository.isDemo) {
      TextInput.finishAutofillContext(shouldSave: true);
    }
    setState(() => _busy = false);
    try {
      await _openWorkspace(user);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not finish signing out. Please try again.',
        );
      }
    }
  }

  Future<void> _register({bool finishProfile = false}) async {
    if (_busy || _restoring) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await Navigator.push<ReaderUser>(
        context,
        MaterialPageRoute(
          builder: (_) => SignUpScreen(
            repository: widget.repository,
            finishProfile: finishProfile,
          ),
        ),
      );
      if (!mounted) return;
      if (user != null) {
        await _openWorkspace(user);
      } else {
        await widget.repository.signOut();
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Could not finish account setup. Please try again.',
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _password.clear();
        });
      }
    }
  }

  Future<void> _resetPassword() async {
    if (_busy || _restoring) return;
    FocusScope.of(context).unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => ResetPasswordScreen(
          repository: widget.repository,
          initialEmail: _email.text.trim(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Icon(Icons.auto_stories_rounded, size: 30),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Reading Circle',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          Text(
                            'For Grades 7–10',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 32),
                Text(
                  'Welcome back.',
                  style: Theme.of(context).textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Your next chapter starts here. Sign in to continue.',
                ),
                const SizedBox(height: 24),
                if (_restoring)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Column(
                      children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 12),
                        Text('Checking your session…'),
                      ],
                    ),
                  )
                else
                  AutofillGroup(
                    onDisposeAction: AutofillContextAction.cancel,
                    child: Form(
                      key: _form,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          TextFormField(
                            key: const Key('login-email'),
                            controller: _email,
                            enabled: !_busy,
                            validator: validateEmail,
                            onChanged: _clearError,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [
                              AutofillHints.username,
                              AutofillHints.email,
                            ],
                            autocorrect: false,
                            enableSuggestions: false,
                            decoration: const InputDecoration(
                              labelText: 'Email address',
                              hintText: 'Your school account email',
                              prefixIcon: Icon(Icons.mail_outline),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            key: const Key('login-password'),
                            controller: _password,
                            enabled: !_busy,
                            validator: validatePassword,
                            onChanged: _clearError,
                            obscureText: _obscure,
                            autocorrect: false,
                            enableSuggestions: false,
                            autofillHints: const [AutofillHints.password],
                            textInputAction: TextInputAction.done,
                            onFieldSubmitted: (_) => _signIn(),
                            decoration: InputDecoration(
                              labelText: 'Password',
                              prefixIcon: const Icon(Icons.lock_outline),
                              suffixIcon: IconButton(
                                tooltip: _obscure
                                    ? 'Show password'
                                    : 'Hide password',
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          setState(() => _obscure = !_obscure),
                                icon: Icon(
                                  _obscure
                                      ? Icons.visibility_outlined
                                      : Icons.visibility_off_outlined,
                                ),
                              ),
                            ),
                          ),
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton(
                              onPressed: _busy ? null : _resetPassword,
                              child: const Text('Forgot password?'),
                            ),
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 16),
                              child: AuthNotice(text: _error!, isError: true),
                            ),
                          FilledButton(
                            onPressed: _busy ? null : _signIn,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            child: _busy
                                ? const Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      ),
                                      SizedBox(width: 12),
                                      Text('Signing in…'),
                                    ],
                                  )
                                : const Text('Sign in'),
                          ),
                          TextButton(
                            onPressed: _busy ? null : _register,
                            child: const Text('Create an account'),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Sign in or create a student or teacher account. Your account opens the matching workspace.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  ),
                if (widget.repository.isDemo && !_restoring) ...[
                  const SizedBox(height: 24),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              const Icon(Icons.science_outlined, size: 20),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Try a sample account',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'DEMO MODE • No real school accounts. Sample data resets when the app restarts.',
                          ),
                          const SizedBox(height: 12),
                          const SelectableText(
                            'Student: student@readingcircle.demo\nTeacher: teacher@readingcircle.demo\nPassword for both: ReadDemo123!',
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          _fillDemo(DemoAccounts.studentEmail),
                                child: const Text('Fill student account'),
                              ),
                              OutlinedButton(
                                onPressed: _busy
                                    ? null
                                    : () =>
                                          _fillDemo(DemoAccounts.teacherEmail),
                                child: const Text('Fill teacher account'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class AuthNotice extends StatelessWidget {
  const AuthNotice({super.key, required this.text, this.isError = false});
  final String text;
  final bool isError;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isError
            ? Theme.of(context).colorScheme.errorContainer
            : Theme.of(context).colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(isError ? Icons.error_outline : Icons.info_outline, size: 20),
          const SizedBox(width: 10),
          Expanded(child: Text(text)),
        ],
      ),
    ),
  );
}

class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({
    super.key,
    required this.repository,
    this.initialEmail = '',
  });
  final ReadingRepository repository;
  final String initialEmail;
  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  bool _busy = false, _sent = false;
  String? _error;
  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_busy ||
        _sent ||
        widget.repository.isDemo ||
        !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.sendPasswordReset(_email.text.trim());
      if (mounted) setState(() => _sent = true);
    } catch (e) {
      if (mounted) {
        setState(() => _error = authenticationMessage(e, resetting: true));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('Reset password')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.mark_email_read_outlined,
                    size: 56,
                    color: Color(0xFF205B52),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    _sent ? 'Check your inbox' : 'Let’s get you back in.',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 12),
                  if (_sent) ...[
                    const AuthNotice(
                      text:
                          'If an account exists for this email, you will receive password reset instructions. Check your spam folder too.',
                    ),
                    const SizedBox(height: 20),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Back to sign in'),
                    ),
                  ] else ...[
                    const Text(
                      'Enter your school account email to request password reset instructions.',
                    ),
                    const SizedBox(height: 20),
                    Form(
                      key: _form,
                      child: TextFormField(
                        key: const Key('reset-email'),
                        controller: _email,
                        enabled: !_busy,
                        validator: validateEmail,
                        keyboardType: TextInputType.emailAddress,
                        textInputAction: TextInputAction.done,
                        onFieldSubmitted: (_) => _send(),
                        autofillHints: const [AutofillHints.email],
                        autocorrect: false,
                        decoration: const InputDecoration(
                          labelText: 'Email address',
                          prefixIcon: Icon(Icons.mail_outline),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (widget.repository.isDemo)
                      const AuthNotice(
                        text:
                            'Password reset emails are not sent in demo mode. Use the sample password shown on the sign-in screen.',
                      ),
                    if (_error != null)
                      AuthNotice(text: _error!, isError: true),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy || widget.repository.isDemo
                          ? null
                          : _send,
                      child: Text(
                        _busy ? 'Requesting reset…' : 'Send reset instructions',
                      ),
                    ),
                    TextButton(
                      onPressed: _busy ? null : () => Navigator.pop(context),
                      child: const Text('Back to sign in'),
                    ),
                  ],
                  const SizedBox(height: 20),
                  const Text(
                    'Need an account? Return to sign in and choose Create an account. If you no longer have access to your email, contact your school.',
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

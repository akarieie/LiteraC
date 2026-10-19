import 'package:flutter/material.dart';
import 'auth.dart';
import 'domain.dart';

Future<bool> confirmLogout(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out of Reading Circle?'),
        content: const Text(
          'Your saved activities will be here when you sign in again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Stay signed in'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Log out'),
          ),
        ],
      ),
    ) ??
    false;

class AccountScreen extends StatefulWidget {
  const AccountScreen({
    super.key,
    required this.repository,
    required this.user,
    required this.onProfileChanged,
  });
  final ReadingRepository repository;
  final ReaderUser user;
  final ValueChanged<ReaderUser> onProfileChanged;
  @override
  State<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends State<AccountScreen> {
  final _form = GlobalKey<FormState>();
  late ReaderUser _user = widget.user;
  late final _name = TextEditingController(text: _user.name);
  bool _busy = false;
  String? _notice;
  bool _failed = false;
  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || !_form.currentState!.validate()) {
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      final user = await widget.repository.updateDisplayName(_name.text.trim());
      if (!mounted) {
        return;
      }
      setState(() {
        _user = user;
        _name.text = user.name;
        _notice = 'Your profile has been updated.';
        _failed = false;
      });
      widget.onProfileChanged(user);
    } catch (_) {
      if (mounted) {
        setState(() {
          _notice =
              'Could not save your profile. Check your connection and try again.';
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _resetPassword() async {
    if (_busy || widget.repository.isDemo || _user.email.isEmpty) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset your password?'),
        content: Text('Send password reset instructions to ${_user.email}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Send instructions'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      await widget.repository.sendPasswordReset(_user.email);
      if (mounted) {
        setState(() {
          _notice =
              'If this account can receive reset emails, instructions will arrive shortly. Check your spam folder too.';
          _failed = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _notice = 'Could not request a reset. Please try again.';
          _failed = true;
        });
      }
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: Scaffold(
      appBar: AppBar(title: const Text('My account')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Center(
            child: CircleAvatar(
              radius: 38,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              child: Text(
                (_user.name.trim().isEmpty
                    ? 'R'
                    : _user.name.characters.first.toUpperCase()),
                style: const TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            _user.name,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 6),
          Text(
            _user.role == UserRole.teacher
                ? 'Teacher account'
                : 'Student account',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 28),
          Text(
            'PERSONAL DETAILS',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Form(
                    key: _form,
                    child: TextFormField(
                      key: const Key('account-name'),
                      controller: _name,
                      enabled: !_busy,
                      validator: validateDisplayName,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                      ),
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _save(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.alternate_email),
                    title: const Text('Email address'),
                    subtitle: SelectableText(
                      _user.email.isEmpty
                          ? 'Not available for this account'
                          : _user.email,
                    ),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.check),
                    label: Text(_busy ? 'Please wait…' : 'Save changes'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'SIGN-IN & SECURITY',
            style: Theme.of(context).textTheme.labelMedium,
          ),
          const SizedBox(height: 12),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.lock_reset_outlined),
                  title: const Text('Reset password'),
                  subtitle: Text(
                    widget.repository.isDemo
                        ? 'Available in the connected app'
                        : 'Get a secure link by email',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap:
                      _busy || widget.repository.isDemo || _user.email.isEmpty
                      ? null
                      : _resetPassword,
                ),
                const Divider(height: 1, indent: 20, endIndent: 20),
                ListTile(
                  leading: const Icon(Icons.badge_outlined),
                  title: const Text('Account type'),
                  subtitle: Text(
                    _user.role == UserRole.teacher
                        ? 'Teacher • Manages own classes'
                        : 'Student • Joins teacher-approved classes',
                  ),
                ),
              ],
            ),
          ),
          if (_notice != null)
            Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  _notice!,
                  style: TextStyle(
                    color: _failed
                        ? Theme.of(context).colorScheme.error
                        : Theme.of(context).colorScheme.primary,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 28),
          OutlinedButton.icon(
            onPressed: _busy
                ? null
                : () async {
                    if (await confirmLogout(context) && context.mounted) {
                      Navigator.pop(context, true);
                    }
                  },
            icon: const Icon(Icons.logout),
            label: const Text('Log out'),
          ),
          const SizedBox(height: 12),
          const Text(
            'Your account type stays the same. Ask your school for help if you chose the wrong type.',
            textAlign: TextAlign.center,
          ),
        ],
      ),
    ),
  );
}

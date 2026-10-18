/// Expected authentication failures, without exposing provider exception text.
class AuthenticationFailure implements Exception {
  const AuthenticationFailure(this.code);
  final String code;
}

class DemoAccounts {
  static const studentEmail = 'student@readingcircle.demo';
  static const teacherEmail = 'teacher@readingcircle.demo';
  static const password = 'ReadDemo123!';
}

String? validateEmail(String? value) {
  final email = value?.trim() ?? '';
  if (email.isEmpty) return 'Enter your email address.';
  if (email.length > 254 ||
      !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email)) {
    return 'Enter a valid email address.';
  }
  return null;
}

String? validatePassword(String? value) =>
    value == null || value.isEmpty ? 'Enter your password.' : null;

String authenticationMessage(Object error, {bool resetting = false}) {
  final code = error is AuthenticationFailure ? error.code : 'unknown';
  return switch (code) {
    'invalid-credential' ||
    'wrong-password' ||
    'user-not-found' => 'The email or password is incorrect. Please try again.',
    'invalid-email' => 'Enter a valid email address.',
    'network-request-failed' || 'unavailable' =>
      'Could not connect. Check your internet connection and try again.',
    'too-many-requests' =>
      'Too many attempts. Please wait a while and try again.',
    'user-disabled' =>
      'This account is disabled. Contact your school for help.',
    'account-not-provisioned' =>
      'Your school account is not ready. Contact your teacher or administrator.',
    'operation-not-allowed' =>
      'School sign-in is not enabled yet. Contact your administrator.',
    'demo-mode' => 'Password reset emails are not sent in demo mode.',
    _ =>
      resetting
          ? 'Could not request a reset. Please try again or contact your school.'
          : 'Could not sign in. Please try again or contact your school.',
  };
}

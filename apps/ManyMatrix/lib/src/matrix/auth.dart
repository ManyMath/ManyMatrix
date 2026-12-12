import 'matrix_display.dart';

/// Authentication state machine for the app shell.
sealed class AuthState {
  const AuthState();
}

/// Startup: a persisted session may exist and is being restored.
class AuthRestoring extends AuthState {
  const AuthRestoring();
}

/// Logged out. [error] carries a user-facing message from a failed sign-in.
class AuthUnauthenticated extends AuthState {
  const AuthUnauthenticated([this.error]);

  final String? error;
}

/// A saved account exists, but the session needs user action before it can be
/// used again.
sealed class AuthRecoveryNeeded extends AuthState {
  const AuthRecoveryNeeded({
    required this.accountId,
    required this.label,
    required this.homeserverUrl,
    required this.message,
    this.userId,
  });

  final String accountId;
  final String label;
  final String homeserverUrl;
  final String? userId;
  final String message;

  String get suggestedUsername {
    final candidate = userId ?? label;
    if (candidate.startsWith('@')) {
      final colon = candidate.indexOf(':');
      if (colon > 1) return candidate.substring(1, colon);
    }
    return candidate.startsWith('@') ? candidate.substring(1) : candidate;
  }
}

/// The saved access/refresh tokens are no longer accepted. Password sign-in is
/// required, but the saved account and homeserver should remain available.
class AuthNeedsReauth extends AuthRecoveryNeeded {
  const AuthNeedsReauth({
    required super.accountId,
    required super.label,
    required super.homeserverUrl,
    required super.message,
    super.userId,
  });
}

/// The session may still be valid, but restore/sync failed for a recoverable
/// reason such as network or bridge failure.
class AuthNeedsReconnect extends AuthRecoveryNeeded {
  const AuthNeedsReconnect({
    required super.accountId,
    required super.label,
    required super.homeserverUrl,
    required super.message,
    super.userId,
  });
}

/// A sign-in request is in flight.
class AuthAuthenticating extends AuthState {
  const AuthAuthenticating();
}

/// Signed in as [userId]; background sync is running.
class AuthAuthenticated extends AuthState {
  const AuthAuthenticated(this.userId);

  final String userId;
}

/// Maps raw bridge/login failures onto something a person can act on.
/// A short message for a failed account creation.
String friendlySignUpError(Object error) {
  final lower = error.toString().toLowerCase();
  if (lower.contains('m_user_in_use')) {
    return 'That username is taken. Try another.';
  }
  if (lower.contains('m_invalid_username')) {
    return 'Usernames can use lowercase letters, digits and . _ = - / only.';
  }
  if (lower.contains('m_weak_password')) {
    return 'Choose a longer or less common password.';
  }
  if (lower.contains('m_forbidden')) {
    return lower.contains('token')
        ? 'The registration token was not accepted.'
        : 'This homeserver does not let new accounts sign up here.';
  }
  final signIn = friendlyLoginError(error);
  return signIn.startsWith('Sign-in failed: ')
      ? matrixErrorText(error)
      : signIn;
}

String friendlyLoginError(Object error) {
  final raw = error.toString();
  final lower = raw.toLowerCase();
  if (lower.contains('m_forbidden') ||
      lower.contains('invalid password') ||
      lower.contains('invalid username')) {
    return 'Incorrect username or password.';
  }
  if (lower.contains('m_user_deactivated')) {
    return 'This account has been deactivated.';
  }
  if (lower.contains('m_limit_exceeded') || lower.contains('rate limit')) {
    return 'Too many attempts. Wait a moment and try again.';
  }
  if (lower.contains('manymatrix web worker') ||
      lower.contains('manymatrix_worker.js') ||
      lower.contains('application/wasm') ||
      lower.contains('wasm runtime')) {
    return 'ManyMatrix could not start in this browser. Reload the page and '
        'try again.';
  }
  if (lower.contains('mixed content')) {
    return 'This HTTPS page cannot connect to an HTTP homeserver. Use the '
        'homeserver\'s HTTPS URL.';
  }
  if (lower.contains('cors') ||
      lower.contains('cross-origin') ||
      lower.contains('access-control') ||
      lower.contains('failed to fetch')) {
    return 'Could not reach the homeserver from this browser. Check the '
        'address and your connection.';
  }
  if (lower.contains('dns') ||
      lower.contains('error sending request') ||
      lower.contains('connection refused') ||
      lower.contains('connection reset') ||
      lower.contains('timed out') ||
      lower.contains('network') ||
      lower.contains('failed to lookup') ||
      lower.contains('relative url without a base') ||
      lower.contains('invalid url')) {
    return 'Could not reach the homeserver. Check the URL and your '
        'connection.';
  }
  return 'Sign-in failed: ${matrixErrorText(error)}';
}

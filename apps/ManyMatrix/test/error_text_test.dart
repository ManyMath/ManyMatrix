import 'package:flutter_test/flutter_test.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/matrix/auth.dart';
import 'package:manymatrix_app/src/matrix/matrix_display.dart';

void main() {
  test('shows the homeserver message without class names or wrappers', () {
    expect(
      matrixErrorText(
        ManyMatrixSdkException(
          'matrix SDK error: the server returned an error: '
          '[404 / M_NOT_FOUND] M_NOT_FOUND: Room with alias not found.',
        ),
      ),
      'Room with alias not found.',
    );
    expect(
      matrixErrorText(
        ManyMatrixSdkException(
          'matrix SDK error: the server returned an error: '
          '[403 / M_FORBIDDEN] You are not invited to this room.',
        ),
      ),
      'You are not invited to this room.',
    );
  });

  test('keeps the error code when the homeserver sent no message', () {
    expect(
      matrixErrorText(
        ManyMatrixSdkException(
          'matrix SDK error: the server returned an error: '
          '[429 / M_LIMIT_EXCEEDED] ',
        ),
      ),
      'M_LIMIT_EXCEEDED',
    );
  });

  test('a request that never left reads as an unreachable homeserver', () {
    for (final message in const <String>[
      'HTTP error: error sending request',
      'matrix SDK error: error sending request for url (http://h/_matrix)',
    ]) {
      expect(
        matrixErrorText(ManyMatrixSdkException(message)),
        'Could not reach the homeserver. Check your connection.',
      );
    }
  });

  test('leaves other errors as they are', () {
    expect(matrixErrorText(StateError('boom')), 'Bad state: boom');
    expect(
      matrixErrorText(ManyMatrixStorageException('store is locked')),
      'store is locked',
    );
  });

  test('a request that never reached the homeserver reads as unreachable', () {
    expect(
      friendlyLoginError(
        ManyMatrixSdkException('matrix SDK error: error sending request'),
      ),
      'Could not reach the homeserver. Check the URL and your connection.',
    );
  });

  test('an unrecognised sign-in failure omits the exception class', () {
    expect(
      friendlyLoginError(
        ManyMatrixSdkException('matrix SDK error: unexpected response'),
      ),
      'Sign-in failed: unexpected response',
    );
  });

  test('sign-up failures read plainly', () {
    expect(
      friendlySignUpError(
        ManyMatrixSdkException(
          'matrix SDK error: the server returned an error: '
          '[403 / M_FORBIDDEN] M_FORBIDDEN: Registration has been disabled.',
        ),
      ),
      'This homeserver does not let new accounts sign up here.',
    );
    expect(
      friendlySignUpError(
        ManyMatrixSdkException(
          'This homeserver needs a registration token to create an account.',
        ),
      ),
      'This homeserver needs a registration token to create an account.',
    );
    expect(
      friendlySignUpError(
        ManyMatrixSdkException(
          'matrix SDK error: the server returned an error: '
          '[400 / M_INVALID_USERNAME] M_INVALID_USERNAME: bad.',
        ),
      ),
      'Usernames can use lowercase letters, digits and . _ = - / only.',
    );
  });
}

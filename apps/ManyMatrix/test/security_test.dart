import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/matrix/bridge_service.dart';
import 'package:manymatrix_app/src/matrix/providers.dart';
import 'package:manymatrix_app/src/security/verification.dart';
import 'package:manymatrix_app/src/security/security_page.dart';
import 'package:manyui/manyui.dart';

const _me = '@ada:example.org';

const _emojis = <SasEmoji>[
  SasEmoji(symbol: '🐶', description: 'Dog'),
  SasEmoji(symbol: '🔑', description: 'Key'),
  SasEmoji(symbol: '🌵', description: 'Cactus'),
  SasEmoji(symbol: '🎸', description: 'Guitar'),
  SasEmoji(symbol: '⚓', description: 'Anchor'),
  SasEmoji(symbol: '🍄', description: 'Mushroom'),
  SasEmoji(symbol: '🚲', description: 'Bicycle'),
];

class _FakeSecurityService implements MatrixService, SecurityService {
  _FakeSecurityService(this.overview);

  SecurityOverview overview;
  bool wantsPassword = false;
  String? passwordGiven;
  String recoveryKey = 'EsTj 3yST y93F SLpB';
  List<IncomingVerification> incoming = <IncomingVerification>[];
  VerificationStatus status = const VerificationStatus(
    state: 'waiting',
    weStarted: true,
  );
  final List<String> calls = <String>[];

  @override
  String? get currentUserId => _me;

  @override
  Future<SecurityOverview> securityOverview() async => overview;

  @override
  Future<String> setUpKeyBackup({String? password}) async {
    calls.add('setUpKeyBackup');
    if (wantsPassword && password == null) {
      throw ManyMatrixSdkException(
        'The homeserver asks for your password to set up verification.',
        details: <String, dynamic>{'reason': 'password_required'},
      );
    }
    passwordGiven = password;
    overview = SecurityOverview(
      keyBackup: 'on',
      crossSigning: 'ready',
      thisSessionVerified: true,
      sessions: overview.sessions,
    );
    return recoveryKey;
  }

  @override
  Future<void> restoreKeyBackup(String key) async {
    calls.add('restoreKeyBackup');
    if (key != recoveryKey) {
      throw ManyMatrixSdkException('restore key backup failed: bad key');
    }
    overview = SecurityOverview(
      keyBackup: 'on',
      crossSigning: 'ready',
      thisSessionVerified: true,
      sessions: overview.sessions,
    );
  }

  @override
  Future<List<IncomingVerification>> incomingVerifications() async => incoming;

  @override
  Future<String> requestSessionVerification(String deviceId) async {
    calls.add('request $deviceId');
    return 'flow-1';
  }

  @override
  Future<VerificationStatus> verificationStatus(
    String userId,
    String flowId,
  ) async => status;

  @override
  Future<void> acceptVerification(String userId, String flowId) async {
    calls.add('accept $flowId');
    incoming = <IncomingVerification>[];
  }

  @override
  Future<void> startEmojiComparison(String userId, String flowId) async =>
      calls.add('startEmojis');

  @override
  Future<void> acceptEmojiComparison(String userId, String flowId) async =>
      calls.add('acceptEmojis');

  @override
  Future<void> confirmEmojiMatch(String userId, String flowId) async {
    calls.add('match');
    status = const VerificationStatus(state: 'confirmed', weStarted: true);
  }

  @override
  Future<void> reportEmojiMismatch(String userId, String flowId) async {
    calls.add('mismatch');
    status = const VerificationStatus(
      state: 'cancelled',
      cancelReason: 'The short auth string did not match',
      cancelledByUs: true,
    );
  }

  @override
  Future<void> cancelVerification(String userId, String flowId) async {
    calls.add('cancel $flowId');
    incoming = <IncomingVerification>[];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _sessions = <OwnSession>[
  OwnSession(
    deviceId: 'HERE',
    displayName: 'ManyMatrix',
    isCurrent: true,
    verified: true,
    canVerify: true,
  ),
  OwnSession(
    deviceId: 'PHONE',
    displayName: 'Phone',
    verified: false,
    canVerify: true,
  ),
  OwnSession(
    deviceId: 'LAPTOP',
    displayName: 'Laptop',
    verified: true,
    canVerify: true,
  ),
];

Widget _app(_FakeSecurityService service, Widget home) => ProviderScope(
  overrides: <Override>[
    matrixServiceProvider.overrideWithValue(service),
    currentUserIdProvider.overrideWithValue(_me),
  ],
  child: MWidgetsApp(debugShowCheckedModeBanner: false, home: home),
);

/// Types into the only text field on screen, which sits in a dialog.
Future<void> _type(WidgetTester tester, String text) async {
  final editable = find.byType(EditableText).last;
  await tester.showKeyboard(editable);
  await tester.pump();
  await tester.enterText(editable, text);
  await tester.pump();
}

Future<void> _finish(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump();
}

void main() {
  testWidgets('sets up backup, asking for the password when the homeserver '
      'wants it, and shows the recovery key once', (tester) async {
    final service = _FakeSecurityService(
      const SecurityOverview(
        keyBackup: 'off',
        crossSigning: 'missing',
        sessions: <OwnSession>[
          OwnSession(deviceId: 'HERE', isCurrent: true, canVerify: true),
        ],
      ),
    )..wantsPassword = true;
    await tester.pumpWidget(_app(service, const SecurityPage()));
    await tester.pumpAndSettle();

    expect(find.textContaining('Backup is off.'), findsOneWidget);
    expect(
      find.text('Set up backup to start verifying your sessions.'),
      findsOneWidget,
    );
    expect(find.text('Verify'), findsNothing);

    await tester.tap(find.widgetWithText(MButton, 'Set up backup'));
    await tester.pumpAndSettle();
    expect(find.textContaining('You will see the key once'), findsOneWidget);
    await tester.tap(find.widgetWithText(MButton, 'Set up backup').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('asks for your account password'), findsOne);
    await tester.tap(find.widgetWithText(MButton, 'Set up backup').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter your password.'), findsOneWidget);

    await _type(tester, 'secret');
    await tester.tap(find.widgetWithText(MButton, 'Set up backup').last);
    await tester.pumpAndSettle();
    expect(service.passwordGiven, 'secret');
    expect(find.text('Save your recovery key'), findsOneWidget);
    expect(find.text(service.recoveryKey), findsOneWidget);
    expect(find.textContaining('will not show it again'), findsOneWidget);

    await tester.tap(find.text('I saved the key'));
    await tester.pumpAndSettle();
    expect(find.text(service.recoveryKey), findsNothing);
    expect(find.textContaining('Backup is on.'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('restores the backup on a new session with the recovery key', (
    tester,
  ) async {
    final service = _FakeSecurityService(
      const SecurityOverview(
        keyBackup: 'available',
        crossSigning: 'elsewhere',
        sessions: <OwnSession>[
          OwnSession(deviceId: 'HERE', isCurrent: true, canVerify: true),
        ],
      ),
    );
    await tester.pumpWidget(_app(service, const SecurityPage()));
    await tester.pumpAndSettle();
    expect(find.textContaining('does not use it yet'), findsOneWidget);
    expect(
      find.textContaining('Verify this session from one of your other'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(MButton, 'Enter recovery key'));
    await tester.pumpAndSettle();
    await _type(tester, 'not the key');
    await tester.tap(find.widgetWithText(MButton, 'Restore'));
    await tester.pumpAndSettle();
    expect(find.textContaining('That recovery key did not work'), findsOne);

    await _type(tester, '  ${service.recoveryKey} ');
    await tester.tap(find.widgetWithText(MButton, 'Restore'));
    await tester.pumpAndSettle();
    expect(find.text('Enter your recovery key'), findsNothing);
    expect(find.textContaining('Backup is on.'), findsOneWidget);
    await _finish(tester);
  });

  testWidgets('lists sessions and verifies one by comparing emojis', (
    tester,
  ) async {
    final service = _FakeSecurityService(
      const SecurityOverview(
        keyBackup: 'on',
        crossSigning: 'ready',
        thisSessionVerified: true,
        sessions: _sessions,
      ),
    );
    await tester.pumpWidget(_app(service, const SecurityPage()));
    await tester.pumpAndSettle();

    expect(find.text('HERE · This session'), findsOneWidget);
    expect(find.text('Verified'), findsNothing);
    expect(find.text('Not verified'), findsOneWidget);
    // Only the unverified other session offers to verify.
    expect(find.widgetWithText(MButton, 'Verify'), findsOneWidget);

    await tester.tap(find.widgetWithText(MButton, 'Verify'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(service.calls, contains('request PHONE'));
    expect(
      find.textContaining('Open Phone (PHONE) and accept'),
      findsOneWidget,
    );

    service.status = const VerificationStatus(state: 'ready', weStarted: true);
    await tester.pump(verificationPollInterval);
    await tester.pump();
    expect(service.calls.where((c) => c == 'startEmojis'), hasLength(1));

    service.status = const VerificationStatus(
      state: 'compare',
      weStarted: true,
      emojis: _emojis,
    );
    await tester.pump(verificationPollInterval);
    await tester.pump();
    expect(find.textContaining('shows the same emojis'), findsOneWidget);
    for (final emoji in _emojis) {
      expect(find.text(emoji.description), findsOneWidget);
      final symbol = tester.widget<Text>(find.text(emoji.symbol));
      expect(symbol.style?.fontFamilyFallback, contains(sasEmojiFontFamily));
    }

    await tester.tap(find.widgetWithText(MButton, 'They match'));
    await tester.pump();
    await tester.pump();
    expect(service.calls, contains('match'));
    expect(find.text('Waiting for Phone (PHONE) to confirm.'), findsOneWidget);

    service.status = const VerificationStatus(state: 'done', weStarted: true);
    service.overview = const SecurityOverview(
      keyBackup: 'on',
      crossSigning: 'ready',
      thisSessionVerified: true,
      sessions: <OwnSession>[
        OwnSession(
          deviceId: 'HERE',
          displayName: 'ManyMatrix',
          isCurrent: true,
          verified: true,
          canVerify: true,
        ),
        OwnSession(
          deviceId: 'PHONE',
          displayName: 'Phone',
          verified: true,
          canVerify: true,
        ),
      ],
    );
    await tester.pump(verificationPollInterval);
    await tester.pump();
    expect(find.text('Phone (PHONE) is verified.'), findsOneWidget);
    await tester.tap(find.widgetWithText(MButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.text('Not verified'), findsNothing);
    expect(find.widgetWithText(MButton, 'Verify'), findsNothing);
    expect(service.calls, isNot(contains('cancel flow-1')));
    await _finish(tester);
  });

  testWidgets('offers a request from another session and reports emojis '
      'that differ', (tester) async {
    final service =
        _FakeSecurityService(
            const SecurityOverview(keyBackup: 'on', crossSigning: 'elsewhere'),
          )
          ..incoming = const <IncomingVerification>[
            IncomingVerification(
              userId: _me,
              flowId: 'flow-2',
              deviceId: 'PHONE',
              deviceName: 'Phone',
            ),
          ]
          ..status = const VerificationStatus(state: 'ready');
    await tester.pumpWidget(
      _app(service, const VerificationRequestListener(child: SizedBox())),
    );
    await tester.pump(incomingVerificationPollInterval);
    await tester.pumpAndSettle();
    expect(find.text('Verify this session?'), findsOneWidget);
    expect(
      find.textContaining('Phone (PHONE), another session'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(MButton, 'Verify'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    expect(service.calls, contains('accept flow-2'));
    expect(
      find.text('Waiting for Phone (PHONE) to start comparing emojis.'),
      findsOneWidget,
    );
    // The other side asked, so this side does not start the comparison.
    expect(service.calls, isNot(contains('startEmojis')));

    service.status = const VerificationStatus(state: 'sas_offered');
    await tester.pump(verificationPollInterval);
    await tester.pump();
    expect(service.calls.where((c) => c == 'acceptEmojis'), hasLength(1));

    service.status = const VerificationStatus(
      state: 'compare',
      emojis: _emojis,
    );
    await tester.pump(verificationPollInterval);
    await tester.pump();
    await tester.tap(find.widgetWithText(MButton, 'They differ'));
    await tester.pump();
    await tester.pump();
    expect(service.calls, contains('mismatch'));
    expect(find.text('Verification stopped.'), findsOneWidget);
    await tester.tap(find.widgetWithText(MButton, 'Close'));
    await tester.pumpAndSettle();

    // The same request is not offered twice.
    await tester.pump(incomingVerificationPollInterval);
    await tester.pumpAndSettle();
    expect(find.text('Verify this session?'), findsNothing);
    await _finish(tester);
  });

  testWidgets('ignores requests from other people', (tester) async {
    final service =
        _FakeSecurityService(
            const SecurityOverview(keyBackup: 'on', crossSigning: 'ready'),
          )
          ..incoming = const <IncomingVerification>[
            IncomingVerification(
              userId: '@lin:example.org',
              flowId: 'flow-4',
              deviceId: 'LINPHONE',
            ),
          ];
    await tester.pumpWidget(
      _app(service, const VerificationRequestListener(child: SizedBox())),
    );
    await tester.pump(incomingVerificationPollInterval);
    await tester.pumpAndSettle();
    expect(find.text('Verify this session?'), findsNothing);
    expect(service.calls, isEmpty);
    await _finish(tester);
  });

  testWidgets('declining a request cancels it', (tester) async {
    final service =
        _FakeSecurityService(
            const SecurityOverview(keyBackup: 'off', crossSigning: 'missing'),
          )
          ..incoming = const <IncomingVerification>[
            IncomingVerification(
              userId: _me,
              flowId: 'flow-3',
              deviceId: 'TAB',
            ),
          ];
    await tester.pumpWidget(
      _app(service, const VerificationRequestListener(child: SizedBox())),
    );
    await tester.pump(incomingVerificationPollInterval);
    await tester.pumpAndSettle();
    expect(find.textContaining('TAB, another session'), findsOneWidget);
    await tester.tap(find.widgetWithText(MButton, 'Not now'));
    await tester.pumpAndSettle();
    expect(service.calls, <String>['cancel flow-3']);
    expect(find.text('Verify this session?'), findsNothing);
    await _finish(tester);
  });
}

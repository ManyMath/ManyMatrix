import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/matrix/bridge_service.dart';
import 'package:manymatrix_app/src/matrix/providers.dart';
import 'package:manymatrix_app/src/security/security_page.dart';
import 'package:manyui/manyui.dart';

const _me = '@ada:example.org';

class _FakeSecurityService implements MatrixService, SecurityService {
  _FakeSecurityService(this.overview);

  SecurityOverview overview;
  bool wantsPassword = false;
  String? passwordGiven;
  String recoveryKey = 'EsTj 3yST y93F SLpB';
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
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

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
}

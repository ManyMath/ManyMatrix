import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';
import 'package:manymatrix_app/src/matrix/bridge_service.dart';
import 'package:manymatrix_app/src/matrix/providers.dart';
import 'package:manymatrix_app/src/room_info/room_info_page.dart';

/// Minimal fake for RoomInfoPage's MatrixService calls.
class _FakeModerationService implements MatrixService, RoomSettingsService {
  _FakeModerationService({
    this.roomEncrypted = false,
    this.enableEncryptionResult,
    this.topic,
  });

  final String? topic;

  final List<({String userId, String? reason})> kicked =
      <({String userId, String? reason})>[];
  final List<({String userId, String? reason})> banned =
      <({String userId, String? reason})>[];
  bool failNext = false;
  bool roomEncrypted;
  bool failEncryptionStatus = false;
  bool failEnableEncryption = false;
  bool failLeave = false;
  final Completer<void>? enableEncryptionResult;
  int enableEncryptionCalls = 0;
  int leaveCalls = 0;

  @override
  Future<void> kick(String roomId, String userId, {String? reason}) async {
    if (failNext) throw Exception('M_FORBIDDEN');
    kicked.add((userId: userId, reason: reason));
  }

  @override
  Future<void> ban(String roomId, String userId, {String? reason}) async {
    if (failNext) throw Exception('M_FORBIDDEN');
    banned.add((userId: userId, reason: reason));
  }

  @override
  Stream<MessageEvent> get messageEvents => const Stream<MessageEvent>.empty();
  @override
  Stream<ReactionEvent> get reactionEvents =>
      const Stream<ReactionEvent>.empty();
  @override
  Stream<ReceiptEvent> get receiptEvents => const Stream<ReceiptEvent>.empty();
  @override
  Stream<SessionProblem> get sessionProblems =>
      const Stream<SessionProblem>.empty();
  @override
  String? get currentUserId => null;
  @override
  Future<String?> restoreSession() async => null;
  @override
  Future<String> login({
    required String homeserverUrl,
    required String username,
    required String password,
  }) async => throw UnimplementedError();
  @override
  Future<void> logout() async {}
  @override
  Future<void> clearSavedSession({bool keepHomeserver = true}) async {}
  @override
  Future<List<RoomSummary>> joinedRooms() async => const <RoomSummary>[];
  @override
  Future<List<RoomInvite>> invitedRooms() async => const <RoomInvite>[];
  @override
  Future<String> createRoom({String? name, String? topic}) async =>
      throw UnimplementedError();
  @override
  Future<String> joinRoom(String roomIdOrAlias) async =>
      throw UnimplementedError();
  @override
  Future<void> leaveRoom(String roomId) async {
    leaveCalls += 1;
    if (failLeave) throw Exception('M_FORBIDDEN');
  }

  @override
  Future<void> invite(String roomId, String userId) async {}
  @override
  Future<PaginatedMessages> getMessages(
    String roomId, {
    String? fromToken,
    int limit = 50,
  }) async => PaginatedMessages(messages: <MessageEvent>[]);
  @override
  Future<String> sendText(String roomId, String body) async => r'$local';
  @override
  Future<String> sendHtml(String roomId, String body, String html) async =>
      r'$html';
  @override
  Future<String> sendNotice(String roomId, String body) async => r'$notice';
  @override
  Future<String> sendEmote(String roomId, String body) async => r'$emote';
  @override
  Future<String> uploadMedia(
    String roomId,
    String filename,
    String mimeType,
    Uint8List data,
  ) async => r'$media';
  @override
  Future<Uint8List?> downloadMedia(String mxcUri) async => null;

  @override
  Future<Uint8List?> downloadMediaSource(
    Map<String, dynamic> mediaSource,
  ) async => null;
  @override
  Future<void> editMessage(
    String roomId,
    String eventId,
    String newBody,
  ) async {}
  @override
  Future<String> replyTo(String roomId, String eventId, String body) async =>
      r'$reply';
  @override
  Future<String> sendThreadReply(
    String roomId,
    String threadRootId,
    String body, {
    String? inReplyToEventId,
  }) async => r'$thread';
  @override
  Future<void> sendTyping(String roomId, bool typing) async {}
  @override
  Future<void> sendReadReceipt(String roomId, String eventId) async {}
  @override
  Future<List<String>> roomMembers(String roomId) async => const <String>[];

  @override
  Future<RoomDetails> roomDetails(String roomId) async => RoomDetails(
    roomId: roomId,
    canonicalAlias: '#test:example.org',
    altAliases: const <String>['#general:example.org'],
    topic: topic,
  );

  @override
  Future<bool> isRoomEncrypted(String roomId) async {
    if (failEncryptionStatus) throw Exception('M_UNKNOWN');
    return roomEncrypted;
  }

  @override
  Future<void> enableEncryption(String roomId) async {
    enableEncryptionCalls += 1;
    await enableEncryptionResult?.future;
    if (failEnableEncryption) throw Exception('M_FORBIDDEN');
    roomEncrypted = true;
  }

  @override
  Future<void> redact(String roomId, String eventId, {String? reason}) async {}

  final List<String> names = <String>[];
  final List<String> topics = <String>[];

  @override
  Future<void> setRoomName(String roomId, String name) async => names.add(name);

  @override
  Future<void> setRoomTopic(String roomId, String topic) async =>
      topics.add(topic);

  @override
  void dispose() {}
}

Widget _app(
  _FakeModerationService service,
  List<String> members, {
  String? currentUserId,
  RoomModerationRights? rights,
  Map<String, String>? names,
}) {
  return ProviderScope(
    overrides: [
      matrixServiceProvider.overrideWithValue(service),
      currentUserIdProvider.overrideWithValue(currentUserId),
      roomMembersProvider(
        '!room:example.org',
      ).overrideWith((ref) async => members),
      if (names != null)
        roomMemberNamesProvider(
          '!room:example.org',
        ).overrideWith((ref) async => names),
      if (rights != null)
        roomModerationRightsProvider(
          '!room:example.org',
        ).overrideWith((ref) async => rights),
    ],
    child: const MWidgetsApp(
      debugShowCheckedModeBanner: false,
      home: RoomInfoPage(roomId: '!room:example.org', roomName: 'Test Room'),
    ),
  );
}

void main() {
  group('editing the room', () {
    RoomModerationRights rightsAt(int level) =>
        RoomModerationRights.fromPowerLevelsJson(<String, dynamic>{
          'currentUserPowerLevel': level,
          'usersDefault': 0,
          'stateDefault': 50,
          'events': const <String, dynamic>{'m.room.topic': 0},
        });

    testWidgets('saves a new name and topic', (tester) async {
      final service = _FakeModerationService(topic: 'Old topic');
      await tester.pumpWidget(
        _app(
          service,
          const ['@alice:example.org'],
          currentUserId: '@alice:example.org',
          rights: rightsAt(100),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(MButton, 'Edit'));
      await tester.pumpAndSettle();
      final fields = find.byType(EditableText);
      expect(fields, findsNWidgets(2));
      await tester.enterText(fields.first, '  Lunch club ');
      await tester.enterText(fields.last, 'Fridays at noon');
      await tester.tap(find.widgetWithText(MButton, 'Save'));
      await tester.pumpAndSettle();

      expect(service.names, <String>['Lunch club']);
      expect(service.topics, <String>['Fridays at noon']);
      expect(find.text('Edit room'), findsNothing);
    });

    testWidgets('offers only the topic when the name needs a higher level', (
      tester,
    ) async {
      final rights = rightsAt(0);
      expect(rights.canSetName, isFalse);
      expect(rights.canSetTopic, isTrue);
      final service = _FakeModerationService(topic: 'Old topic');
      await tester.pumpWidget(
        _app(
          service,
          const ['@alice:example.org'],
          currentUserId: '@alice:example.org',
          rights: rights,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(MButton, 'Edit'));
      await tester.pumpAndSettle();
      expect(find.byType(EditableText), findsOneWidget);
      await tester.tap(find.widgetWithText(MButton, 'Save'));
      await tester.pumpAndSettle();
      expect(service.names, isEmpty);
      expect(service.topics, isEmpty);
    });

    testWidgets('is not offered without the power to change either', (
      tester,
    ) async {
      final rights = RoomModerationRights.fromPowerLevelsJson(
        const <String, dynamic>{
          'currentUserPowerLevel': 0,
          'usersDefault': 0,
          'stateDefault': 50,
        },
      );
      await tester.pumpWidget(
        _app(
          _FakeModerationService(),
          const ['@alice:example.org'],
          currentUserId: '@alice:example.org',
          rights: rights,
        ),
      );
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MButton, 'Edit'), findsNothing);
    });
  });

  testWidgets('members are listed by display name with their user ID', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _FakeModerationService(),
        const ['@bob:example.org', '@kim:example.org'],
        names: const {'@bob:example.org': 'Bob Builder'},
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Bob Builder'), findsOneWidget);
    expect(find.text('@bob:example.org'), findsOneWidget);
    expect(find.text('@kim:example.org'), findsOneWidget);
    expect(find.text('B'), findsOneWidget);
    expect(find.text('K'), findsOneWidget);
  });

  testWidgets('a ban confirmation names the member by display name', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        _FakeModerationService(),
        const ['@bob:example.org'],
        currentUserId: '@alice:example.org',
        names: const {'@bob:example.org': 'Bob Builder'},
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(MButton, 'Ban'));
    await tester.pumpAndSettle();
    expect(find.text('Ban "Bob Builder"?'), findsOneWidget);
  });

  group('RoomInfoPage leave room', () {
    testWidgets('leaves only after confirmation', (tester) async {
      final service = _FakeModerationService();
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(
        tester
            .widget<MButton>(find.widgetWithText(MButton, 'Leave room'))
            .variant,
        MButtonVariant.destructiveOutline,
      );
      await tester.tap(find.widgetWithText(MButton, 'Leave room'));
      await tester.pump();
      expect(find.text('Leave "Test Room"?'), findsOneWidget);
      expect(service.leaveCalls, 0);

      await tester.tap(find.widgetWithText(MButton, 'Leave'));
      await tester.pumpAndSettle();

      expect(service.leaveCalls, 1);
    });

    testWidgets('keeps the page open and reports a leave failure', (
      tester,
    ) async {
      final service = _FakeModerationService()..failLeave = true;
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Leave room'));
      await tester.pump();
      await tester.tap(find.widgetWithText(MButton, 'Leave'));
      await tester.pumpAndSettle();

      expect(service.leaveCalls, 1);
      expect(find.text('Could not leave room'), findsOneWidget);
      expect(find.textContaining('M_FORBIDDEN'), findsOneWidget);
    });
  });

  group('RoomInfoPage room identity', () {
    testWidgets('shows topic, room id and aliases', (tester) async {
      final service = _FakeModerationService(
        roomEncrypted: true,
        topic: 'Food and music for Friday',
      );
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(find.text('Details'), findsOneWidget);
      expect(find.text('Topic'), findsOneWidget);
      expect(find.text('Food and music for Friday'), findsOneWidget);
      expect(find.text('!room:example.org'), findsOneWidget);
      expect(find.text('#test:example.org'), findsOneWidget);
      expect(
        find.text('#test:example.org, #general:example.org'),
        findsOneWidget,
      );
      // The app cannot create aliases, so it does not suggest doing so.
      expect(find.textContaining('alias such as'), findsNothing);
    });

    testWidgets('goes back the way the chat does', (tester) async {
      await tester.pumpWidget(
        _app(_FakeModerationService(), const ['@alice:example.org']),
      );
      await tester.pump();

      expect(find.widgetWithText(MButton, 'Back'), findsNothing);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is MIconButton &&
              widget.icon == MIconData.chevronLeft &&
              widget.label == 'Back to chat',
        ),
        findsOneWidget,
      );
    });
  });

  group('RoomInfoPage encryption status', () {
    testWidgets('shows encrypted rooms as encrypted', (tester) async {
      final service = _FakeModerationService(roomEncrypted: true);
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(find.text('Encryption'), findsOneWidget);
      expect(
        find.text('New messages in this room are encrypted.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(MButton, 'Enable encryption'), findsNothing);
    });

    testWidgets('enables encryption after confirmation', (tester) async {
      final service = _FakeModerationService();
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(find.textContaining('Encryption is off'), findsOneWidget);
      await tester.tap(find.widgetWithText(MButton, 'Enable encryption'));
      await tester.pump();
      expect(find.text('Enable encryption?'), findsOneWidget);

      await tester.tap(find.widgetWithText(MButton, 'Enable encryption').last);
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(service.enableEncryptionCalls, 1);
      expect(
        find.text('New messages in this room are encrypted.'),
        findsOneWidget,
      );
      expect(find.widgetWithText(MButton, 'Enable encryption'), findsNothing);
    });

    testWidgets('offers Enable encryption only to members who may use it', (
      tester,
    ) async {
      final rights = RoomModerationRights.fromPowerLevelsJson(
        const <String, dynamic>{
          'currentUserPowerLevel': 0,
          'usersDefault': 0,
          'stateDefault': 50,
          'events': <String, dynamic>{'m.room.encryption': 100},
        },
      );
      expect(rights.encryptionLevel, 100);
      await tester.pumpWidget(
        _app(
          _FakeModerationService(),
          const ['@alice:example.org'],
          currentUserId: '@alice:example.org',
          rights: rights,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('Encryption is off'), findsOneWidget);
      expect(find.widgetWithText(MButton, 'Enable encryption'), findsNothing);
      expect(
        find.textContaining('You do not have permission to turn it on.'),
        findsOneWidget,
      );
    });

    testWidgets('shows an inline error when checking encryption fails', (
      tester,
    ) async {
      final service = _FakeModerationService()..failEncryptionStatus = true;
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(
        find.text('Room encryption status is unavailable.'),
        findsOneWidget,
      );
      expect(find.textContaining('Could not check encryption'), findsOneWidget);
      expect(find.widgetWithText(MButton, 'Retry'), findsOneWidget);
    });

    testWidgets('shows an inline error when enabling encryption fails', (
      tester,
    ) async {
      final service = _FakeModerationService()..failEnableEncryption = true;
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Enable encryption'));
      await tester.pump();
      await tester.tap(find.widgetWithText(MButton, 'Enable encryption').last);
      await tester.pump();
      await tester.pump();

      expect(service.enableEncryptionCalls, 1);
      expect(
        find.textContaining('Could not enable encryption'),
        findsOneWidget,
      );
      expect(find.textContaining('Encryption is off'), findsOneWidget);
    });

    testWidgets('ignores encryption completion after navigating away', (
      tester,
    ) async {
      final result = Completer<void>();
      final service = _FakeModerationService(enableEncryptionResult: result);
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Enable encryption'));
      await tester.pump();
      await tester.tap(find.widgetWithText(MButton, 'Enable encryption').last);
      await tester.pump();
      await tester.pumpWidget(const SizedBox.shrink());
      result.complete();
      await tester.pump();

      expect(service.enableEncryptionCalls, 1);
      expect(tester.takeException(), isNull);
    });
  });

  group('RoomInfoPage member list', () {
    testWidgets('lists members and hides kick/ban for the current user', (
      tester,
    ) async {
      final service = _FakeModerationService();
      await tester.pumpWidget(
        _app(service, const [
          '@alice:example.org',
          '@bob:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      expect(find.text('@alice:example.org'), findsOneWidget);
      expect(find.text('@bob:example.org'), findsOneWidget);
      // Only one Kick/Ban pair -- for bob, not alice (self).
      expect(find.widgetWithText(MButton, 'Kick'), findsOneWidget);
      expect(find.widgetWithText(MButton, 'Ban'), findsOneWidget);
      expect(
        tester.widget<MButton>(find.widgetWithText(MButton, 'Ban')).variant,
        MButtonVariant.destructiveGhost,
      );
    });

    testWidgets('offers kick and ban only for members the user outranks', (
      tester,
    ) async {
      final rights = RoomModerationRights.fromPowerLevelsJson(
        const <String, dynamic>{
          'currentUserPowerLevel': 50,
          'kick': 50,
          'ban': 100,
          'usersDefault': 0,
          'users': <String, dynamic>{
            '@alice:example.org': 50,
            '@carol:example.org': 50,
          },
        },
      );
      await tester.pumpWidget(
        _app(
          _FakeModerationService(),
          const [
            '@alice:example.org',
            '@bob:example.org',
            '@carol:example.org',
          ],
          currentUserId: '@alice:example.org',
          rights: rights,
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(rights.canKick('@bob:example.org'), isTrue);
      expect(rights.canBan('@bob:example.org'), isFalse);
      expect(rights.canKick('@carol:example.org'), isFalse);
      // Bob can be kicked but not banned; carol, at alice's level, neither.
      expect(find.widgetWithText(MButton, 'Kick'), findsOneWidget);
      expect(find.widgetWithText(MButton, 'Ban'), findsNothing);
    });

    testWidgets('kick requires confirmation and calls the service', (
      tester,
    ) async {
      final service = _FakeModerationService();
      await tester.pumpWidget(
        _app(service, const [
          '@bob:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Kick'));
      await tester.pump();
      expect(find.textContaining('Kick "@bob:example.org"?'), findsOneWidget);

      await tester.tap(find.widgetWithText(MButton, 'Kick').last);
      await tester.pump();
      await tester.pump();

      expect(service.kicked.single.userId, '@bob:example.org');
    });

    testWidgets('cancelling the confirm dialog does not call the service', (
      tester,
    ) async {
      final service = _FakeModerationService();
      await tester.pumpWidget(
        _app(service, const [
          '@bob:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Ban'));
      await tester.pump();
      await tester.tap(find.widgetWithText(MButton, 'Cancel'));
      await tester.pump();

      expect(service.banned, isEmpty);
    });

    testWidgets('a failed ban shows an error dialog', (tester) async {
      final service = _FakeModerationService()..failNext = true;
      await tester.pumpWidget(
        _app(service, const [
          '@bob:example.org',
        ], currentUserId: '@alice:example.org'),
      );
      await tester.pump();

      await tester.tap(find.widgetWithText(MButton, 'Ban'));
      await tester.pump();
      await tester.tap(find.widgetWithText(MButton, 'Ban').last);
      await tester.pump();
      await tester.pump();

      expect(find.text('Could not ban "@bob:example.org"'), findsOneWidget);
      expect(service.banned, isEmpty);
    });
  });
}

import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/chat/message_bubble.dart';
import 'package:manyui/manyui.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('shows reaction counts and read receipt summary', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'Hello',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: true,
            reactions: <ReactionEvent>[
              ReactionEvent(
                eventId: 'reaction-1',
                roomId: '!room:example.org',
                sender: '@bob:example.org',
                relatesToEventId: 'event-1',
                key: 'ok',
                timestamp: 1700000000001,
              ),
              ReactionEvent(
                eventId: 'reaction-2',
                roomId: '!room:example.org',
                sender: '@carol:example.org',
                relatesToEventId: 'event-1',
                key: 'ok',
                timestamp: 1700000000002,
              ),
            ],
            receipts: <ReceiptEvent>[
              ReceiptEvent(
                roomId: '!room:example.org',
                userId: '@bob:example.org',
                eventId: 'event-1',
                receiptType: 'm.read',
                timestamp: 1700000000003,
              ),
            ],
          ),
        ),
      ),
    );

    expect(find.text('Hello'), findsOneWidget);
    expect(find.text('ok 2'), findsOneWidget);
    expect(find.text('Read by bob'), findsOneWidget);
  });

  testWidgets('uses formatted message text when present', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'fallback',
              formattedBody: '<b>Hello &amp; welcome</b><br>Second line',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: false,
          ),
        ),
      ),
    );

    expect(find.text('Hello & welcome\nSecond line'), findsOneWidget);
    expect(find.text('fallback'), findsNothing);
  });

  testWidgets('shows attachment context without relation ids', (tester) async {
    var downloads = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'photo.png',
              msgtype: 'm.image',
              timestamp: 1700000000000,
              inReplyTo: r'$parent-event-with-a-long-id',
              threadRoot: r'$thread-root-with-a-long-id',
              mediaSource: const <String, dynamic>{
                'file': <String, dynamic>{'url': 'mxc://example.org/photo'},
              },
              filename: 'photo.png',
              fileSize: 12,
            ),
            isMine: false,
            onDownloadAttachment: () => downloads += 1,
          ),
        ),
      ),
    );

    expect(find.text('Thread reply'), findsNothing);
    expect(find.text('Reply'), findsNothing);
    expect(find.textContaining(r'$parent-event'), findsNothing);
    expect(find.textContaining(r'$thread-root'), findsNothing);
    await tester.tap(
      find.byWidgetPredicate(
        (widget) =>
            widget is MIconButton && widget.label == 'Download attachment',
      ),
    );
    expect(downloads, 1);
    await _openActions(tester);
    expect(find.text('Copy reply link'), findsOneWidget);
    expect(find.text('Copy thread link'), findsOneWidget);
    expect(find.text('Image attachment'), findsOneWidget);
    expect(find.text('photo.png'), findsOneWidget);
  });

  testWidgets('uses a friendly sender label and copies Matrix links', (
    tester,
  ) async {
    String? copiedText;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          final args = call.arguments as Map<Object?, Object?>;
          copiedText = args['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: r'$event-1',
              roomId: '!room:example.org',
              sender: '@jbabb:cypherstack.com',
              body: 'Hello',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: false,
          ),
        ),
      ),
    );

    expect(find.textContaining('jbabb'), findsOneWidget);
    expect(find.textContaining('@jbabb:cypherstack.com'), findsNothing);

    await _openActions(tester);
    await tester.tap(find.text('Copy message link'));
    await tester.pump();

    expect(copiedText, 'https://matrix.to/#/!room%3Aexample.org/%24event-1');
  });

  testWidgets('shows thread navigation separately from thread reply', (
    tester,
  ) async {
    var opens = 0;
    var replies = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'Root',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: false,
            threadReplyCount: 2,
            threadUnreadCount: 1,
            onOpenThread: () => opens++,
            onThreadReply: () => replies++,
          ),
        ),
      ),
    );

    final threadButton = find.bySemanticsLabel(
      'Open thread, 2 replies, 1 unread',
    );
    expect(threadButton, findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(tester.getSize(threadButton).height, greaterThanOrEqualTo(40));
    await tester.tap(threadButton);
    await _openActions(tester);
    await tester.tap(find.text('Reply in thread'));

    expect(opens, 1);
    expect(replies, 1);
  });

  testWidgets('shows no thread button before any replies', (tester) async {
    var replies = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'Root',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: false,
            onOpenThread: () {},
            onThreadReply: () => replies++,
          ),
        ),
      ),
    );

    expect(find.bySemanticsLabel(RegExp('^Open thread')), findsNothing);
    expect(find.text('Thread'), findsNothing);

    await _openActions(tester);
    await tester.tap(find.text('Reply in thread'));
    expect(replies, 1);
  });

  testWidgets('hides the menu button from a mouse until hover or focus', (
    tester,
  ) async {
    var replied = 0;
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          // A column gives the bubble the unbounded height a timeline does.
          home: Column(
            children: <Widget>[
              MessageBubble(
                message: MessageEvent(
                  eventId: 'event-1',
                  roomId: '!room:example.org',
                  sender: '@alice:example.org',
                  body: 'Root',
                  msgtype: 'm.text',
                  timestamp: 1700000000000,
                ),
                isMine: false,
                onReply: () => replied++,
              ),
            ],
          ),
        ),
      ),
    );

    final button = find.bySemanticsLabel('More message actions');
    double opacity() => tester
        .widget<Opacity>(
          find
              .ancestor(
                of: find.byType(MIconButton),
                matching: find.byType(Opacity),
              )
              .first,
        )
        .opacity;

    // Touch only: nothing can hover, so the button is always painted.
    expect(opacity(), 1);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(700, 500));
    addTearDown(mouse.removePointer);
    await tester.pump();
    expect(opacity(), 0);
    expect(button, findsWidgets, reason: 'still in the accessibility tree');

    await mouse.moveTo(tester.getCenter(find.text('Root')));
    await tester.pump();
    expect(opacity(), 1);

    await mouse.moveTo(const Offset(700, 500));
    await tester.pump();
    expect(opacity(), 0);

    // Keyboard focus reveals it, and the menu holds the reply action. The
    // popover anchor is a tab stop of its own before the button.
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(opacity(), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    expect(opacity(), 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    await tester.tap(find.text('Reply'));
    await tester.pump();
    expect(replied, 1);
  });

  testWidgets('marks edited messages', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: 'Edited text',
              msgtype: 'm.text',
              timestamp: 1700000000000,
              editedAt: 1700000001000,
            ),
            isMine: true,
          ),
        ),
      ),
    );

    expect(find.text('Edited text'), findsOneWidget);
    expect(find.textContaining('edited'), findsOneWidget);
  });

  testWidgets('renders a stable placeholder for a blank valid message', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MWidgetsApp(
          debugShowCheckedModeBanner: false,
          home: MessageBubble(
            message: MessageEvent(
              eventId: 'event-1',
              roomId: '!room:example.org',
              sender: '@alice:example.org',
              body: '   ',
              msgtype: 'm.text',
              timestamp: 1700000000000,
            ),
            isMine: false,
          ),
        ),
      ),
    );

    expect(find.text('Empty message'), findsOneWidget);
  });
}

Future<void> _openActions(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('More message actions').first);
  await tester.pump();
}

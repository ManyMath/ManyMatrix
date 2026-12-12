import 'package:flutter_test/flutter_test.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/matrix/matrix_display.dart';

void main() {
  test('members are named by display name, else by local part', () {
    final names = memberNamesFromProfiles(const [
      (userId: '@bob:example.org', displayName: 'Bob Builder'),
      (userId: '@kim:example.org', displayName: null),
      (userId: '@lee:example.org', displayName: '  '),
    ]);
    expect(memberName('@bob:example.org', names), 'Bob Builder');
    expect(memberName('@kim:example.org', names), 'kim');
    expect(memberName('@lee:example.org', names), 'lee');
    expect(memberName('@zed:example.org', null), 'zed');
  });

  test('a name two members share is followed by the user ID', () {
    final names = memberNamesFromProfiles(const [
      (userId: '@sam:a.org', displayName: 'Sam'),
      (userId: '@sam:b.org', displayName: 'Sam'),
      (userId: '@ada:a.org', displayName: 'Ada'),
    ]);
    expect(names['@sam:a.org'], 'Sam (@sam:a.org)');
    expect(names['@sam:b.org'], 'Sam (@sam:b.org)');
    expect(names['@ada:a.org'], 'Ada');
  });

  test('avatar initials come from the name, skipping sigils', () {
    expect(nameInitial('Bob Builder'), 'B');
    expect(nameInitial('@kim'), 'K');
    expect(nameInitial('élodie'), 'É');
    expect(nameInitial(''), '?');
  });

  group('membership notices', () {
    MessageEvent change(
      String kind, {
      String sender = '@bob:example.org',
      String user = '@kim:example.org',
      String? name,
      String? previous,
    }) => MessageEvent(
      eventId: r'$m',
      roomId: '!room:example.org',
      sender: sender,
      body: '',
      msgtype: 'm.room.member',
      timestamp: 1,
      membership: MembershipChange(
        kind: kind,
        userId: user,
        displayName: name,
        previousDisplayName: previous,
      ),
    );

    String text(MessageEvent message) => membershipNoticeText(
      message,
      names: const {'@bob:example.org': 'Bob Builder'},
      currentUserId: '@ada:example.org',
    );

    test('read as one plain line', () {
      expect(
        text(change('join', sender: '@kim:example.org', name: 'Kim')),
        'Kim joined',
      );
      expect(text(change('leave', sender: '@kim:example.org')), 'kim left');
      expect(text(change('invite')), 'Bob Builder invited kim');
      expect(
        text(change('invite', user: '@ada:example.org')),
        'Bob Builder invited you',
      );
      expect(text(change('kick')), 'Bob Builder removed kim');
      expect(text(change('ban')), 'Bob Builder banned kim');
      expect(
        text(change('reject', sender: '@kim:example.org')),
        'kim declined the invitation',
      );
      expect(
        text(change('name', name: 'Kim Lee', previous: 'Kim')),
        'Kim is now Kim Lee',
      );
      expect(
        text(change('name', name: 'Kim Lee')),
        'kim set their name to Kim Lee',
      );
      expect(
        text(
          change('join', sender: '@ada:example.org', user: '@ada:example.org'),
        ),
        'You joined',
      );
    });
  });
}

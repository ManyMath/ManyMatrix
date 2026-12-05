import 'package:flutter_test/flutter_test.dart';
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
}

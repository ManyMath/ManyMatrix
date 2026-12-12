import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manymatrix_app/src/matrix/matrix_display.dart';

MessageEvent _from(String sender, String body, {String? html}) => MessageEvent(
  eventId: r'$1',
  roomId: '!room:example.org',
  sender: sender,
  body: body,
  formattedBody: html,
  msgtype: 'm.text',
  timestamp: 1,
);

void main() {
  const me = '@ada:example.org';

  bool mentions(String body, {String? html, String sender = '@bob:x.org'}) =>
      messageMentions(
        _from(sender, body, html: html),
        userId: me,
        displayName: 'Ada Lovelace',
      );

  test('a message mentions you by name, local part, ID or link', () {
    expect(mentions('Ada Lovelace, lunch?'), isTrue);
    expect(mentions('ask ada about it'), isTrue);
    expect(mentions('cc @ada:example.org'), isTrue);
    expect(
      mentions(
        'Ada: hi',
        html: '<a href="https://matrix.to/#/@ada:example.org">Ada</a>: hi',
      ),
      isTrue,
    );
  });

  test('a word that only contains your name is not a mention', () {
    expect(mentions('the adapter is broken'), isFalse);
    expect(mentions('nevada'), isFalse);
    expect(mentions('no one in particular'), isFalse);
  });

  test('your own messages never mention you', () {
    expect(mentions('ada here', sender: me), isFalse);
  });

  // `|` marks the caret.
  TextEditingValue at(String marked) {
    final caret = marked.indexOf('|');
    return TextEditingValue(
      text: marked.replaceFirst('|', ''),
      selection: TextSelection.collapsed(offset: caret),
    );
  }

  String marked(TextEditingValue value) => value.text.replaceRange(
    value.selection.baseOffset,
    value.selection.baseOffset,
    '|',
  );

  test('finds the @ word at the caret', () {
    expect(mentionAtCaret(at('hi @ad|')), (start: 3, query: 'ad'));
    expect(mentionAtCaret(at('@|')), (start: 0, query: ''));
    expect(mentionAtCaret(at('hi @ad| and more')), (start: 3, query: 'ad'));
    expect(mentionAtCaret(at('hi @ada and| more')), isNull);
    expect(mentionAtCaret(at('mail me at a@b|')), isNull);
    // Before the field has a caret, or with text selected, there is none.
    expect(mentionAtCaret(const TextEditingValue(text: 'hi @ad')), isNull);
    expect(
      mentionAtCaret(
        const TextEditingValue(
          text: 'hi @ad',
          selection: TextSelection(baseOffset: 3, extentOffset: 6),
        ),
      ),
      isNull,
    );
  });

  test('completes the @ word at the caret and moves the caret past it', () {
    expect(
      marked(completeMentionAtCaret(at('hi @ad|'), 'Ada Brooks')),
      'hi Ada Brooks |',
    );
    expect(
      marked(completeMentionAtCaret(at('hi @ad| see this'), 'Ada Brooks')),
      'hi Ada Brooks |see this',
    );
    // Text after the caret stays, even when it touches the @ word.
    expect(
      marked(completeMentionAtCaret(at('ask @pr|about it'), 'Priya Nair')),
      'ask Priya Nair |about it',
    );
    expect(
      marked(completeMentionAtCaret(at('no mention|'), 'Ada Brooks')),
      'no mention|',
    );
  });
}

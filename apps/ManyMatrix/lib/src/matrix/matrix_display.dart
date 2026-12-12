import 'package:flutter/services.dart';
import 'package:manymatrix/manymatrix.dart';

String matrixUserDisplayName(String userId) {
  final trimmed = userId.trim();
  if (trimmed.isEmpty) return userId;

  final withoutSigil = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
  final localpart = withoutSigil.split(':').first.trim();
  return localpart.isEmpty ? trimmed : localpart;
}

/// Whether [value] has the shape of a Matrix ID that starts with one of
/// [sigils]: the sigil, a local part, a colon and a server name. The server
/// still decides whether the ID exists; this only catches input it would
/// reject without saying why in plain words, such as a bare user name.
bool looksLikeMatrixId(String value, {required String sigils}) {
  final trimmed = value.trim();
  if (trimmed.length < 4 || !sigils.contains(trimmed[0])) return false;
  final colon = trimmed.indexOf(':');
  return colon > 1 && colon < trimmed.length - 1 && !trimmed.contains(' ');
}

/// Text of the placeholder left where a deleted message was. The core and
/// the timelines build that placeholder as an `m.notice` with this body.
const deletedMessageText = 'Message deleted';

/// Whether [message] is the placeholder for a deleted message.
bool isDeletedMessage(MessageEvent message) =>
    message.msgtype == 'm.notice' &&
    message.body == deletedMessageText &&
    message.formattedBody == null;

/// The name to show for [userId]: their display name in the room from
/// [names] (see [memberNamesFromProfiles]), or else the local part of the
/// user ID.
String memberName(String userId, Map<String, String>? names) =>
    names?[userId] ?? matrixUserDisplayName(userId);

/// Display names by user ID. A name more than one member uses is followed by
/// the user ID, so two people called Sam stay apart.
Map<String, String> memberNamesFromProfiles(
  Iterable<({String userId, String? displayName})> profiles,
) {
  final uses = <String, int>{};
  for (final profile in profiles) {
    final name = profile.displayName?.trim();
    if (name == null || name.isEmpty) continue;
    uses[name] = (uses[name] ?? 0) + 1;
  }
  return <String, String>{
    for (final profile in profiles)
      if (profile.displayName?.trim() case final name? when name.isNotEmpty)
        profile.userId: (uses[name] ?? 0) > 1
            ? '$name (${profile.userId})'
            : name,
  };
}

/// One line for a membership change in the timeline, such as "ada joined"
/// or "bob invited kim". People are named by [names], falling back to the
/// name the event recorded and then the local part; the signed-in user is
/// "you".
String membershipNoticeText(
  MessageEvent message, {
  Map<String, String>? names,
  String? currentUserId,
}) {
  final change = message.membership;
  if (change == null) return message.body;
  String person(String userId, {String? recorded, bool start = false}) {
    if (userId == currentUserId) return start ? 'You' : 'you';
    return names?[userId] ?? recorded ?? matrixUserDisplayName(userId);
  }

  final target = person(
    change.userId,
    recorded: change.displayName,
    start: true,
  );
  final targetObject = person(change.userId, recorded: change.displayName);
  final sender = person(message.sender, start: true);
  final previous = change.previousDisplayName;
  final next = change.displayName;
  return switch (change.kind) {
    'join' => '$target joined',
    'leave' => '$target left',
    'invite' => '$sender invited $targetObject',
    'kick' => '$sender removed $targetObject',
    'ban' => '$sender banned $targetObject',
    'unban' => '$sender unbanned $targetObject',
    'knock' => '$target asked to join',
    'reject' => '$target declined the invitation',
    'uninvite' => '$sender withdrew the invitation for $targetObject',
    'name' when previous != null && next != null => '$previous is now $next',
    'name' when next != null =>
      '${person(change.userId, start: true)} set their name to $next',
    'name' when previous != null => '$previous removed their name',
    _ => '$target changed their membership',
  };
}

/// Whether someone else's message mentions [userId]: a link to them, their
/// user ID, or their local part or [displayName] as a whole word.
bool messageMentions(
  MessageEvent message, {
  required String userId,
  String? displayName,
}) {
  if (message.sender == userId ||
      isDeletedMessage(message) ||
      message.membership != null) {
    return false;
  }
  final formatted = message.formattedBody;
  if (formatted != null &&
      (formatted.contains('matrix.to/#/$userId') ||
          formatted.contains('matrix.to/#/${Uri.encodeComponent(userId)}'))) {
    return true;
  }
  final text = message.body.toLowerCase();
  if (text.contains(userId.toLowerCase())) return true;
  bool hasWord(String term) {
    final word = term.trim().toLowerCase();
    if (word.isEmpty) return false;
    return RegExp(
      '(^|[^\\p{L}\\p{N}_])${RegExp.escape(word)}(\$|[^\\p{L}\\p{N}_])',
      unicode: true,
    ).hasMatch(text);
  }

  return hasWord(matrixUserDisplayName(userId)) ||
      (displayName != null && hasWord(displayName));
}

/// The `@` word the caret is in: where its `@` starts and what has been
/// typed between the `@` and the caret. Null when the caret is not in one,
/// or when text is selected.
({int start, String query})? mentionAtCaret(TextEditingValue value) {
  final selection = value.selection;
  if (!selection.isValid || !selection.isCollapsed) return null;
  final caret = selection.baseOffset;
  if (caret > value.text.length) return null;
  final match = RegExp(
    r'(?:^|\s)@([^\s@]*)$',
  ).firstMatch(value.text.substring(0, caret));
  if (match == null) return null;
  final query = match.group(1)!;
  return (start: caret - query.length - 1, query: query);
}

/// [value] with the `@` and what follows it up to the caret replaced by
/// [name], and the caret after the name and one space. Text after the caret
/// is kept as it is.
TextEditingValue completeMentionAtCaret(TextEditingValue value, String name) {
  final mention = mentionAtCaret(value);
  if (mention == null) return value;
  final text = value.text;
  final caret = value.selection.baseOffset;
  // Step over a space that already follows instead of adding another.
  final spaced = caret < text.length && RegExp(r'\s').hasMatch(text[caret]);
  final inserted = spaced ? name : '$name ';
  return TextEditingValue(
    text: text.replaceRange(mention.start, caret, inserted),
    selection: TextSelection.collapsed(
      offset: mention.start + inserted.length + (spaced ? 1 : 0),
    ),
  );
}

/// First letter of [name] for an avatar, skipping a leading Matrix sigil.
String nameInitial(String name) {
  final trimmed = name.trim().replaceFirst(RegExp(r'^[#!@+]+'), '');
  if (trimmed.isEmpty) return '?';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

String matrixEventPermalink({required String roomId, required String eventId}) {
  return 'https://matrix.to/#/${Uri.encodeComponent(roomId)}/'
      '${Uri.encodeComponent(eventId)}';
}

/// Clock time of day in the one format the app shows, for example "2:05 PM".
String formatClockTime(DateTime time) {
  final hour = time.hour == 0
      ? 12
      : (time.hour > 12 ? time.hour - 12 : time.hour);
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute ${time.hour >= 12 ? 'PM' : 'AM'}';
}

/// An error's text for display, without the exception class and the SDK
/// wrappers around what went wrong.
///
/// 'ManyMatrixException(MatrixSdkError): matrix SDK error: the server
/// returned an error: [404 / M_NOT_FOUND] M_NOT_FOUND: Room with alias not
/// found.' becomes 'Room with alias not found.'
///
/// A request that never reached the homeserver reads as
/// 'Could not reach the homeserver. Check your connection.'
String matrixErrorText(Object error) {
  var text = error is ManyMatrixException ? error.message : '$error';
  for (final wrapper in const <String>[
    'matrix SDK error: ',
    'HTTP error: ',
    'the server returned an error: ',
  ]) {
    if (text.startsWith(wrapper)) text = text.substring(wrapper.length);
  }
  final lower = text.toLowerCase();
  if (lower.startsWith('error sending request') ||
      lower.contains('connection refused') ||
      lower.contains('failed to fetch')) {
    return 'Could not reach the homeserver. Check your connection.';
  }
  final coded = RegExp(
    r'^\[\d+ / (M_[A-Z_]+)\] (?:\1:? ?)?(.*)$',
    dotAll: true,
  ).firstMatch(text);
  if (coded != null) {
    final detail = coded.group(2)!.trim();
    text = detail.isEmpty ? coded.group(1)! : detail;
  }
  return text;
}

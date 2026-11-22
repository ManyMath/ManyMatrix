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

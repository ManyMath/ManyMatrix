String matrixUserDisplayName(String userId) {
  final trimmed = userId.trim();
  if (trimmed.isEmpty) return userId;

  final withoutSigil = trimmed.startsWith('@') ? trimmed.substring(1) : trimmed;
  final localpart = withoutSigil.split(':').first.trim();
  return localpart.isEmpty ? trimmed : localpart;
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

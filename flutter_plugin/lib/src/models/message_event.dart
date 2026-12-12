/// A received message event from the Matrix server.
class MessageEvent {
  final String eventId;
  final String roomId;
  final String sender;
  final String body;
  final String? formattedBody;
  final String msgtype;
  final int timestamp;
  final String? inReplyTo;
  final String? threadRoot;
  final String? replacesEventId;
  final String? redactsEventId;
  final int? editedAt;
  final String? mxcUri;
  final Map<String, dynamic>? mediaSource;
  final String? filename;
  final int? fileSize;

  /// Set for a membership change shown in the timeline, whose [msgtype] is
  /// `m.room.member`.
  final MembershipChange? membership;

  MessageEvent({
    required this.eventId,
    required this.roomId,
    required this.sender,
    required this.body,
    this.formattedBody,
    required this.msgtype,
    required this.timestamp,
    this.inReplyTo,
    this.threadRoot,
    this.replacesEventId,
    this.redactsEventId,
    this.editedAt,
    this.mxcUri,
    this.mediaSource,
    this.filename,
    this.fileSize,
    this.membership,
  });

  factory MessageEvent.fromJson(Map<String, dynamic> json) => MessageEvent(
        eventId: json['event_id'] as String,
        roomId: json['room_id'] as String,
        sender: json['sender'] as String,
        body: json['body'] as String,
        formattedBody: json['formatted_body'] as String?,
        msgtype: json['msgtype'] as String,
        timestamp: json['timestamp'] as int,
        inReplyTo: json['in_reply_to'] as String?,
        threadRoot: json['thread_root'] as String?,
        replacesEventId: json['replaces_event_id'] as String?,
        redactsEventId: json['redacts_event_id'] as String?,
        editedAt: json['edited_at'] as int?,
        mxcUri: json['mxc_uri'] as String?,
        mediaSource: json['media_source'] == null
            ? null
            : Map<String, dynamic>.from(json['media_source'] as Map),
        filename: json['filename'] as String?,
        fileSize: json['file_size'] as int?,
        membership: json['membership'] == null
            ? null
            : MembershipChange.fromJson(
                Map<String, dynamic>.from(json['membership'] as Map),
              ),
      );

  Map<String, dynamic> toJson() => {
        'event_id': eventId,
        'room_id': roomId,
        'sender': sender,
        'body': body,
        'formatted_body': formattedBody,
        'msgtype': msgtype,
        'timestamp': timestamp,
        'in_reply_to': inReplyTo,
        'thread_root': threadRoot,
        'replaces_event_id': replacesEventId,
        'redacts_event_id': redactsEventId,
        'edited_at': editedAt,
        'mxc_uri': mxcUri,
        'media_source': mediaSource,
        'filename': filename,
        'file_size': fileSize,
        if (membership != null) 'membership': membership!.toJson(),
      };
}

/// Someone joining, leaving, being invited, removed or banned, or changing
/// their display name, as a room's timeline records it.
class MembershipChange {
  /// `join`, `leave`, `invite`, `name`, `kick`, `ban`, `unban`, `knock`,
  /// `reject` (an invitation declined) or `uninvite` (one withdrawn).
  final String kind;

  /// The member the change is about; the event's sender made it.
  final String userId;

  /// Their display name after the change.
  final String? displayName;

  /// Their display name before it, for a name change.
  final String? previousDisplayName;

  const MembershipChange({
    required this.kind,
    required this.userId,
    this.displayName,
    this.previousDisplayName,
  });

  factory MembershipChange.fromJson(Map<String, dynamic> json) =>
      MembershipChange(
        kind: json['kind'] as String,
        userId: json['user_id'] as String,
        displayName: json['display_name'] as String?,
        previousDisplayName: json['previous_display_name'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'kind': kind,
        'user_id': userId,
        'display_name': displayName,
        'previous_display_name': previousDisplayName,
      };
}

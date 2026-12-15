/// One of the signed-in account's sessions.
class OwnSession {
  const OwnSession({
    required this.deviceId,
    this.displayName,
    this.isCurrent = false,
    this.verified = false,
    this.canVerify = false,
    this.lastSeenTs,
  });

  final String deviceId;
  final String? displayName;

  /// The session this client is signed in as.
  final bool isCurrent;

  /// Signed by the account's cross-signing identity.
  final bool verified;

  /// The session published encryption keys, which emoji verification needs.
  final bool canVerify;

  /// Milliseconds since the epoch.
  final int? lastSeenTs;

  factory OwnSession.fromJson(Map<String, dynamic> json) => OwnSession(
        deviceId: json['device_id'] as String,
        displayName: json['display_name'] as String?,
        isCurrent: json['is_current'] as bool? ?? false,
        verified: json['verified'] as bool? ?? false,
        canVerify: json['can_verify'] as bool? ?? false,
        lastSeenTs: (json['last_seen_ts'] as num?)?.toInt(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'device_id': deviceId,
        'display_name': displayName,
        'is_current': isCurrent,
        'verified': verified,
        'can_verify': canVerify,
        'last_seen_ts': lastSeenTs,
      };
}

/// Whether messages are backed up, whether the account can verify sessions,
/// and its sessions.
class SecurityOverview {
  const SecurityOverview({
    required this.keyBackup,
    required this.crossSigning,
    this.thisSessionVerified = false,
    this.sessions = const <OwnSession>[],
  });

  /// `on`, `available` (the account has a backup this session has not
  /// joined; it needs the recovery key) or `off`.
  final String keyBackup;

  /// `ready` (this session holds the account's cross-signing keys),
  /// `elsewhere` (another session does) or `missing`.
  final String crossSigning;

  final bool thisSessionVerified;

  /// The current session first.
  final List<OwnSession> sessions;

  factory SecurityOverview.fromJson(Map<String, dynamic> json) =>
      SecurityOverview(
        keyBackup: json['key_backup'] as String,
        crossSigning: json['cross_signing'] as String,
        thisSessionVerified: json['this_session_verified'] as bool? ?? false,
        sessions: (json['sessions'] as List<dynamic>? ?? const <dynamic>[])
            .map(
                (e) => OwnSession.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'key_backup': keyBackup,
        'cross_signing': crossSigning,
        'this_session_verified': thisSessionVerified,
        'sessions': [for (final session in sessions) session.toJson()],
      };
}

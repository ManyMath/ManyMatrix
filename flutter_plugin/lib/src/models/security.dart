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

/// A verification request from another session, not answered yet.
class IncomingVerification {
  const IncomingVerification({
    required this.userId,
    required this.flowId,
    required this.deviceId,
    this.deviceName,
  });

  final String userId;
  final String flowId;
  final String deviceId;
  final String? deviceName;

  factory IncomingVerification.fromJson(Map<String, dynamic> json) =>
      IncomingVerification(
        userId: json['user_id'] as String,
        flowId: json['flow_id'] as String,
        deviceId: json['device_id'] as String,
        deviceName: json['device_name'] as String?,
      );
}

/// One emoji of the seven both sessions compare.
class SasEmoji {
  const SasEmoji({required this.symbol, required this.description});

  final String symbol;
  final String description;

  factory SasEmoji.fromJson(Map<String, dynamic> json) => SasEmoji(
        symbol: json['symbol'] as String,
        description: json['description'] as String,
      );
}

/// Where an emoji verification stands.
class VerificationStatus {
  const VerificationStatus({
    required this.state,
    this.weStarted = false,
    this.emojis = const <SasEmoji>[],
    this.cancelReason,
    this.cancelledByUs = false,
  });

  /// `waiting`, `incoming`, `ready`, `sas_offered`, `starting`, `compare`,
  /// `confirmed`, `done` or `cancelled`.
  final String state;
  final bool weStarted;
  final List<SasEmoji> emojis;
  final String? cancelReason;
  final bool cancelledByUs;

  factory VerificationStatus.fromJson(Map<String, dynamic> json) =>
      VerificationStatus(
        state: json['state'] as String,
        weStarted: json['we_started'] as bool? ?? false,
        emojis: (json['emojis'] as List<dynamic>? ?? const <dynamic>[])
            .map((e) => SasEmoji.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        cancelReason: json['cancel_reason'] as String?,
        cancelledByUs: json['cancelled_by_us'] as bool? ?? false,
      );
}

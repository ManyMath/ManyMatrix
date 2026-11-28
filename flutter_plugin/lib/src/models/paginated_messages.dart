import 'message_event.dart';
import 'reaction_event.dart';

/// Result of paginating messages in a room.
class PaginatedMessages {
  /// Message-like events in chronological order, oldest to newest.
  final List<MessageEvent> messages;

  /// Reactions found in the same page, oldest first.
  final List<ReactionEvent> reactions;
  final String? endToken;

  PaginatedMessages({
    required this.messages,
    this.reactions = const <ReactionEvent>[],
    this.endToken,
  });

  factory PaginatedMessages.fromJson(Map<String, dynamic> json) =>
      PaginatedMessages(
        messages: (json['messages'] as List<dynamic>)
            .map((e) => MessageEvent.fromJson(e as Map<String, dynamic>))
            .toList(),
        reactions: (json['reactions'] as List<dynamic>? ?? const <dynamic>[])
            .map((e) => ReactionEvent.fromJson(e as Map<String, dynamic>))
            .toList(),
        endToken: json['end_token'] as String?,
      );

  Map<String, dynamic> toJson() => {
        'messages': messages.map((e) => e.toJson()).toList(),
        'reactions': reactions.map((e) => e.toJson()).toList(),
        'end_token': endToken,
      };
}

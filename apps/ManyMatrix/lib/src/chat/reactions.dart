import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';

import '../matrix/bridge_service.dart';
import '../matrix/providers.dart';
import '../matrix/room_timeline.dart';

/// The reactions the React dialog offers.
const quickReactions = <String>['👍', '❤️', '😂', '🎉', '😮', '🙏'];

/// Whether the current service can send reactions.
bool canSendReactions(WidgetRef ref) =>
    ref.watch(matrixServiceProvider) is ReactionMatrixService;

/// Keys the user has already reacted with among [reactions].
Set<String> ownReactionKeys(
  List<ReactionEvent> reactions,
  String? currentUserId,
) {
  if (currentUserId == null) return const <String>{};
  return <String>{
    for (final reaction in reactions)
      if (reaction.sender == currentUserId) reaction.key,
  };
}

final _inFlight = <String>{};

/// Adds the user's [key] reaction to [message], or removes it when the user
/// has already reacted with that key.
Future<void> toggleReaction(
  BuildContext context,
  WidgetRef ref, {
  required MessageEvent message,
  required String key,
  required String currentUserId,
}) async {
  final service = ref.read(matrixServiceProvider);
  if (service is! ReactionMatrixService) return;
  final flightKey = '${message.eventId}\n$key';
  if (!_inFlight.add(flightKey)) return;
  final provider = roomTimelineProvider(message.roomId);
  final own = ref
      .read(provider)
      .valueOrNull
      ?.reactionsFor(message.eventId)
      .where((reaction) => reaction.sender == currentUserId)
      .where((reaction) => reaction.key == key)
      .firstOrNull;
  try {
    if (own != null) {
      await service.redact(message.roomId, own.eventId);
      if (!identical(ref.read(matrixServiceProvider), service)) return;
      ref.read(provider.notifier).removeLocalReaction(own.eventId);
    } else {
      final eventId = await (service as ReactionMatrixService).sendReaction(
        message.roomId,
        message.eventId,
        key,
      );
      if (!identical(ref.read(matrixServiceProvider), service)) return;
      ref
          .read(provider.notifier)
          .addLocalReaction(
            ReactionEvent(
              eventId: eventId,
              roomId: message.roomId,
              sender: currentUserId,
              relatesToEventId: message.eventId,
              key: key,
              timestamp: DateTime.now().millisecondsSinceEpoch,
            ),
          );
    }
  } on Object {
    if (!context.mounted) return;
    final text = own == null
        ? 'Could not add the reaction'
        : 'Could not remove the reaction';
    showMToast(
      context,
      duration: const Duration(seconds: 3),
      semanticLabel: text,
      builder: (_) => Text(text),
    );
  } finally {
    _inFlight.remove(flightKey);
  }
}

/// Lets the user pick one of [quickReactions]. Returns the chosen key.
Future<String?> showReactionPicker(
  BuildContext context, {
  required Set<String> ownKeys,
}) {
  return showMDialog<String>(
    context,
    semanticLabel: 'React',
    builder: (dialogContext) => MDialogContent(
      title: 'React',
      maxWidth: 360,
      content: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: <Widget>[
          for (final key in quickReactions)
            Semantics(
              selected: ownKeys.contains(key),
              child: MButton(
                variant: ownKeys.contains(key)
                    ? MButtonVariant.secondary
                    : MButtonVariant.outline,
                semanticLabel: ownKeys.contains(key)
                    ? 'Remove your $key reaction'
                    : 'React with $key',
                onPressed: () => Navigator.of(dialogContext).pop(key),
                child: Text(key, style: const TextStyle(fontSize: 20)),
              ),
            ),
        ],
      ),
      actions: <Widget>[
        MButton(
          variant: MButtonVariant.ghost,
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cancel'),
        ),
      ],
    ),
  );
}

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manyui/manyui.dart';
import 'package:manyui_hooks/manyui_hooks.dart';
import 'package:manymatrix/manymatrix.dart';

import '../matrix/bridge_service.dart';
import '../matrix/providers.dart';
import '../matrix/matrix_display.dart';

/// Room-info / member-list screen reachable from the chat header.
///
/// Shows room encryption status plus joined members with kick/ban actions
/// behind confirmation dialogs, offered only where the user's power level
/// allows them. The bridge has no unban or general role editing, so those
/// actions are absent here.
class RoomInfoPage extends HookConsumerWidget {
  const RoomInfoPage({required this.roomId, required this.roomName, super.key});

  final String roomId;
  final String roomName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final currentUserId = ref.watch(currentUserIdProvider);
    final members = ref.watch(roomMembersProvider(roomId));
    final rights = ref.watch(roomModerationRightsProvider(roomId));
    final name = ref.watch(roomDisplayNameProvider(roomId)) ?? roomName;
    final leaving = useState(false);
    final leaveError = useState<Object?>(null);

    Future<void> leaveRoom() async {
      if (leaving.value) return;
      final confirmed = await showMConfirmDialog(
        context,
        title: 'Leave "$name"?',
        message:
            'You will stop receiving messages from this room. You may need another invitation to return.',
        confirmLabel: 'Leave',
        confirmVariant: MButtonVariant.destructive,
      );
      if (!confirmed || !context.mounted) return;
      leaving.value = true;
      leaveError.value = null;
      final service = ref.read(matrixServiceProvider);
      try {
        await service.leaveRoom(roomId);
        if (!context.mounted ||
            !identical(ref.read(matrixServiceProvider), service)) {
          return;
        }
        final roomList = ref.read(roomListProvider.notifier);
        roomList.forgetRoom(roomId);
        ref.read(selectedRoomIdProvider.notifier).state = null;
        await roomList.refresh();
        if (!context.mounted ||
            !identical(ref.read(matrixServiceProvider), service)) {
          return;
        }
        Navigator.of(context).popUntil((route) => route.isFirst);
      } on Object catch (error) {
        if (context.mounted) leaveError.value = error;
      } finally {
        if (context.mounted) leaving.value = false;
      }
    }

    return MScaffold(
      header: MAppHeader(
        title: name,
        subtitle: 'Room info',
        leading: MIconButton(
          icon: MIconData.chevronLeft,
          label: 'Back to chat',
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: <Widget>[
          MButton(
            variant: MButtonVariant.destructiveOutline,
            size: MButtonSize.sm,
            onPressed: leaving.value ? null : leaveRoom,
            child: Text(leaving.value ? 'Leaving...' : 'Leave room'),
          ),
        ],
      ),
      body: CustomScrollView(
        slivers: <Widget>[
          if (leaveError.value != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
              sliver: SliverToBoxAdapter(
                child: MAlert(
                  title: 'Could not leave room',
                  variant: MAlertVariant.destructive,
                  message: '${leaveError.value}',
                ),
              ),
            ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
            sliver: SliverToBoxAdapter(
              child: _RoomIdentitySection(roomId: roomId, roomName: name),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            sliver: SliverToBoxAdapter(
              child: _EncryptionSection(roomId: roomId),
            ),
          ),
          const SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 8, 12, 4),
            sliver: SliverToBoxAdapter(child: MSectionHeader(title: 'Members')),
          ),
          members.when(
            loading: () => const SliverFillRemaining(
              hasScrollBody: false,
              child: Center(child: MLoadingState(message: 'Loading members')),
            ),
            error: (error, _) => SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: MAlert(
                  variant: MAlertVariant.destructive,
                  message: 'Could not load members: ${matrixErrorText(error)}',
                  maxWidth: 420,
                ),
              ),
            ),
            data: (userIds) {
              if (userIds.isEmpty) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      'No members found',
                      style: theme.typography.body.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                );
              }
              return SliverList(
                delegate: SliverChildBuilderDelegate((context, index) {
                  final userId = userIds[index];
                  final isSelf =
                      currentUserId != null && userId == currentUserId;
                  // Kick and Ban appear only for members the user outranks.
                  // While power levels load they stay hidden; when they
                  // cannot be read, the homeserver decides.
                  final known = rights.valueOrNull;
                  final unknown =
                      rights.hasError || (rights.hasValue && known == null);
                  return _MemberTile(
                    roomId: roomId,
                    userId: userId,
                    isSelf: isSelf,
                    canKick:
                        !isSelf &&
                        (unknown || (known?.canKick(userId) ?? false)),
                    canBan:
                        !isSelf &&
                        (unknown || (known?.canBan(userId) ?? false)),
                  );
                }, childCount: userIds.length),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _RoomIdentitySection extends ConsumerWidget {
  const _RoomIdentitySection({required this.roomId, required this.roomName});

  final String roomId;
  final String roomName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final details = ref.watch(roomDetailsProvider(roomId));
    final rights = ref.watch(roomModerationRightsProvider(roomId)).valueOrNull;
    final canEdit =
        ref.watch(matrixServiceProvider) is RoomSettingsService &&
        rights != null &&
        (rights.canSetName || rights.canSetTopic);

    return MInsetPanel(
      padding: const EdgeInsets.all(12),
      child: details.when(
        loading: () => const MSectionHeader(
          title: 'Identity',
          description: 'Loading room identity.',
        ),
        error: (error, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MSectionHeader(
              title: 'Identity',
              description: roomId,
              descriptionMaxLines: 2,
              actions: <Widget>[
                MButton(
                  variant: MButtonVariant.ghost,
                  onPressed: () => ref.invalidate(roomDetailsProvider(roomId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            MAlert(
              variant: MAlertVariant.destructive,
              message: 'Could not load room aliases: ${matrixErrorText(error)}',
            ),
          ],
        ),
        data: (details) => _RoomIdentityDetails(
          details: details,
          onEdit: canEdit
              ? () => showMDialog<void>(
                  context,
                  semanticLabel: 'Edit room',
                  builder: (context) => _EditRoomDialogBody(
                    roomId: roomId,
                    name: roomName,
                    topic: details.topic ?? '',
                    canSetName: rights.canSetName,
                    canSetTopic: rights.canSetTopic,
                  ),
                )
              : null,
        ),
      ),
    );
  }
}

class _RoomIdentityDetails extends StatelessWidget {
  const _RoomIdentityDetails({required this.details, this.onEdit});

  final RoomDetails details;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final aliases = details.aliases;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MSectionHeader(
          title: 'Identity',
          actions: <Widget>[
            if (onEdit != null)
              MButton(
                variant: MButtonVariant.ghost,
                size: MButtonSize.sm,
                onPressed: onEdit,
                semanticLabel: 'Edit room name and topic',
                child: const Text('Edit'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (details.topic case final topic?) ...<Widget>[
          _IdentityRow(label: 'Topic', value: topic, maxLines: 6),
          const SizedBox(height: 8),
        ],
        _IdentityRow(label: 'Room ID', value: details.roomId),
        const SizedBox(height: 8),
        if (details.canonicalAlias != null)
          _IdentityRow(label: 'Canonical alias', value: details.canonicalAlias!)
        else
          _IdentityRow(label: 'Canonical alias', value: 'Not set', muted: true),
        const SizedBox(height: 8),
        _IdentityRow(
          label: 'Aliases',
          value: aliases.isEmpty ? 'No aliases registered' : aliases.join(', '),
          muted: aliases.isEmpty,
        ),
      ],
    );
  }
}

/// Name and topic, each editable only when the user's power level allows
/// it. Saves only what changed.
class _EditRoomDialogBody extends HookConsumerWidget {
  const _EditRoomDialogBody({
    required this.roomId,
    required this.name,
    required this.topic,
    required this.canSetName,
    required this.canSetTopic,
  });

  final String roomId;
  final String name;
  final String topic;
  final bool canSetName;
  final bool canSetTopic;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final nameController = useMController<String>(name);
    final topicController = useMController<String>(topic);
    final nameFocus = useFocusNode();
    final topicFocus = useFocusNode();
    final saving = useState(false);
    final error = useState<String?>(null);

    Future<void> save() async {
      if (saving.value) return;
      final newName = nameController.value.trim();
      final newTopic = topicController.value.trim();
      final service = ref.read(matrixServiceProvider);
      if (service is! RoomSettingsService) return;
      final settings = service as RoomSettingsService;
      saving.value = true;
      error.value = null;
      try {
        if (canSetName && newName.isNotEmpty && newName != name) {
          await settings.setRoomName(roomId, newName);
        }
        if (canSetTopic && newTopic != topic.trim()) {
          await settings.setRoomTopic(roomId, newTopic);
        }
        if (!context.mounted ||
            !identical(ref.read(matrixServiceProvider), service)) {
          return;
        }
        ref.invalidate(roomDetailsProvider(roomId));
        await ref.read(roomListProvider.notifier).refresh();
        if (context.mounted) Navigator.of(context).pop();
      } on Object catch (err) {
        if (context.mounted) {
          error.value = 'Could not save: ${matrixErrorText(err)}';
        }
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return PopScope(
      canPop: !saving.value,
      child: MDialogContent(
        title: 'Edit room',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (canSetName) ...<Widget>[
              MField(
                label: 'Name',
                focusNode: nameFocus,
                enabled: !saving.value,
                child: MTextField(
                  controller: nameController,
                  focusNode: nameFocus,
                  placeholder: 'Room name',
                  semanticLabel: 'Room name',
                  enabled: !saving.value,
                  onSubmitted: (_) => save(),
                ),
              ),
              const SizedBox(height: 16),
            ],
            if (canSetTopic)
              MField(
                label: 'Topic',
                focusNode: topicFocus,
                enabled: !saving.value,
                child: MTextField(
                  controller: topicController,
                  focusNode: topicFocus,
                  placeholder: 'What this room is for',
                  semanticLabel: 'Room topic',
                  enabled: !saving.value,
                  onSubmitted: (_) => save(),
                ),
              ),
            if (error.value != null) ...<Widget>[
              const SizedBox(height: 12),
              MAlert(variant: MAlertVariant.destructive, message: error.value!),
            ],
          ],
        ),
        actions: <Widget>[
          MButton(
            variant: MButtonVariant.ghost,
            onPressed: saving.value ? null : () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          MButton(
            onPressed: saving.value ? null : save,
            child: Text(saving.value ? 'Saving...' : 'Save'),
          ),
        ],
      ),
    );
  }
}

class _IdentityRow extends StatelessWidget {
  const _IdentityRow({
    required this.label,
    required this.value,
    this.muted = false,
    this.maxLines = 2,
  });

  final String label;
  final String value;
  final bool muted;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = MTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: theme.typography.caption.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          overflow: TextOverflow.ellipsis,
          maxLines: maxLines,
          style: theme.typography.body.copyWith(
            color: muted ? theme.colors.mutedForeground : null,
          ),
        ),
      ],
    );
  }
}

class _EncryptionSection extends ConsumerStatefulWidget {
  const _EncryptionSection({required this.roomId});

  final String roomId;

  @override
  ConsumerState<_EncryptionSection> createState() => _EncryptionSectionState();
}

class _EncryptionSectionState extends ConsumerState<_EncryptionSection> {
  bool _enabling = false;
  Object? _enableError;

  @override
  Widget build(BuildContext context) {
    final encryption = ref.watch(roomEncryptionProvider(widget.roomId));

    return MInsetPanel(
      padding: const EdgeInsets.all(12),
      child: encryption.when(
        loading: () => const MSectionHeader(
          title: 'Encryption',
          description: 'Checking room encryption status.',
        ),
        error: (error, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MSectionHeader(
              title: 'Encryption',
              description: 'Room encryption status is unavailable.',
              actions: <Widget>[
                MButton(
                  variant: MButtonVariant.ghost,
                  onPressed: () =>
                      ref.invalidate(roomEncryptionProvider(widget.roomId)),
                  child: const Text('Retry'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            MAlert(
              variant: MAlertVariant.destructive,
              message: 'Could not check encryption: ${matrixErrorText(error)}',
            ),
          ],
        ),
        data: _buildEncryptionStatus,
      ),
    );
  }

  Widget _buildEncryptionStatus(bool encrypted) {
    // Enable encryption appears only when the user may turn it on. While
    // power levels load it stays hidden; when they cannot be read, the
    // homeserver decides.
    final rights = ref.watch(roomModerationRightsProvider(widget.roomId));
    final known = rights.valueOrNull;
    final unknown = rights.hasError || (rights.hasValue && known == null);
    final canEnable = unknown || (known?.canEnableEncryption ?? false);
    final forbidden = known != null && !known.canEnableEncryption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        MSectionHeader(
          title: 'Encryption',
          description: encrypted
              ? 'New messages in this room are encrypted.'
              : forbidden
              ? 'Encryption is off for this room. You do not have permission to turn it on.'
              : 'Encryption is off for this room. Once enabled, it cannot be turned off.',
          descriptionMaxLines: 4,
          status: MBadge(
            variant: encrypted
                ? MBadgeVariant.secondary
                : MBadgeVariant.outline,
            child: Text(encrypted ? 'Encrypted' : 'Off'),
          ),
          actions: encrypted || !canEnable
              ? const <Widget>[]
              : <Widget>[
                  MButton(
                    onPressed: _enabling ? null : _confirmEnableEncryption,
                    child: Text(
                      _enabling ? 'Enabling...' : 'Enable encryption',
                    ),
                  ),
                ],
        ),
        if (_enableError != null) ...<Widget>[
          const SizedBox(height: 12),
          MAlert(
            variant: MAlertVariant.destructive,
            message:
                'Could not enable encryption: ${matrixErrorText(_enableError!)}',
          ),
        ],
      ],
    );
  }

  Future<void> _confirmEnableEncryption() async {
    setState(() => _enableError = null);
    final confirmed = await showMConfirmDialog(
      context,
      title: 'Enable encryption?',
      message:
          'Room encryption cannot be turned off later. New messages will be encrypted once the change takes effect.',
      confirmLabel: 'Enable encryption',
    );
    if (!confirmed || !mounted) return;

    setState(() => _enabling = true);
    final service = ref.read(matrixServiceProvider);
    try {
      await service.enableEncryption(widget.roomId);
      if (!mounted || !identical(ref.read(matrixServiceProvider), service)) {
        return;
      }
      ref.invalidate(roomEncryptionProvider(widget.roomId));
    } on Object catch (error) {
      if (!mounted || !identical(ref.read(matrixServiceProvider), service)) {
        return;
      }
      setState(() => _enableError = error);
    } finally {
      if (mounted) {
        setState(() => _enabling = false);
      }
    }
  }
}

class _MemberTile extends ConsumerWidget {
  const _MemberTile({
    required this.roomId,
    required this.userId,
    required this.isSelf,
    required this.canKick,
    required this.canBan,
  });

  final String roomId;
  final String userId;
  final bool isSelf;
  final bool canKick;
  final bool canBan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final displayName = ref
        .watch(roomMemberNamesProvider(roomId))
        .valueOrNull?[userId];
    final name = displayName ?? userId;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: <Widget>[
          MAvatar(
            size: 32,
            fallback: Text(
              nameInitial(displayName ?? matrixUserDisplayName(userId)),
            ),
            semanticLabel: name,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  name,
                  style: theme.typography.body,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (displayName != null)
                  Text(
                    userId,
                    style: theme.typography.caption.copyWith(
                      color: theme.colors.mutedForeground,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          if (canKick)
            MButton(
              variant: MButtonVariant.ghost,
              onPressed: () => _confirmModeration(
                context,
                ref,
                action: _ModerationAction.kick,
              ),
              child: const Text('Kick'),
            ),
          if (canKick && canBan) const SizedBox(width: 4),
          if (canBan)
            MButton(
              variant: MButtonVariant.destructiveGhost,
              onPressed: () => _confirmModeration(
                context,
                ref,
                action: _ModerationAction.ban,
              ),
              child: const Text('Ban'),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmModeration(
    BuildContext context,
    WidgetRef ref, {
    required _ModerationAction action,
  }) async {
    final reasonController = MController<String>('');
    final reasonFocus = FocusNode();
    final verb = action == _ModerationAction.kick ? 'Kick' : 'Ban';
    final name =
        ref.read(roomMemberNamesProvider(roomId)).valueOrNull?[userId] ??
        userId;

    final confirmed = await showMConfirmDialog(
      context,
      title: '$verb "$name"?',
      message: action == _ModerationAction.kick
          ? 'This removes them from the room. They can rejoin if the room is '
                'public or they are re-invited.'
          : 'This removes them from the room and prevents them from rejoining '
                'until unbanned.',
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          MField(
            label: 'Reason (optional)',
            focusNode: reasonFocus,
            child: MTextField(
              focusNode: reasonFocus,
              controller: reasonController,
              placeholder: 'Reason',
              semanticLabel: 'Reason',
            ),
          ),
        ],
      ),
      confirmLabel: verb,
      confirmVariant: MButtonVariant.destructive,
    );

    final reason = reasonController.value.trim();
    reasonController.dispose();
    reasonFocus.dispose();
    if (!confirmed) return;

    final service = ref.read(matrixServiceProvider);
    try {
      if (action == _ModerationAction.kick) {
        await service.kick(
          roomId,
          userId,
          reason: reason.isEmpty ? null : reason,
        );
      } else {
        await service.ban(
          roomId,
          userId,
          reason: reason.isEmpty ? null : reason,
        );
      }
      if (!context.mounted ||
          !identical(ref.read(matrixServiceProvider), service)) {
        return;
      }
      ref
        ..invalidate(roomMembersProvider(roomId))
        ..invalidate(roomMemberNamesProvider(roomId));
    } on Object catch (error) {
      if (!context.mounted ||
          !identical(ref.read(matrixServiceProvider), service)) {
        return;
      }
      await showMDialog<void>(
        context,
        builder: (BuildContext ctx) => MDialogContent(
          title: 'Could not ${verb.toLowerCase()} "$name"',
          maxWidth: 380,
          content: MAlert(
            variant: MAlertVariant.destructive,
            message: matrixErrorText(error),
          ),
          actions: <Widget>[
            MButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('OK'),
            ),
          ],
        ),
      );
    }
  }
}

enum _ModerationAction { kick, ban }

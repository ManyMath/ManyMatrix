import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';

import '../matrix/bridge_service.dart';
import '../matrix/matrix_display.dart';
import '../matrix/providers.dart';
import 'backup.dart';
import 'verification.dart';

/// Opens the security page for the signed-in account.
Future<void> openSecurityPage(BuildContext context) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          const SecurityPage(),
    ),
  );
}

/// Message backup and the account's sessions.
class SecurityPage extends ConsumerWidget {
  const SecurityPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final overview = ref.watch(securityOverviewProvider);
    return MScaffold(
      header: MAppHeader(
        title: 'Security',
        leading: MIconButton(
          icon: MIconData.chevronLeft,
          label: 'Back',
          onPressed: () => Navigator.of(context).pop(),
        ),
        actions: <Widget>[
          MIconButton(
            icon: MIconData.refresh,
            label: 'Refresh',
            onPressed: () => ref.invalidate(securityOverviewProvider),
          ),
        ],
      ),
      body: overview.when(
        loading: () => const Center(
          child: MLoadingState(message: 'Checking backup and sessions'),
        ),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: MAlert(
              variant: MAlertVariant.destructive,
              message:
                  'Could not check backup and sessions: '
                  '${matrixErrorText(error)}',
              actions: <Widget>[
                MButton(
                  size: MButtonSize.sm,
                  variant: MButtonVariant.outline,
                  onPressed: () => ref.invalidate(securityOverviewProvider),
                  child: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
        data: (overview) => overview == null
            ? const Center(
                child: MEmptyState(
                  title: 'Not available',
                  description: 'This account cannot show backup or sessions.',
                ),
              )
            : _SecurityBody(overview: overview),
      ),
    );
  }
}

class _SecurityBody extends ConsumerWidget {
  const _SecurityBody({required this.overview});

  final SecurityOverview overview;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final muted = theme.typography.bodySmall.copyWith(
      color: theme.colors.mutedForeground,
    );

    final String backupText;
    final Widget? backupAction;
    switch (overview.keyBackup) {
      case 'on':
        backupText =
            'Backup is on. Your encrypted messages are backed up on your '
            'homeserver, locked with your recovery key.';
        backupAction = null;
      case 'available':
        backupText =
            'Your account has a backup, but this session does not use it '
            'yet. Enter your recovery key to read your earlier encrypted '
            'messages here.';
        backupAction = MButton(
          onPressed: () => showRestoreBackupDialog(context),
          child: const Text('Enter recovery key'),
        );
      default:
        backupText =
            'Backup is off. Without it, signing out of your last session '
            'loses your encrypted messages.';
        backupAction = MButton(
          onPressed: () => showSetUpBackupDialog(context),
          child: const Text('Set up backup'),
        );
    }

    final String sessionsText = switch (overview.crossSigning) {
      'ready' =>
        'Verify your other sessions to vouch for them. People you talk to '
            'can then trust messages from them.',
      'elsewhere' =>
        'Verify this session from one of your other sessions, or enter your '
            'recovery key.',
      _ => 'Set up backup to start verifying your sessions.',
    };
    final canVerify = overview.crossSigning != 'missing';

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
      children: <Widget>[
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                const MSectionHeader(title: 'Message backup'),
                const SizedBox(height: 8),
                Text(backupText, style: muted),
                if (backupAction != null) ...<Widget>[
                  const SizedBox(height: 12),
                  Align(alignment: Alignment.centerLeft, child: backupAction),
                ],
                const SizedBox(height: 28),
                const MSectionHeader(title: 'Sessions'),
                const SizedBox(height: 8),
                Text(sessionsText, style: muted),
                const SizedBox(height: 12),
                for (final session in overview.sessions)
                  _SessionRow(session: session, canVerify: canVerify),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionRow extends ConsumerWidget {
  const _SessionRow({required this.session, required this.canVerify});

  final OwnSession session;
  final bool canVerify;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = sessionLabel(session.displayName, session.deviceId);
    final name = session.displayName?.trim().isNotEmpty == true
        ? session.displayName!.trim()
        : session.deviceId;
    final details = <String>[
      if (name != session.deviceId) session.deviceId,
      if (session.isCurrent) 'This session',
    ].join(' · ');
    final offerVerify =
        canVerify &&
        !session.isCurrent &&
        !session.verified &&
        session.canVerify;

    return MListTile(
      title: Text(name),
      subtitle: details.isEmpty ? null : Text(details),
      semanticLabel:
          '$label, ${session.verified ? 'verified' : 'not verified'}'
          '${session.isCurrent ? ', this session' : ''}',
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          // Verified is the normal state; only an unverified session is
          // marked.
          if (!session.verified)
            const MBadge(
              variant: MBadgeVariant.outline,
              child: Text('Not verified'),
            ),
          if (offerVerify) ...<Widget>[
            const SizedBox(width: 8),
            MButton(
              size: MButtonSize.sm,
              variant: MButtonVariant.outline,
              onPressed: () => _verify(context, ref, label),
              child: const Text('Verify'),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _verify(
    BuildContext context,
    WidgetRef ref,
    String label,
  ) async {
    final service = ref.read(matrixServiceProvider);
    final userId = ref.read(currentUserIdProvider);
    if (service is! SecurityService || userId == null) return;
    final String flowId;
    try {
      flowId = await (service as SecurityService).requestSessionVerification(
        session.deviceId,
      );
    } on Object catch (error) {
      if (!context.mounted) return;
      await showMDialog<void>(
        context,
        builder: (ctx) => MDialogContent(
          title: 'Could not start verification',
          content: Text(matrixErrorText(error)),
          actions: <Widget>[
            MButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    if (!context.mounted) return;
    await showVerificationDialog(
      context,
      userId: userId,
      flowId: flowId,
      otherSession: label,
    );
    ref.invalidate(securityOverviewProvider);
  }
}

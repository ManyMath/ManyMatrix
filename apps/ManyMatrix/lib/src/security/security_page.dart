import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';

import '../matrix/matrix_display.dart';
import 'backup.dart';

/// Opens the security page for the signed-in account.
Future<void> openSecurityPage(BuildContext context) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      pageBuilder: (context, animation, secondaryAnimation) =>
          const SecurityPage(),
    ),
  );
}

/// Message backup for the signed-in account.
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
        loading: () =>
            const Center(child: MLoadingState(message: 'Checking backup')),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: MAlert(
              variant: MAlertVariant.destructive,
              message:
                  'Could not check backup: '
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
                  description: 'This account cannot show its backup.',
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
              ],
            ),
          ),
        ),
      ],
    );
  }
}

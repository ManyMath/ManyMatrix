import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';
import 'package:manyui_hooks/manyui_hooks.dart';

import '../login/login_page.dart';
import '../matrix/account.dart';
import '../matrix/bridge_service.dart';
import '../matrix/auth.dart';
import '../matrix/providers.dart';
import '../matrix/matrix_display.dart';
import '../security/backup.dart';
import '../security/security_page.dart';

/// Opens the saved-accounts switcher dialog.
Future<void> showAccountsDialog(BuildContext context) {
  return showMDialog<void>(
    context,
    builder: (BuildContext ctx) => const _AccountsDialogContent(),
  );
}

/// The signed-in user's display name, which other people see in rooms.
class _DisplayNameSection extends ConsumerWidget {
  const _DisplayNameSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final name = ref.watch(ownDisplayNameProvider);
    return name.when(
      loading: () => const MLoadingState(message: 'Loading your profile'),
      error: (error, _) => MAlert(
        variant: MAlertVariant.destructive,
        message: 'Could not load your display name: ${matrixErrorText(error)}',
      ),
      data: (name) => _DisplayNameEditor(key: ValueKey(name), saved: name),
    );
  }
}

class _DisplayNameEditor extends HookConsumerWidget {
  const _DisplayNameEditor({super.key, required this.saved});

  final String? saved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final controller = useMController<String>(saved ?? '');
    final value = useMControllerValue(controller);
    final focus = useFocusNode();
    final saving = useState(false);
    final error = useState<String?>(null);
    final userId = ref.watch(currentUserIdProvider);
    final changed = value.trim() != (saved ?? '');

    Future<void> save() async {
      if (saving.value || !changed) return;
      final service = ref.read(matrixServiceProvider);
      if (service is! ProfileService) return;
      saving.value = true;
      error.value = null;
      try {
        await (service as ProfileService).setOwnDisplayName(value.trim());
        if (!context.mounted ||
            !identical(ref.read(matrixServiceProvider), service)) {
          return;
        }
        ref
          ..invalidate(ownDisplayNameProvider)
          ..invalidate(roomMemberNamesProvider);
        await ref.read(roomListProvider.notifier).refresh();
      } on Object catch (err) {
        if (context.mounted) {
          error.value = 'Could not save: ${matrixErrorText(err)}';
        }
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MField(
          label: 'Display name',
          focusNode: focus,
          enabled: !saving.value,
          child: MTextField(
            controller: controller,
            focusNode: focus,
            placeholder: userId == null
                ? 'Your name'
                : matrixUserDisplayName(userId),
            semanticLabel: 'Display name',
            enabled: !saving.value,
            onSubmitted: (_) => save(),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'People in your rooms see this name.',
          style: theme.typography.caption.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        if (error.value != null) ...<Widget>[
          const SizedBox(height: 8),
          MAlert(variant: MAlertVariant.destructive, message: error.value!),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: MButton(
            size: MButtonSize.sm,
            onPressed: saving.value || !changed ? null : save,
            child: Text(saving.value ? 'Saving...' : 'Save name'),
          ),
        ),
      ],
    );
  }
}

/// Whether messages are backed up, with the way to the security page.
class _SecuritySection extends ConsumerWidget {
  const _SecuritySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final overview = ref.watch(securityOverviewProvider);
    final String status = switch (overview) {
      AsyncData(value: SecurityOverview(keyBackup: 'on')) => 'Backup is on.',
      AsyncData(value: SecurityOverview(keyBackup: 'available')) =>
        'This session is not using your backup yet.',
      AsyncData(value: SecurityOverview()) => 'Backup is off.',
      AsyncError() => 'Could not check backup.',
      _ => 'Checking backup.',
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const MSectionHeader(title: 'Security'),
        const SizedBox(height: 8),
        Text(
          status,
          style: theme.typography.bodySmall.copyWith(
            color: theme.colors.mutedForeground,
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: MButton(
            size: MButtonSize.sm,
            variant: MButtonVariant.outline,
            onPressed: () async {
              await openSecurityPage(context);
              ref.invalidate(securityOverviewProvider);
            },
            child: const Text('Backup and sessions'),
          ),
        ),
      ],
    );
  }
}

class _AccountsDialogContent extends ConsumerWidget {
  const _AccountsDialogContent();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final accounts = ref.watch(accountsProvider);
    final activeId = ref.watch(activeAccountIdProvider);
    final auth = ref.watch(authControllerProvider);
    final busy = auth is AuthAuthenticating || auth is AuthRestoring;
    final canEditProfile =
        auth is AuthAuthenticated &&
        ref.watch(matrixServiceProvider) is ProfileService;
    final canSeeSecurity =
        auth is AuthAuthenticated &&
        ref.watch(matrixServiceProvider) is SecurityService;

    return MDialogContent(
      title: 'Accounts',
      maxWidth: 420,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (canEditProfile) ...<Widget>[
            const _DisplayNameSection(),
            const SizedBox(height: 16),
          ],
          if (canSeeSecurity) ...<Widget>[
            const _SecuritySection(),
            const SizedBox(height: 16),
          ],
          if (canEditProfile) ...<Widget>[
            const MSectionHeader(title: 'Saved accounts'),
            const SizedBox(height: 8),
          ],
          if (accounts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(
                'No saved accounts yet.',
                style: theme.typography.bodySmall.copyWith(
                  color: theme.colors.mutedForeground,
                ),
              ),
            )
          else
            for (final SavedAccount a in accounts)
              _AccountRow(account: a, active: a.id == activeId, busy: busy),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: MButton(
              variant: MButtonVariant.outline,
              onPressed: busy ? null : () => _addAccount(context),
              child: const Text('Add account'),
            ),
          ),
        ],
      ),
      actions: <Widget>[
        if (activeId != null)
          MButton(
            variant: MButtonVariant.ghost,
            onPressed: busy
                ? null
                : () => _signOut(
                    context,
                    ref,
                    accounts
                        .where((SavedAccount a) => a.id == activeId)
                        .firstOrNull
                        ?.label,
                  ),
            child: const Text('Sign out'),
          ),
        MButton(
          variant: MButtonVariant.outline,
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  void _addAccount(BuildContext context) {
    Navigator.of(context).pop();
    Navigator.of(context).push(
      PageRouteBuilder<void>(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const _AddAccountRoute(),
      ),
    );
  }

  Future<void> _signOut(
    BuildContext context,
    WidgetRef ref,
    String? label,
  ) async {
    final confirmed = await showMConfirmDialog(
      context,
      title: label == null ? 'Sign out?' : 'Sign out of "$label"?',
      message:
          'This removes the saved session from this device. Other saved accounts remain available.',
      confirmLabel: 'Sign out',
      confirmVariant: MButtonVariant.destructive,
    );
    if (!confirmed || !context.mounted) return;
    Navigator.of(context).pop();
    await ref.read(authControllerProvider.notifier).signOut();
  }
}

/// Hosts [LoginPage] as a pushed route (rather than swapping `AuthGate`'s
/// child) so signing in to a second account doesn't disrupt whichever
/// account was already active. Pops itself once sign-in succeeds.
class _AddAccountRoute extends HookConsumerWidget {
  const _AddAccountRoute();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final originalAccountId = useMemoized(
      () => ref.read(activeAccountIdProvider),
      const <Object?>[],
    );
    final auth = ref.watch(authControllerProvider);
    final busy = auth is AuthAuthenticating || auth is AuthRestoring;
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (next is AuthAuthenticated &&
          ref.read(activeAccountIdProvider) != originalAccountId &&
          Navigator.canPop(context)) {
        Navigator.of(context).pop();
      }
    });
    return PopScope(
      canPop: !busy,
      child: LoginPage(
        restorePreviousAccountOnFailure: true,
        onCancel: () => Navigator.of(context).maybePop(),
      ),
    );
  }
}

class _AccountRow extends ConsumerWidget {
  const _AccountRow({
    required this.account,
    required this.active,
    required this.busy,
  });

  final SavedAccount account;
  final bool active;
  final bool busy;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final auth = ref.watch(authControllerProvider);
    final recovery = auth is AuthRecoveryNeeded ? auth : null;
    final allowForgetActive = auth is AuthUnauthenticated;

    return MListTile(
      title: Text(account.label),
      subtitle: Text(account.homeserverUrl),
      selected: active,
      onTap: active || busy
          ? null
          : () async {
              Navigator.of(context).pop();
              await ref
                  .read(authControllerProvider.notifier)
                  .switchAccount(account.id);
            },
      semanticLabel: 'Switch to ${account.label}',
      trailing: _trailing(context, ref, accounts, recovery, allowForgetActive),
    );
  }

  Widget? _trailing(
    BuildContext context,
    WidgetRef ref,
    List<SavedAccount> accounts,
    AuthRecoveryNeeded? recovery,
    bool allowForgetActive,
  ) {
    final recoveryForThisAccount = active && recovery?.accountId == account.id;
    final showForget =
        accounts.length > 1 ||
        !active ||
        recoveryForThisAccount ||
        (active && allowForgetActive);
    if (!recoveryForThisAccount && !showForget) return null;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (recoveryForThisAccount)
          MButton(
            variant: MButtonVariant.outline,
            size: MButtonSize.sm,
            onPressed: busy
                ? null
                : recovery is AuthNeedsReconnect
                ? () {
                    Navigator.of(context).pop();
                    ref.read(authControllerProvider.notifier).reconnectActive();
                  }
                : () => Navigator.of(context).pop(),
            child: Text(
              recovery is AuthNeedsReconnect ? 'Reconnect' : 'Sign in again',
            ),
          ),
        if (recoveryForThisAccount && showForget) const SizedBox(width: 8),
        if (showForget) _forgetButton(context, ref),
      ],
    );
  }

  Widget _forgetButton(BuildContext context, WidgetRef ref) {
    return MButton(
      variant: MButtonVariant.ghost,
      size: MButtonSize.sm,
      semanticLabel: 'Forget ${account.label}',
      onPressed: busy
          ? null
          : () async {
              final confirmed = await showMConfirmDialog(
                context,
                title: 'Forget "${account.label}"?',
                message:
                    'This removes the account and its saved session from this '
                    'device. You can add it again by signing in.',
                confirmLabel: 'Forget',
                confirmVariant: MButtonVariant.destructive,
              );
              if (confirmed) {
                try {
                  if (active) {
                    await ref.read(authControllerProvider.notifier).signOut();
                  } else {
                    await ref
                        .read(accountsControllerProvider)
                        .forget(account.id);
                  }
                } on Object catch (error) {
                  if (!context.mounted) return;
                  await showMDialog<void>(
                    context,
                    builder: (ctx) => MDialogContent(
                      title: 'Could not forget account',
                      maxWidth: 380,
                      content: MAlert(
                        variant: MAlertVariant.destructive,
                        message:
                            '${kIsWeb ? 'Close other ManyMatrix tabs and try '
                                      'again.\n\n' : ''}'
                            '${matrixErrorText(error)}',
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
            },
      child: MIcon(MIconData.close),
    );
  }
}

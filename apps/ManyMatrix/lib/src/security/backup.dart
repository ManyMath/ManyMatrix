import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';

import '../matrix/bridge_service.dart';
import '../matrix/matrix_display.dart';
import '../matrix/providers.dart';

/// Whether messages are backed up and the account's sessions. Null when the
/// service cannot tell.
final securityOverviewProvider = FutureProvider.autoDispose<SecurityOverview?>((
  ref,
) {
  final service = ref.watch(matrixServiceProvider);
  ref.watch(currentUserIdProvider);
  if (service is! SecurityService) return null;
  return (service as SecurityService).securityOverview();
});

/// Sets up message backup: explains the recovery key, asks for the account
/// password when the homeserver wants it, then shows the key once. Returns
/// whether a backup was set up.
Future<bool> showSetUpBackupDialog(BuildContext context) async {
  final done = await showMDialog<bool>(
    context,
    builder: (ctx) => const _SetUpBackupDialog(),
  );
  return done ?? false;
}

class _SetUpBackupDialog extends HookConsumerWidget {
  const _SetUpBackupDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final busy = useState(false);
    final error = useState<String?>(null);
    final needsPassword = useState(false);
    final recoveryKey = useState<String?>(null);
    final copied = useState(false);
    final password = useMemoized(() => MController<String>(''));
    useEffect(() => password.dispose, [password]);
    final passwordFocus = useFocusNode();

    Future<void> setUp() async {
      final service = ref.read(matrixServiceProvider);
      if (busy.value || service is! SecurityService) return;
      if (needsPassword.value && password.value.isEmpty) {
        error.value = 'Enter your password.';
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        final key = await (service as SecurityService).setUpKeyBackup(
          password: needsPassword.value ? password.value : null,
        );
        if (!context.mounted) return;
        recoveryKey.value = key;
        ref.invalidate(securityOverviewProvider);
      } on Object catch (err) {
        if (!context.mounted) return;
        if (isPasswordRequiredError(err) && !needsPassword.value) {
          needsPassword.value = true;
          passwordFocus.requestFocus();
        } else {
          error.value = 'Could not set up backup: ${matrixErrorText(err)}';
        }
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final key = recoveryKey.value;
    if (key != null) {
      return MDialogContent(
        title: 'Save your recovery key',
        maxWidth: 460,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            const Text(
              'Backup is on. Store this key somewhere safe, such as a '
              'password manager. You need it to read your encrypted messages '
              'on a new session, and ManyMatrix will not show it again.',
            ),
            const SizedBox(height: 16),
            Semantics(
              label: 'Recovery key',
              child: Text(
                key,
                style: theme.typography.body.copyWith(
                  fontFamily: 'monospace',
                  fontFamilyFallback: const <String>['Roboto Mono', 'Courier'],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerLeft,
              child: MButton(
                variant: MButtonVariant.outline,
                size: MButtonSize.sm,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: key));
                  if (context.mounted) copied.value = true;
                },
                child: Text(copied.value ? 'Copied' : 'Copy key'),
              ),
            ),
          ],
        ),
        actions: <Widget>[
          MButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('I saved the key'),
          ),
        ],
      );
    }

    return MDialogContent(
      title: 'Set up backup',
      maxWidth: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'Your encrypted messages are backed up on your homeserver, locked '
            'with a recovery key. You will see the key once, so have '
            'somewhere ready to store it.',
          ),
          if (needsPassword.value) ...<Widget>[
            const SizedBox(height: 16),
            MField(
              label: 'Password',
              focusNode: passwordFocus,
              enabled: !busy.value,
              description:
                  'Your homeserver asks for your account password '
                  'to set this up.',
              child: MSecretField(
                controller: password,
                focusNode: passwordFocus,
                placeholder: 'Password',
                semanticLabel: 'Password',
                enabled: !busy.value,
                autofillHints: const <String>[AutofillHints.password],
                onSubmitted: (_) => setUp(),
              ),
            ),
          ],
          if (error.value != null) ...<Widget>[
            const SizedBox(height: 12),
            MAlert(variant: MAlertVariant.destructive, message: error.value!),
          ],
        ],
      ),
      actions: <Widget>[
        MButton(
          variant: MButtonVariant.outline,
          onPressed: busy.value ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        MButton(
          onPressed: busy.value ? null : setUp,
          child: Text(busy.value ? 'Setting up...' : 'Set up backup'),
        ),
      ],
    );
  }
}

/// Joins the account's backup with its recovery key. Returns whether it
/// worked.
Future<bool> showRestoreBackupDialog(BuildContext context) async {
  final done = await showMDialog<bool>(
    context,
    builder: (ctx) => const _RestoreBackupDialog(),
  );
  return done ?? false;
}

class _RestoreBackupDialog extends HookConsumerWidget {
  const _RestoreBackupDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState(false);
    final error = useState<String?>(null);
    final key = useMemoized(() => MController<String>(''));
    useEffect(() => key.dispose, [key]);
    final keyFocus = useFocusNode();

    Future<void> restore() async {
      final service = ref.read(matrixServiceProvider);
      final value = key.value.trim();
      if (busy.value || service is! SecurityService) return;
      if (value.isEmpty) {
        error.value = 'Enter your recovery key.';
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        await (service as SecurityService).restoreKeyBackup(value);
        if (!context.mounted) return;
        ref.invalidate(securityOverviewProvider);
        Navigator.of(context).pop(true);
      } on Object catch (err) {
        if (!context.mounted) return;
        error.value =
            'That recovery key did not work. Check it and try again. '
            '(${matrixErrorText(err)})';
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return MDialogContent(
      title: 'Enter your recovery key',
      maxWidth: 460,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          const Text(
            'Enter the recovery key you saved when you set up backup. This '
            'session can then read your earlier encrypted messages, and your '
            'other sessions will see it as verified.',
          ),
          const SizedBox(height: 16),
          MField(
            label: 'Recovery key',
            focusNode: keyFocus,
            enabled: !busy.value,
            child: MSecretField(
              controller: key,
              focusNode: keyFocus,
              placeholder: 'Recovery key',
              semanticLabel: 'Recovery key',
              enabled: !busy.value,
              error: error.value != null,
              onSubmitted: (_) => restore(),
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
          variant: MButtonVariant.outline,
          onPressed: busy.value ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        MButton(
          onPressed: busy.value ? null : restore,
          child: Text(busy.value ? 'Restoring...' : 'Restore'),
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix/manymatrix.dart';
import 'package:manyui/manyui.dart';

import '../matrix/bridge_service.dart';
import '../matrix/matrix_display.dart';
import '../matrix/providers.dart';
import 'backup.dart';

/// How often a verification dialog asks where the verification stands. The
/// background sync delivers the other session's steps.
const verificationPollInterval = Duration(milliseconds: 700);

/// How often the app looks for requests from other sessions to verify this
/// one.
const incomingVerificationPollInterval = Duration(seconds: 3);

/// The bundled font that holds the 64 emoji of the Matrix verification
/// table, so the comparison draws without downloading a font.
const sasEmojiFontFamily = 'NotoColorEmojiSas';

/// How an emoji to compare is drawn.
const sasEmojiStyle = TextStyle(
  fontSize: 30,
  fontFamilyFallback: <String>[sasEmojiFontFamily],
);

/// How a message names a session: its display name with its ID, since
/// sessions of the same app share a name, or the ID alone.
String sessionLabel(String? displayName, String deviceId) {
  final name = displayName?.trim();
  return name == null || name.isEmpty ? deviceId : '$name ($deviceId)';
}

/// Follows one emoji verification to its end: starts or accepts the emoji
/// comparison when it is this session's turn, shows the emojis, and reports
/// the answer. Returns whether the session was verified.
Future<bool> showVerificationDialog(
  BuildContext context, {
  required String userId,
  required String flowId,
  required String otherSession,
}) async {
  final verified = await showMDialog<bool>(
    context,
    builder: (ctx) => _VerificationDialog(
      userId: userId,
      flowId: flowId,
      otherSession: otherSession,
    ),
  );
  return verified ?? false;
}

class _VerificationDialog extends HookConsumerWidget {
  const _VerificationDialog({
    required this.userId,
    required this.flowId,
    required this.otherSession,
  });

  final String userId;
  final String flowId;
  final String otherSession;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = MTheme.of(context);
    final status = useState<VerificationStatus?>(null);
    final error = useState<String?>(null);
    final answering = useState(false);
    // Steps this session takes by itself, each once.
    final stepsTaken = useMemoized(() => <String>{});
    final service = ref.watch(matrixServiceProvider);

    useEffect(() {
      if (service is! SecurityService) return null;
      final security = service as SecurityService;
      var stopped = false;
      Future<void> poll() async {
        try {
          final next = await security.verificationStatus(userId, flowId);
          if (stopped) return;
          status.value = next;
          if (next.state == 'ready' &&
              next.weStarted &&
              stepsTaken.add('start')) {
            await security.startEmojiComparison(userId, flowId);
          } else if (next.state == 'sas_offered' && stepsTaken.add('accept')) {
            await security.acceptEmojiComparison(userId, flowId);
          }
        } on Object catch (err) {
          if (!stopped) error.value = matrixErrorText(err);
        }
      }

      unawaited(poll());
      final timer = Timer.periodic(verificationPollInterval, (_) => poll());
      return () {
        stopped = true;
        timer.cancel();
      };
    }, <Object?>[service, userId, flowId]);

    final state = status.value?.state;
    final finished = state == 'done' || state == 'cancelled';

    Future<void> answer(bool match) async {
      if (answering.value || service is! SecurityService) return;
      answering.value = true;
      try {
        final security = service as SecurityService;
        if (match) {
          await security.confirmEmojiMatch(userId, flowId);
        } else {
          await security.reportEmojiMismatch(userId, flowId);
        }
        if (context.mounted) {
          status.value = await security.verificationStatus(userId, flowId);
        }
      } on Object catch (err) {
        if (context.mounted) error.value = matrixErrorText(err);
      } finally {
        if (context.mounted) answering.value = false;
      }
    }

    Future<void> close() async {
      if (!finished && service is SecurityService) {
        try {
          await (service as SecurityService).cancelVerification(userId, flowId);
        } on Object {
          // The other session may already have ended it.
        }
      }
      if (state == 'done') ref.invalidate(securityOverviewProvider);
      if (context.mounted) Navigator.of(context).pop(state == 'done');
    }

    final String message;
    switch (state) {
      case null || 'waiting':
        message =
            'Open $otherSession and accept the request there. This waits '
            'until you do.';
      case 'incoming' || 'ready':
        message = 'Waiting for $otherSession to start comparing emojis.';
      case 'sas_offered' || 'starting':
        message = 'Getting the emojis ready.';
      case 'compare':
        message =
            'Check that $otherSession shows the same emojis in the same '
            'order.';
      case 'confirmed':
        message = 'Waiting for $otherSession to confirm.';
      case 'done':
        message = '$otherSession is verified.';
      default:
        message = status.value!.cancelledByUs
            ? 'Verification stopped.'
            : '$otherSession stopped the verification.';
    }

    final emojis = status.value?.emojis ?? const <SasEmoji>[];
    return MDialogContent(
      title: 'Verify session',
      maxWidth: 520,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Semantics(liveRegion: true, child: Text(message)),
          if (state == 'compare' && emojis.isNotEmpty) ...<Widget>[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              spacing: 12,
              runSpacing: 12,
              children: <Widget>[
                for (final emoji in emojis)
                  SizedBox(
                    width: 64,
                    child: Column(
                      children: <Widget>[
                        ExcludeSemantics(
                          child: Text(emoji.symbol, style: sasEmojiStyle),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          emoji.description,
                          textAlign: TextAlign.center,
                          style: theme.typography.caption,
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          if (error.value != null && !finished) ...<Widget>[
            const SizedBox(height: 12),
            MAlert(
              variant: MAlertVariant.destructive,
              message: 'Something went wrong: ${error.value}',
            ),
          ],
        ],
      ),
      actions: <Widget>[
        if (state == 'compare') ...<Widget>[
          MButton(
            variant: MButtonVariant.destructiveOutline,
            onPressed: answering.value ? null : () => answer(false),
            child: const Text('They differ'),
          ),
          MButton(
            onPressed: answering.value ? null : () => answer(true),
            child: const Text('They match'),
          ),
        ] else
          MButton(
            variant: finished ? MButtonVariant.primary : MButtonVariant.outline,
            onPressed: close,
            child: Text(finished ? 'Close' : 'Cancel'),
          ),
      ],
    );
  }
}

/// Watches for requests from the account's other sessions to verify this
/// one, and offers each in a dialog.
class VerificationRequestListener extends HookConsumerWidget {
  const VerificationRequestListener({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final service = ref.watch(matrixServiceProvider);
    final userId = ref.watch(currentUserIdProvider);
    final seen = useMemoized(() => <String>{}, <Object?>[service, userId]);
    final showing = useRef(false);

    useEffect(() {
      if (service is! SecurityService || userId == null) return null;
      final security = service as SecurityService;
      var stopped = false;
      Future<void> check() async {
        if (showing.value) return;
        List<IncomingVerification> requests;
        try {
          requests = await security.incomingVerifications();
        } on Object {
          return;
        }
        // Only the account's own sessions; the dialog says as much.
        final request = requests
            .where((r) => r.userId == userId && !seen.contains(r.flowId))
            .firstOrNull;
        if (stopped || request == null || !context.mounted) return;
        seen.add(request.flowId);
        showing.value = true;
        try {
          await _offer(context, security, request);
        } finally {
          showing.value = false;
        }
      }

      final timer = Timer.periodic(
        incomingVerificationPollInterval,
        (_) => check(),
      );
      return () {
        stopped = true;
        timer.cancel();
      };
    }, <Object?>[service, userId]);

    return child;
  }

  static Future<void> _offer(
    BuildContext context,
    SecurityService security,
    IncomingVerification request,
  ) async {
    final other = sessionLabel(request.deviceName, request.deviceId);
    final accept = await showMDialog<bool>(
      context,
      builder: (ctx) => MDialogContent(
        title: 'Verify this session?',
        maxWidth: 440,
        content: Text(
          '$other, another session of your account, asks to verify this '
          'one. Go ahead only if you started this there.',
        ),
        actions: <Widget>[
          MButton(
            variant: MButtonVariant.outline,
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Not now'),
          ),
          MButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Verify'),
          ),
        ],
      ),
    );
    try {
      if (accept != true) {
        await security.cancelVerification(request.userId, request.flowId);
        return;
      }
      await security.acceptVerification(request.userId, request.flowId);
    } on Object {
      return;
    }
    if (!context.mounted) return;
    await showVerificationDialog(
      context,
      userId: request.userId,
      flowId: request.flowId,
      otherSession: other,
    );
  }
}

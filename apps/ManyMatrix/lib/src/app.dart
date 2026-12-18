import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manyui/manyui.dart';
import 'package:manyui_riverpod/manyui_riverpod.dart';

import 'login/login_page.dart';
import 'matrix/account.dart';
import 'matrix/auth.dart';
import 'matrix/providers.dart';
import 'platform/runtime.dart';
import 'rooms/rooms_page.dart';
import 'security/verification.dart';
import 'theme.dart';

class ManyMatrixApp extends ConsumerWidget {
  const ManyMatrixApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watchMThemeMode(themeModeProvider);
    // This provider loads persisted accounts once at startup. Mutations write
    // durably through AccountsController before publishing provider state.
    ref.watch(accountsLoaderProvider);
    return MWidgetsApp(
      title: 'ManyMatrix',
      theme: manyMatrixLightTheme(),
      darkTheme: manyMatrixDarkTheme(),
      themeMode: mode,
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          ReconnectingLine(child: child ?? const SizedBox.shrink()),
      home: const EngineGate(child: AuthGate()),
    );
  }
}

/// A line across the top of the app while sync is retrying after losing the
/// connection. It goes away once sync gets through again.
class ReconnectingLine extends ConsumerWidget {
  const ReconnectingLine({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final signedIn = ref.watch(authControllerProvider) is AuthAuthenticated;
    final reconnecting =
        signedIn && (ref.watch(syncReconnectingProvider).valueOrNull ?? false);
    final theme = MTheme.of(context);
    // The child keeps its place in the tree whether or not the line shows,
    // so nothing under it is rebuilt from scratch when the line comes and
    // goes.
    return Column(
      children: <Widget>[
        if (!reconnecting)
          const SizedBox.shrink()
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colors.muted,
              border: Border(bottom: BorderSide(color: theme.colors.border)),
            ),
            child: SafeArea(
              bottom: false,
              child: SizedBox(
                width: double.infinity,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      'Reconnecting...',
                      textAlign: TextAlign.center,
                      style: theme.typography.caption.copyWith(
                        color: theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: reconnecting,
            child: child,
          ),
        ),
      ],
    );
  }
}

/// Routes the shell by authentication state: splash while restoring a
/// persisted session, login when signed out, rooms when signed in.
/// Shows [child] unless the Matrix engine failed to start, in which case it
/// shows one plain screen that offers to try again.
class EngineGate extends ConsumerWidget {
  const EngineGate({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final startup = ref.watch(engineStartupProvider);
    if (!startup.hasError || startup.isLoading) return child;
    return EngineFailurePage(
      onReload: () {
        if (!reloadPage()) ref.invalidate(engineStartupProvider);
      },
    );
  }
}

class EngineFailurePage extends StatelessWidget {
  const EngineFailurePage({super.key, required this.onReload});

  final VoidCallback onReload;

  @override
  Widget build(BuildContext context) {
    return MScaffold(
      body: Center(
        child: MEmptyState(
          title: 'ManyMatrix could not start',
          description: 'Your saved accounts are still on this device.',
          actions: <Widget>[
            MButton(onPressed: onReload, child: const Text('Try again')),
          ],
        ),
      ),
    );
  }
}

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authControllerProvider);
    return switch (auth) {
      AuthRestoring() => const _RestoringSplash(),
      AuthAuthenticated() => const VerificationRequestListener(
        child: RoomsPage(),
      ),
      AuthUnauthenticated() ||
      AuthAuthenticating() ||
      AuthRecoveryNeeded() => const LoginPage(),
    };
  }
}

class _RestoringSplash extends StatelessWidget {
  const _RestoringSplash();

  @override
  Widget build(BuildContext context) {
    return const MScaffold(
      body: Center(
        child: MLoadingState(
          message: 'Restoring session...',
          semanticLabel: 'Restoring session',
        ),
      ),
    );
  }
}

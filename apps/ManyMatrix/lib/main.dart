import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'src/app.dart';
import 'src/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final theme = await loadThemeChoice();
  runApp(
    ProviderScope(
      overrides: [themeModeProvider.overrideWith((ref) => theme)],
      child: const ManyMatrixApp(),
    ),
  );
}

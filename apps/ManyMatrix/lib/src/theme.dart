import 'package:flutter/widgets.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manyui/manyui.dart';
import 'package:manyui_riverpod/manyui_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

final themeModeProvider = mThemeModeProvider;

const _themeChoiceKey = 'manymatrix.theme';

/// The theme to start in: the user's last choice, or the system's.
Future<MThemeMode> loadThemeChoice() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return switch (prefs.getString(_themeChoiceKey)) {
      'dark' => MThemeMode.dark,
      'light' => MThemeMode.light,
      _ => MThemeMode.system,
    };
  } on Object {
    return MThemeMode.system;
  }
}

/// Keeps the user's choice of theme for the next start.
final themeChoiceSaverProvider = Provider<Future<void> Function(MThemeMode)>(
  (ref) => (MThemeMode mode) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeChoiceKey, mode.name);
    } on Object {
      // The theme still changes for this session.
    }
  },
);

MThemeData manyMatrixLightTheme() {
  return MThemeData.workbenchLight(primary: const Color(0xFF2E7D32));
}

MThemeData manyMatrixDarkTheme() {
  return MThemeData.workbenchDark(primary: const Color(0xFF78C87C));
}

/// Header button that switches between the light and dark themes.
///
/// The icon and label name the theme a click switches to, judged from the
/// theme on screen. While the mode still follows the system, that is the
/// system brightness, so the first click on a dark system selects light.
/// The choice is kept for the next start.
class ThemeToggleButton extends ConsumerWidget {
  const ThemeToggleButton({super.key, this.size = MButtonSize.md});

  final MButtonSize size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dark = switch (ref.watchMThemeMode(themeModeProvider)) {
      MThemeMode.dark => true,
      MThemeMode.light => false,
      MThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    return MIconButton(
      onPressed: () {
        final next = dark ? MThemeMode.light : MThemeMode.dark;
        ref.setMThemeMode(next, themeModeProvider);
        ref.read(themeChoiceSaverProvider)(next);
      },
      label: dark ? 'Use light theme' : 'Use dark theme',
      icon: dark ? MIconData.sun : MIconData.moon,
      size: size,
    );
  }
}

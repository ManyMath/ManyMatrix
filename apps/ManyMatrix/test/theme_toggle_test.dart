import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix_app/src/theme.dart';
import 'package:manyui/manyui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<ProviderContainer> pumpToggle(
    WidgetTester tester,
    Brightness system,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = system;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final container = ProviderContainer();
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: Consumer(
          builder: (context, ref, _) => MWidgetsApp(
            debugShowCheckedModeBanner: false,
            theme: manyMatrixLightTheme(),
            darkTheme: manyMatrixDarkTheme(),
            themeMode: ref.watch(themeModeProvider),
            home: const ThemeToggleButton(),
          ),
        ),
      ),
    );
    return container;
  }

  MIconData icon(WidgetTester tester) =>
      tester.widget<MIconButton>(find.byType(MIconButton)).icon;
  String label(WidgetTester tester) =>
      tester.widget<MIconButton>(find.byType(MIconButton)).label;

  setUp(() => SharedPreferences.setMockInitialValues(<String, Object>{}));

  testWidgets('on a dark system the toggle offers and selects light', (
    tester,
  ) async {
    final container = await pumpToggle(tester, Brightness.dark);
    expect(container.read(themeModeProvider), MThemeMode.system);
    expect(icon(tester), MIconData.sun);
    expect(label(tester), 'Use light theme');

    await tester.tap(find.byType(MIconButton));
    await tester.pump();

    expect(container.read(themeModeProvider), MThemeMode.light);
    expect(icon(tester), MIconData.moon);
    expect(label(tester), 'Use dark theme');
  });

  testWidgets('on a light system the toggle offers and selects dark', (
    tester,
  ) async {
    final container = await pumpToggle(tester, Brightness.light);
    expect(icon(tester), MIconData.moon);

    await tester.tap(find.byType(MIconButton));
    await tester.pump();

    expect(container.read(themeModeProvider), MThemeMode.dark);
    expect(icon(tester), MIconData.sun);
  });

  testWidgets('the choice is kept for the next start', (tester) async {
    await pumpToggle(tester, Brightness.light);
    expect(await loadThemeChoice(), MThemeMode.system);

    await tester.tap(find.byType(MIconButton));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));

    expect(await loadThemeChoice(), MThemeMode.dark);
  });
}

// Desktop screenshots for the ManyMatrix.com showcase, taken from the native
// app. apps/ManyMatrix.com/tool/capture_showcase.sh runs this on Linux under
// Xvfb, against a local homeserver it has seeded with invented content:
//
//   flutter test integration_test/showcase_test.dart -d linux \
//     --dart-define=SHOWCASE_HOMESERVER=http://127.0.0.1:<port> \
//     --dart-define=SHOWCASE_PASSWORD=<Ada's throwaway password> \
//     --dart-define=SHOWCASE_OUT=<shots directory>
//
// It signs in as Ada through the sign-in form and writes, in light and dark,
// at the window's own size and pixel ratio (1152x720 at 2x, so 2304x1440):
//   desktop-*.png    Release planning, with the thread panel open
//   desktop-2-*.png  General, a busy room with threads and a mention
//
// The script sizes the window. This waits for that size, so the pictures are
// what the window shows.

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:integration_test/integration_test.dart';
import 'package:manymatrix_app/src/app.dart';
import 'package:manymatrix_app/src/theme.dart';

const _homeserver = String.fromEnvironment('SHOWCASE_HOMESERVER');
const _password = String.fromEnvironment('SHOWCASE_PASSWORD');
const _out = String.fromEnvironment('SHOWCASE_OUT');

const _logicalSize = Size(1152, 720);
const _pixelRatio = 2.0;

final _boundary = GlobalKey();

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // Draw every frame as the app asks for it, the way it runs outside a test.
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('showcase', (tester) async {
    if (_homeserver.isEmpty || _password.isEmpty || _out.isEmpty) {
      fail(
        'SHOWCASE_HOMESERVER, SHOWCASE_PASSWORD and SHOWCASE_OUT are required',
      );
    }
    final semantics = tester.ensureSemantics();
    await startApp(tester);
    await waitForWindow(tester);

    await waitFor(tester, find.text('Sign in to Matrix'));
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), _homeserver);
    await tester.enterText(fields.at(1), 'ada');
    await tester.enterText(fields.at(2), _password);
    await press(tester, find.text('Sign in'));

    // Every room listed, General with its mention.
    await waitFor(
      tester,
      find.bySemanticsLabel(RegExp(r'^Open room General, .*1 mention')),
    );
    await waitFor(
      tester,
      find.bySemanticsLabel(RegExp(r'^Open room Website, Sam Okafor:')),
    );

    // Release planning with the signing thread open, from the threads list.
    await press(tester, find.bySemanticsLabel(RegExp(r'^Threads(,|$)')));
    final signing = find.bySemanticsLabel(
      RegExp(r'^Open thread in Release planning, Signing check passed'),
    );
    await waitFor(tester, signing);
    await press(tester, signing);
    await waitFor(
      tester,
      find.text('Upgrade from 2.3 works on Ubuntu and Fedora.'),
    );
    await waitFor(
      tester,
      find.text('Draft changelog is in the docs folder now. Comments welcome.'),
    );
    await shoot(tester, 'desktop');

    // General: the lunch and offsite threads and the mention.
    await press(tester, find.bySemanticsLabel('Close thread'));
    await press(tester, find.bySemanticsLabel(RegExp(r'^Open room General,')));
    await waitFor(tester, find.text('Welcome, Mateo.'));
    await waitFor(
      tester,
      find.bySemanticsLabel(RegExp(r'^Open thread, 3 replies')),
    );
    await shoot(tester, 'desktop-2');
    semantics.dispose();
  });
}

Future<void> startApp(WidgetTester tester) async {
  final theme = await loadThemeChoice();
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundary,
      child: ProviderScope(
        overrides: [themeModeProvider.overrideWith((ref) => theme)],
        child: const ManyMatrixApp(),
      ),
    ),
  );
}

Future<void> waitForWindow(WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(seconds: 60));
  while (true) {
    final view = tester.view;
    final logical = view.physicalSize / view.devicePixelRatio;
    if (view.devicePixelRatio == _pixelRatio && logical == _logicalSize) return;
    if (DateTime.now().isAfter(deadline)) {
      fail(
        'the window is ${logical.width}x${logical.height} at '
        '${view.devicePixelRatio}x, not 1152x720 at 2x; run under GDK_SCALE=2 '
        'and size the window to 2304x1440',
      );
    }
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

Future<void> waitFor(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 90),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty) {
    if (DateTime.now().isAfter(deadline)) {
      // Leave a picture of where it stopped, outside the shots directory.
      final file = File(
        '${Directory.systemTemp.path}/manymatrix-showcase-desktop-failure.png',
      );
      await writePng(file);
      fail(
        'never appeared: ${finder.describeMatch(Plurality.one)} '
        '(picture of the window: ${file.path})',
      );
    }
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 200));
  }
}

// Writes <name>-light.png and <name>-dark.png from what the window shows.
Future<void> shoot(WidgetTester tester, String name) async {
  final dispatcher = tester.binding.platformDispatcher;
  // Let images, scrolling and the last sync round settle, with no field
  // focused. The taps above are touches, so nothing is left hovered.
  FocusManager.instance.primaryFocus?.unfocus();
  await settle(tester, const Duration(seconds: 3));
  for (final brightness in [Brightness.light, Brightness.dark]) {
    dispatcher.platformBrightnessTestValue = brightness;
    await settle(tester, const Duration(milliseconds: 1500));
    final file = File('$_out/$name-${brightness.name}.png');
    await writePng(file);
    // ignore: avoid_print
    print('captured ${file.path}');
  }
  dispatcher.clearPlatformBrightnessTestValue();
}

Future<void> settle(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  while (DateTime.now().isBefore(end)) {
    await tester.pump();
    await Future<void>.delayed(const Duration(milliseconds: 100));
  }
}

Future<void> writePng(File file) async {
  final boundary =
      _boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final image = await boundary.toImage(pixelRatio: view.devicePixelRatio);
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  await file.writeAsBytes(png!.buffer.asUint8List(), flush: true);
}

// Taps a control once the frames since the last step are drawn, so the
// control has caught up with them (a button enables once its form is filled
// in, for example), then lets the tap's own frames through.
Future<void> press(WidgetTester tester, Finder finder) async {
  await settle(tester, const Duration(milliseconds: 500));
  await tester.tap(finder);
  await settle(tester, const Duration(milliseconds: 500));
}

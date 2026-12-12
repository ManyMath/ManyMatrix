import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:manymatrix_app/src/app.dart';
import 'package:manymatrix_app/src/matrix/bridge_service.dart';
import 'package:manymatrix_app/src/matrix/providers.dart';
import 'package:manyui/manyui.dart';

/// Only the engine start is exercised; every other member is unused.
class _EngineService implements MatrixService, EngineStartupService {
  _EngineService(this.start);

  Future<void> Function() start;
  int starts = 0;

  @override
  Future<void> startEngine() {
    starts += 1;
    return start();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Widget _app(MatrixService service) => ProviderScope(
  overrides: [matrixServiceProvider.overrideWithValue(service)],
  child: const MWidgetsApp(
    debugShowCheckedModeBanner: false,
    home: EngineGate(child: Text('Signed-in app')),
  ),
);

void main() {
  testWidgets('shows the app while the engine starts and once it has', (
    tester,
  ) async {
    final started = Completer<void>();
    await tester.pumpWidget(_app(_EngineService(() => started.future)));
    expect(find.text('Signed-in app'), findsOneWidget);

    started.complete();
    await tester.pump();
    expect(find.text('Signed-in app'), findsOneWidget);
    expect(find.text('ManyMatrix could not start'), findsNothing);
  });

  testWidgets('a failed engine shows one plain screen with Try again', (
    tester,
  ) async {
    var fail = true;
    final service = _EngineService(
      () async => fail ? throw StateError('wasm missing') : null,
    );
    await tester.pumpWidget(_app(service));
    await tester.pump();

    expect(find.text('ManyMatrix could not start'), findsOneWidget);
    expect(
      find.textContaining('Your saved accounts are still'),
      findsOneWidget,
    );
    expect(find.textContaining('wasm'), findsNothing);
    expect(find.text('Signed-in app'), findsNothing);

    // Outside a browser, Try again starts the engine again in place.
    fail = false;
    await tester.tap(find.widgetWithText(MButton, 'Try again'));
    await tester.pump();
    await tester.pump();
    expect(service.starts, 2);
    expect(find.text('Signed-in app'), findsOneWidget);
  });

  testWidgets('an engine that never answers counts as failed', (tester) async {
    await tester.pumpWidget(
      _app(_EngineService(() => Completer<void>().future)),
    );
    await tester.pump(engineStartupTimeout - const Duration(seconds: 1));
    expect(find.text('Signed-in app'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    expect(find.text('ManyMatrix could not start'), findsOneWidget);
  });
}

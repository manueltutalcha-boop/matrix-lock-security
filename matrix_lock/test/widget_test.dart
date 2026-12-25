import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:matrix_lock/main.dart';
import 'package:matrix_lock/models/lock_config.dart';
import 'package:matrix_lock/screens/config_screen.dart';
import 'package:matrix_lock/screens/lock_screen.dart';
import 'package:matrix_lock/services/platform_bridge.dart';
import 'package:matrix_lock/widgets/matrix_atlas_effect.dart';
import 'package:matrix_lock/widgets/pattern_lock_grid.dart';
import 'package:matrix_lock/widgets/pin_pad_overlay.dart';

void main() {
  testWidgets('Config route shows dashboard options', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfigScreen(initialConfig: LockConfig()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Matrix Config'), findsOneWidget);
    expect(find.text('Negro OLED'), findsOneWidget);
    expect(find.text('Matrix'), findsOneWidget);
    expect(find.text('Imagen'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Buscar actualizaciones'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Buscar actualizaciones'), findsOneWidget);
  });

  testWidgets('Config protection gate unlocks with correct PIN', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfigScreen(
          initialConfig: LockConfig(
            protectConfig: true,
            configGuardType: 'pin',
            configPin: '2580',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Configuración protegida'), findsOneWidget);
    expect(find.byType(PinPadOverlay), findsOneWidget);

    for (final digit in ['2', '5', '8', '0']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(find.text('Matrix Config'), findsOneWidget);
  });

  testWidgets('Pure Black OLED mode omits Matrix animation for max battery', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MatrixLockScreen(
          initialConfig: LockConfig(backgroundMode: BackgroundMode.black),
        ),
      ),
    );

    expect(find.byType(MatrixLockScreen), findsOneWidget);
    expect(find.byType(MatrixAtlasEffect), findsNothing);
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      Colors.black,
    );
  });

  testWidgets('Matrix mode renders MatrixAtlasEffect and unlocks via volume', (
    WidgetTester tester,
  ) async {
    var unlockCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          if (call.method == 'unlockScreen') {
            unlockCalled = true;
            return true;
          }
          if (call.method == 'getConfig') {
            return const LockConfig().toMap();
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, null),
    );

    await tester.pumpWidget(
      const MatrixLockApp(initialRouteOverride: '/lock'),
    );
    await tester.pump();

    expect(find.byType(MatrixAtlasEffect), findsOneWidget);

    for (final key in [
      LogicalKeyboardKey.audioVolumeUp,
      LogicalKeyboardKey.audioVolumeUp,
      LogicalKeyboardKey.audioVolumeDown,
      LogicalKeyboardKey.audioVolumeDown,
      LogicalKeyboardKey.audioVolumeDown,
    ]) {
      await tester.sendKeyDownEvent(key);
      await tester.sendKeyUpEvent(key);
    }

    expect(unlockCalled, isTrue);
  });

  testWidgets('PIN unlock mode unlocks when expected PIN is entered', (
    WidgetTester tester,
  ) async {
    var unlockCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          if (call.method == 'unlockScreen') {
            unlockCalled = true;
          }
          return true;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, null),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MatrixLockScreen(
          initialConfig: LockConfig(
            backgroundMode: BackgroundMode.black,
            unlockMethod: UnlockMethod.pin,
            pinCode: '4321',
          ),
        ),
      ),
    );

    // Tap anywhere to bring up the OLED PIN pad
    await tester.tapAt(const Offset(200, 200));
    await tester.pumpAndSettle();
    expect(find.byType(PinPadOverlay), findsOneWidget);

    for (final digit in ['4', '3', '2', '1']) {
      await tester.tap(find.text(digit));
      await tester.pump();
    }

    expect(unlockCalled, isTrue);
  });

  testWidgets('Hidden 3x3 pattern mode mounts PatternLockGrid', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MatrixLockScreen(
          initialConfig: LockConfig(
            backgroundMode: BackgroundMode.black,
            unlockMethod: UnlockMethod.pattern,
            patternHidden: true,
          ),
        ),
      ),
    );

    expect(find.byType(PatternLockGrid), findsOneWidget);
  });

  testWidgets('Long press sector unlocks after configured duration', (
    WidgetTester tester,
  ) async {
    var unlockCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          if (call.method == 'unlockScreen') {
            unlockCalled = true;
            return true;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, null),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: MatrixLockScreen(
          initialConfig: LockConfig(
            backgroundMode: BackgroundMode.black,
            unlockMethod: UnlockMethod.longPress,
            longPressSector: LongPressSector.center,
            longPressDurationMs: 600,
            longPressHidden: false,
          ),
        ),
      ),
    );

    final gesture = await tester.startGesture(
      tester.getCenter(find.byType(MatrixLockScreen)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await gesture.up();
    await tester.pump();

    expect(unlockCalled, isTrue);
  });
}

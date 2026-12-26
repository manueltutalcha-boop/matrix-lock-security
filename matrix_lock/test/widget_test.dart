import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:matrix_lock/main.dart';
import 'package:matrix_lock/models/lock_config.dart';
import 'package:matrix_lock/screens/app_lock_picker_screen.dart';
import 'package:matrix_lock/screens/config_screen.dart';
import 'package:matrix_lock/screens/lock_screen.dart';
import 'package:matrix_lock/services/platform_bridge.dart';
import 'package:matrix_lock/widgets/matrix_atlas_effect.dart';
import 'package:matrix_lock/widgets/pattern_lock_grid.dart';
import 'package:matrix_lock/widgets/pin_pad_overlay.dart';

void main() {
  testWidgets('Config route shows App Lock, OLED modes, Recovery, and Updates', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: ConfigScreen(initialConfig: LockConfig()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Matrix Config'), findsOneWidget);
    expect(find.text('Bloquear apps protegidas'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Negro OLED'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Negro OLED'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('Paso 1: Pregunta secreta'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Paso 1: Pregunta secreta'), findsOneWidget);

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
    expect(find.text('¿Olvidaste tu clave?'), findsOneWidget);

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
            unlockMethod: UnlockMethod.pin,
            pinCode: '4321',
          ),
        ),
      ),
    );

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

  testWidgets('App Lock mode renders pattern guard and 2-step recovery flow', (
    WidgetTester tester,
  ) async {
    var biometricCalled = false;
    var unlockCalled = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          if (call.method == 'verifyRecoveryAnswer') {
            return call.arguments == 'firulais';
          }
          if (call.method == 'authenticateBiometric') {
            biometricCalled = true;
            return {'success': true, 'error': null};
          }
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
            lockMode: 'app_lock',
            targetPackage: 'com.whatsapp',
            targetAppColorValue: 0xFF25D366,
            appUnlockMethod: AppUnlockMethod.pattern,
            hasRecoveryQuestion: true,
            recoveryQuestion: '¿Nombre de tu primera mascota?',
            biometricRecoveryEnabled: true,
            biometricAvailable: true,
          ),
        ),
      ),
    );

    expect(find.text('Acceso protegido'), findsOneWidget);
    expect(find.byType(PatternLockGrid), findsOneWidget);

    // Open 2-step recovery
    await tester.tap(find.text('¿Olvidaste tu clave?'));
    await tester.pumpAndSettle();
    expect(find.text('¿Nombre de tu primera mascota?'), findsOneWidget);

    // Enter wrong answer -> reveals Step 2 fingerprint fallback
    await tester.enterText(find.byType(TextField), 'incorrecta');
    await tester.tap(find.text('Verificar respuesta'));
    await tester.pumpAndSettle();
    expect(find.text('Desbloquear con huella dactilar'), findsOneWidget);

    // Tap fingerprint fallback -> verifies and lets user unlock
    await tester.tap(find.text('Desbloquear con huella dactilar'));
    await tester.pumpAndSettle();
    expect(biometricCalled, isTrue);
    expect(find.text('Identidad verificada'), findsOneWidget);

    await tester.tap(find.text('Solo desbloquear'));
    await tester.pumpAndSettle();
    expect(unlockCalled, isTrue);
  });

  testWidgets('Shielded notification overlay shows Notificación and blinking call dot', (
    WidgetTester tester,
  ) async {
    String? openedPkg;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          if (call.method == 'openShieldedAlert') {
            openedPkg = call.arguments as String?;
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
            shieldedAlerts: [
              ShieldedAlert(
                packageName: 'com.whatsapp',
                colorValue: 0xFF25D366,
                isCall: true,
                count: 1,
                timestampMs: 1000,
              ),
              ShieldedAlert(
                packageName: 'com.instagram.android',
                colorValue: 0xFFE1306C,
                isCall: false,
                count: 2,
                timestampMs: 900,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));

    // Only displays "Notificación" (no app names or message content)
    expect(find.text('Notificación'), findsNWidgets(2));
    expect(find.text('WhatsApp'), findsNothing);
    expect(find.byType(FadeTransition), findsAtLeastNWidgets(1));

    await tester.tap(find.text('Notificación').first);
    await tester.pump();
    expect(openedPkg, 'com.whatsapp');
  });

  testWidgets('AppLockPickerScreen searches and toggles locked apps', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AppLockPickerScreen(
          initialConfig: LockConfig(),
          initialApps: [
            InstalledAppInfo(
              packageName: 'com.whatsapp',
              appName: 'WhatsApp',
              locked: false,
              defaultColorValue: 0xFF25D366,
              colorValue: 0xFF25D366,
            ),
            InstalledAppInfo(
              packageName: 'com.instagram.android',
              appName: 'Instagram',
              locked: true,
              defaultColorValue: 0xFFE1306C,
              colorValue: 0xFFE1306C,
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('WhatsApp'), findsOneWidget);
    expect(find.text('Instagram'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'insta');
    await tester.pumpAndSettle();
    expect(find.text('Instagram'), findsOneWidget);
    expect(find.text('WhatsApp'), findsNothing);
  });
}

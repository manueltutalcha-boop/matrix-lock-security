import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:matrix_lock/main.dart';
import 'package:matrix_lock/models/lock_config.dart';
import 'package:matrix_lock/screens/config_screen.dart';
import 'package:matrix_lock/screens/lock_screen.dart';
import 'package:matrix_lock/screens/notification_apps_picker_screen.dart';
import 'package:matrix_lock/services/platform_bridge.dart';
import 'package:matrix_lock/widgets/matrix_atlas_effect.dart';
import 'package:matrix_lock/widgets/pattern_lock_grid.dart';
import 'package:matrix_lock/widgets/pin_pad_overlay.dart';
import 'package:matrix_lock/widgets/update_popup_dialog.dart';

void main() {
  testWidgets(
    'ConfigScreen navigates across 4 bottom tabs and has no App Lock UI',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ConfigScreen(
            initialConfig: LockConfig(),
            initialPermissions: PermissionStatus(
              notificationListener: true,
              notificationListenerConnected: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Tab 0: Inicio
      expect(find.text('Matrix Config'), findsOneWidget);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Protector de pantalla activo'), findsOneWidget);
      expect(find.text('Bloquear apps protegidas'), findsNothing);
      expect(find.text('Acceso directo: Bloquear Apps'), findsNothing);

      // Switch to Tab 1: Notificaciones
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Notificaciones'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Escudo conectado y activo'), findsOneWidget);
      expect(find.text('Ocultar notificaciones y llamadas'), findsOneWidget);

      // Switch to Tab 2: Bloqueo
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Bloqueo'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Negro OLED'), findsOneWidget);
      expect(find.text('Fondo y ahorro de batería'), findsOneWidget);

      // Switch to Tab 3: Ajustes
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Ajustes'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Paso 1: Pregunta secreta'), findsOneWidget);
      expect(find.textContaining('Accesibilidad'), findsNothing);
    },
  );

  testWidgets(
    'Notifications tab shows reconnect button when disconnected and runs live tests',
    (WidgetTester tester) async {
      var reconnected = false;
      final testedCalls = <bool>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
            if (call.method == 'reconnectNotificationShield') {
              reconnected = true;
              return {
                'overlay': true,
                'notifications': true,
                'installPackages': true,
                'batteryIgnored': true,
                'notificationListener': true,
                'notificationListenerConnected': true,
                'biometricAvailable': true,
                'serviceRunning': true,
              };
            }
            if (call.method == 'testPrivateNotification') {
              testedCalls.add(call.arguments as bool);
              return true;
            }
            if (call.method == 'getPermissionStatus') {
              return {
                'notificationListener': true,
                'notificationListenerConnected': reconnected,
              };
            }
            if (call.method == 'getShortcutStatus') {
              return {'deviceLock': true};
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(PlatformBridge.channel, null),
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: ConfigScreen(
            initialConfig: LockConfig(),
            initialPermissions: PermissionStatus(
              notificationListener: true,
              notificationListenerConnected: false,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Notificaciones'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Escudo desconectado por el sistema'), findsOneWidget);
      await tester.tap(find.text('Reconectar escudo ahora'));
      await tester.pumpAndSettle();

      expect(reconnected, isTrue);
      expect(find.text('Escudo conectado y activo'), findsOneWidget);

      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await tester.drag(find.byType(ListView).first, const Offset(0, -350));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Probar mensaje'));
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Probar llamada'));
      await tester.pumpAndSettle();

      expect(testedCalls, [false, true]);
    },
  );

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

  testWidgets(
    'Private notification unlock mode renders guard and 2-step recovery flow',
    (WidgetTester tester) async {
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
              lockMode: 'notification_unlock',
              targetPackage: 'com.whatsapp',
              targetAppColorValue: 0xFF25D366,
              unlockMethod: UnlockMethod.pattern,
              hasRecoveryQuestion: true,
              recoveryQuestion: '¿Nombre de tu primera mascota?',
              biometricRecoveryEnabled: true,
              biometricAvailable: true,
            ),
          ),
        ),
      );

      expect(find.text('Notificación privada'), findsOneWidget);
      expect(find.byType(PatternLockGrid), findsOneWidget);

      await tester.tap(find.text('¿Olvidaste tu clave?'));
      await tester.pumpAndSettle();
      expect(find.text('¿Nombre de tu primera mascota?'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'incorrecta');
      await tester.tap(find.text('Verificar respuesta'));
      await tester.pumpAndSettle();
      expect(find.text('Desbloquear con huella dactilar'), findsOneWidget);

      await tester.tap(find.text('Desbloquear con huella dactilar'));
      await tester.pumpAndSettle();
      expect(biometricCalled, isTrue);
      expect(find.text('Identidad verificada'), findsOneWidget);

      await tester.tap(find.text('Solo desbloquear'));
      await tester.pumpAndSettle();
      expect(unlockCalled, isTrue);
    },
  );

  testWidgets(
    'Shielded notification overlay shows Notificación and blinking call dot',
    (WidgetTester tester) async {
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

      expect(find.text('Notificación'), findsNWidgets(2));
      expect(find.text('WhatsApp'), findsNothing);
      expect(find.byType(FadeTransition), findsAtLeastNWidgets(1));

      await tester.tap(find.text('Notificación').first);
      await tester.pump();
      expect(openedPkg, 'com.whatsapp');
    },
  );

  testWidgets(
    'NotificationAppsPickerScreen searches and toggles private apps',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: NotificationAppsPickerScreen(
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
    },
  );

  testWidgets(
    'Ajustes tab shows MC Digital Solutions / Manuel Criollo footer with direct Instagram and WhatsApp links (no Facebook)',
    (WidgetTester tester) async {
      final openedUrls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
            if (call.method == 'openExternalUrl') {
              openedUrls.add(call.arguments as String);
              return true;
            }
            return null;
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(PlatformBridge.channel, null),
      );

      await tester.pumpWidget(
        const MaterialApp(home: ConfigScreen(initialConfig: LockConfig())),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text('Ajustes'),
        ),
      );
      await tester.pumpAndSettle();

      final settingsScrollable = find.byType(Scrollable).last;
      await tester.scrollUntilVisible(
        find.text('Matrix Lock Security • v1.4.0'),
        300,
        scrollable: settingsScrollable,
      );
      await tester.ensureVisible(find.text('Matrix Lock Security • v1.4.0'));
      await tester.pumpAndSettle();

      expect(find.text('MC Digital Solutions'), findsOneWidget);
      expect(find.text('Manuel Criollo'), findsOneWidget);
      expect(find.text('Contacto: +57 322 6406370'), findsOneWidget);
      expect(find.text('Instagram  •  @mcdigitalsolutions23'), findsOneWidget);
      expect(find.text('WhatsApp  •  +57 322 6406370'), findsOneWidget);
      expect(find.textContaining('Facebook'), findsNothing);

      await tester.ensureVisible(
        find.text('Instagram  •  @mcdigitalsolutions23'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Instagram  •  @mcdigitalsolutions23'));
      await tester.pump();

      await tester.ensureVisible(find.text('WhatsApp  •  +57 322 6406370'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('WhatsApp  •  +57 322 6406370'));
      await tester.pump();

      expect(openedUrls, [
        'https://www.instagram.com/mcdigitalsolutions23?bqrl=NmF3MWgxOXFpb2l2',
        'https://wa.me/573226406370',
      ]);
    },
  );

  testWidgets('Inicio tab toggles and pins Bloquear Pantalla shortcut only', (
    WidgetTester tester,
  ) async {
    bool? lastDeviceLockToggle;
    var pinnedDevice = false;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(PlatformBridge.channel, (call) async {
          switch (call.method) {
            case 'setDeviceLockShortcut':
              lastDeviceLockToggle = call.arguments as bool;
              return {'deviceLock': lastDeviceLockToggle};
            case 'pinDeviceLockShortcut':
              pinnedDevice = true;
              return true;
          }
          return null;
        });
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(PlatformBridge.channel, null),
    );

    await tester.pumpWidget(
      const MaterialApp(home: ConfigScreen(initialConfig: LockConfig())),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ListView).first, const Offset(0, -320));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Acceso directo: Bloquear Pantalla'));
    await tester.pumpAndSettle();
    expect(lastDeviceLockToggle, isFalse);

    ScaffoldMessenger.of(
      tester.element(find.byType(Scaffold)),
    ).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Fijar "Bloquear Pantalla" en Inicio'));
    await tester.pumpAndSettle();
    expect(pinnedDevice, isTrue);
  });

  testWidgets(
    'Update popup offers Actualizar / Más tarde and auto-closes after 5s',
    (WidgetTester tester) async {
      bool? dialogResult;
      const info = UpdateInfo(
        available: true,
        currentVersion: '1.4.0',
        currentCode: 7,
        latestVersion: '1.4.1',
        releaseNotes: 'Mejoras de navegación y notificaciones.',
        downloadUrl: 'https://example.com/app.apk',
        htmlUrl: 'https://example.com/release',
        assetName: 'app.apk',
        assetSize: 1000,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  dialogResult = await showUpdatePopupDialog(
                    context,
                    info: info,
                    accentColor: const Color(0xFF00FF41),
                    autoCloseSeconds: 5,
                  );
                },
                child: const Text('Abrir'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Abrir'));
      await tester.pumpAndSettle();

      expect(find.text('Actualización disponible'), findsOneWidget);
      expect(find.text('Actualizar'), findsOneWidget);
      expect(find.text('Más tarde'), findsOneWidget);

      await tester.pump(const Duration(milliseconds: 5200));
      await tester.pumpAndSettle();

      expect(find.text('Actualización disponible'), findsNothing);
      expect(dialogResult, isFalse);
    },
  );
}

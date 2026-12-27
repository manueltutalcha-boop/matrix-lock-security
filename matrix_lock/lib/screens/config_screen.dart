import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/lock_config.dart';
import '../services/platform_bridge.dart';
import '../widgets/pattern_lock_grid.dart';
import '../widgets/pin_pad_overlay.dart';
import '../widgets/recovery_dialog.dart';
import '../widgets/update_popup_dialog.dart';
import 'notification_apps_picker_screen.dart';

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({
    super.key,
    this.initialConfig,
    this.initialPermissions,
    this.openUpdatesOnStart = false,
  });

  final LockConfig? initialConfig;
  final PermissionStatus? initialPermissions;
  final bool openUpdatesOnStart;

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  static const List<int> _matrixPalette = [
    0xFF00FF41, // Classic Matrix Green
    0xFF00C832, // Soft OLED Green
    0xFF00E5FF, // Cyber Cyan
    0xFFFFB300, // Amber Terminal
    0xFFFF3D3D, // Red Alert
  ];

  static const List<String> _suggestedQuestions = [
    '¿Cuál fue el nombre de tu primera mascota?',
    '¿En qué ciudad naciste?',
    '¿Cuál es tu comida favorita?',
    '¿Cuál es el segundo nombre de tu mamá?',
  ];

  static const String _instagramUrl =
      'https://www.instagram.com/mcdigitalsolutions23?bqrl=NmF3MWgxOXFpb2l2';
  static const String _whatsappUrl = 'https://wa.me/573226406370';

  final GlobalKey _updatesSectionKey = GlobalKey();

  int _currentTab = 0;
  LockConfig _config = const LockConfig();
  PermissionStatus _permissions = const PermissionStatus();
  ShortcutStatus _shortcuts = const ShortcutStatus();
  bool _loading = true;
  bool _configUnlocked = false;
  bool _guardError = false;
  bool _reconnectingShield = false;

  UpdateInfo? _updateInfo;
  bool _checkingUpdates = false;
  bool _downloadingUpdate = false;
  int _downloadProgress = 0;
  bool _updatePopupShown = false;

  final ValueNotifier<List<String>> _recordingPattern =
      ValueNotifier<List<String>>([]);

  @override
  void initState() {
    super.initState();
    PlatformBridge.channel.setMethodCallHandler(_onNativeCall);
    _initScreen();
  }

  Future<void> _initScreen() async {
    if (widget.initialConfig != null) {
      _config = widget.initialConfig!;
      if (widget.initialPermissions != null) {
        _permissions = widget.initialPermissions!;
      }
      _configUnlocked = !_config.protectConfig;
      _loading = false;
      setState(() {});
      return;
    }

    final results = await Future.wait([
      PlatformBridge.getConfig(),
      PlatformBridge.getPermissionStatus(),
      PlatformBridge.consumeLaunchUpdateFlag(),
      PlatformBridge.getShortcutStatus(),
    ]);
    if (!mounted) return;

    final config = results[0] as LockConfig;
    final permissions = results[1] as PermissionStatus;
    final launchedToUpdates =
        (results[2] as bool) || widget.openUpdatesOnStart;
    final shortcuts = results[3] as ShortcutStatus;

    setState(() {
      _config = config;
      _permissions = permissions;
      _shortcuts = shortcuts;
      _configUnlocked = !config.protectConfig;
      if (launchedToUpdates) {
        _currentTab = 3;
      }
      _loading = false;
    });

    if (launchedToUpdates) {
      await _checkForUpdates(scrollToSection: true);
    } else if (config.autoUpdateCheckEnabled) {
      unawaited(_checkForUpdates(silentIfUpToDate: true));
    }
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'onVolumeButtonRecorded':
        final dir = call.arguments as String?;
        if (dir != null && (dir == 'UP' || dir == 'DOWN')) {
          final next = List<String>.from(_recordingPattern.value);
          if (next.length < 8) {
            next.add(dir);
            _recordingPattern.value = next;
            HapticFeedback.selectionClick();
          }
        }
        break;
      case 'onUpdateDownloadProgress':
        final pct = (call.arguments as num?)?.toInt() ?? 0;
        if (mounted) {
          setState(() => _downloadProgress = pct);
        }
        break;
      case 'onHostResumed':
        _refreshPermissions();
        break;
      case 'onOpenUpdatesRequested':
        if (mounted) setState(() => _currentTab = 3);
        await _checkForUpdates(scrollToSection: true);
        break;
    }
    return null;
  }

  @override
  void dispose() {
    PlatformBridge.setVolumeRecording(false);
    _recordingPattern.dispose();
    super.dispose();
  }

  Future<void> _refreshPermissions() async {
    final results = await Future.wait([
      PlatformBridge.getPermissionStatus(),
      PlatformBridge.getShortcutStatus(),
    ]);
    if (mounted) {
      setState(() {
        _permissions = results[0] as PermissionStatus;
        _shortcuts = results[1] as ShortcutStatus;
      });
    }
  }

  Future<void> _reconnectNotificationShield() async {
    if (_reconnectingShield) return;
    setState(() => _reconnectingShield = true);
    final updatedPerms = await PlatformBridge.reconnectNotificationShield();
    if (!mounted) return;
    setState(() {
      _permissions = updatedPerms;
      _reconnectingShield = false;
    });
    _showSnack(
      updatedPerms.notificationListenerConnected
          ? 'Escudo de notificaciones reconectado correctamente'
          : 'Se envió la reconexión. Si sigue desconectado, revisa Optimización de batería.',
    );
  }

  Future<void> _testPrivateNotification({required bool isCall}) async {
    final sent = await PlatformBridge.testPrivateNotification(isCall: isCall);
    if (!mounted) return;
    _showSnack(
      sent
          ? (isCall
                ? 'Prueba de llamada enviada (punto parpadeante)'
                : 'Prueba de mensaje enviada (punto fijo)')
          : 'Activa el permiso de Notificaciones primero en Ajustes',
    );
  }

  Future<void> _toggleDeviceLockShortcut(bool enabled) async {
    setState(() => _shortcuts = _shortcuts.copyWith(deviceLock: enabled));
    final updated = await PlatformBridge.setDeviceLockShortcut(enabled);
    if (!mounted) return;
    setState(() => _shortcuts = updated);
    _showSnack(
      enabled
          ? 'Acceso directo "Bloquear Pantalla" agregado al menú de apps'
          : 'Acceso directo "Bloquear Pantalla" quitado del menú de apps',
    );
  }

  Future<void> _pinDeviceLockShortcut() async {
    final ok = await PlatformBridge.pinDeviceLockShortcut();
    if (!mounted) return;
    _showSnack(
      ok
          ? 'Se envió el acceso "Bloquear Pantalla" a tu pantalla de inicio'
          : 'Tu launcher no permite fijarlo automáticamente; actívalo en el interruptor',
    );
  }

  Future<void> _openExternalUrl(String url) async {
    final opened = await PlatformBridge.openExternalUrl(url);
    if (!opened && mounted) {
      _showSnack('No se pudo abrir el enlace en este dispositivo');
    }
  }

  Future<void> _updateConfig(LockConfig next) async {
    setState(() => _config = next);
    final saved = await PlatformBridge.saveConfig(next);
    if (!mounted) return;
    setState(() => _config = saved);
    await _refreshPermissions();
  }

  Future<void> _openNotificationAppsPicker() async {
    final updated = await Navigator.of(context).push<LockConfig>(
      MaterialPageRoute<LockConfig>(
        builder: (_) => NotificationAppsPickerScreen(initialConfig: _config),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _config = updated);
    }
  }

  Future<void> _openRecoveryQuestionSetup() async {
    final questionController = TextEditingController(
      text: _config.recoveryQuestion,
    );
    final answerController = TextEditingController();
    String? error;

    final saved = await showDialog<LockConfig>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101410),
              title: const Text('Pregunta secreta de recuperación'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Elige una pregunta sugerida o escribe la tuya. La respuesta se guarda cifrada con SHA-256.',
                      style: TextStyle(color: Colors.white70, fontSize: 12.5),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: _suggestedQuestions
                          .map(
                            (q) => ActionChip(
                              label: Text(
                                q,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              onPressed: () {
                                questionController.text = q;
                              },
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: questionController,
                      decoration: const InputDecoration(
                        labelText: 'Tu pregunta secreta',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: answerController,
                      decoration: InputDecoration(
                        labelText: 'Tu respuesta secreta',
                        border: const OutlineInputBorder(),
                        errorText: error,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                if (_config.hasRecoveryQuestion)
                  TextButton(
                    onPressed: () async {
                      final res = await PlatformBridge.clearRecoveryQuestion();
                      if (ctx.mounted) Navigator.of(ctx).pop(res);
                    },
                    child: const Text(
                      'Eliminar',
                      style: TextStyle(color: Colors.redAccent),
                    ),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () async {
                    final q = questionController.text.trim();
                    final a = answerController.text.trim();
                    if (q.length < 4) {
                      setModalState(
                        () => error = 'Escribe una pregunta válida.',
                      );
                      return;
                    }
                    if (a.length < 2) {
                      setModalState(
                        () =>
                            error = 'Escribe una respuesta (mín. 2 caracteres).',
                      );
                      return;
                    }
                    final res = await PlatformBridge.setRecoveryQuestion(
                      question: q,
                      answer: a,
                    );
                    if (ctx.mounted) {
                      Navigator.of(ctx).pop(
                        res ??
                            _config.copyWith(
                              recoveryQuestion: q,
                              hasRecoveryQuestion: true,
                            ),
                      );
                    }
                  },
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );

    questionController.dispose();
    answerController.dispose();

    if (saved != null && mounted) {
      setState(() => _config = saved);
      _showSnack(
        saved.hasRecoveryQuestion
            ? 'Pregunta secreta guardada correctamente'
            : 'Pregunta secreta eliminada',
      );
    }
  }

  Future<void> _openGuardRecovery() async {
    final recovered = await showRecoveryDialog(
      context,
      config: _config,
      resetConfigGuard: true,
      accentColor: Color(_config.matrixColorValue),
      preferPatternReset: _config.configGuardType == 'pattern',
    );
    if (recovered && mounted) {
      final refreshed = await PlatformBridge.getConfig();
      if (!mounted) return;
      setState(() {
        _config = refreshed;
        _configUnlocked = true;
        _guardError = false;
      });
    }
  }

  Future<void> _checkForUpdates({
    bool silentIfUpToDate = false,
    bool scrollToSection = false,
  }) async {
    if (_checkingUpdates) return;
    setState(() => _checkingUpdates = true);
    final info = await PlatformBridge.checkForUpdates();
    if (!mounted) return;
    setState(() {
      _checkingUpdates = false;
      _updateInfo = info;
    });

    if (scrollToSection && _updatesSectionKey.currentContext != null) {
      unawaited(
        Scrollable.ensureVisible(
          _updatesSectionKey.currentContext!,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOut,
        ),
      );
    }

    if (info.available && (!_updatePopupShown || !silentIfUpToDate)) {
      _updatePopupShown = true;
      final shouldInstall = await showUpdatePopupDialog(
        context,
        info: info,
        accentColor: Color(_config.matrixColorValue),
      );
      if (shouldInstall && mounted) {
        await _downloadAndInstall();
      }
      return;
    }

    if (!silentIfUpToDate) {
      final message = info.error != null
          ? info.error!
          : 'Ya tienes la última versión (v${info.currentVersion})';
      _showSnack(message);
    }
  }

  Future<void> _downloadAndInstall() async {
    final info = _updateInfo;
    if (info == null || info.downloadUrl.isEmpty || _downloadingUpdate) return;
    setState(() {
      _downloadingUpdate = true;
      _downloadProgress = 0;
    });
    try {
      final res = await PlatformBridge.downloadAndInstallUpdate(
        info.downloadUrl,
      );
      if (!mounted) return;
      final needsPerm = res?['needsPermission'] == true;
      if (needsPerm) {
        _showSnack(
          'Habilita "Instalar apps desconocidas" y regresa para completar la actualización.',
        );
      }
    } catch (e) {
      if (mounted) {
        _showSnack('Error al descargar: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _downloadingUpdate = false);
      }
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  Future<void> _pickWallpaper() async {
    final path = await PlatformBridge.pickWallpaperImage();
    if (!mounted || path == null || path.isEmpty) return;
    await _updateConfig(
      _config.copyWith(
        wallpaperPath: path,
        backgroundMode: BackgroundMode.image,
      ),
    );
    _showSnack('Fondo personalizado actualizado');
  }

  Future<void> _clearWallpaper() async {
    await PlatformBridge.clearWallpaperImage();
    if (!mounted) return;
    await _updateConfig(
      _config.copyWith(
        wallpaperPath: '',
        backgroundMode: BackgroundMode.black,
      ),
    );
  }

  Future<void> _openVolumeRecorderDialog() async {
    _recordingPattern.value = [];
    await PlatformBridge.setVolumeRecording(true);
    if (!mounted) return;

    final saved = await showDialog<List<String>>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: const Color(0xFF101410),
          title: const Text('Grabar secuencia de volumen'),
          content: ValueListenableBuilder<List<String>>(
            valueListenable: _recordingPattern,
            builder: (context, seq, _) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'Presiona los botones físicos de volumen (o los botones de abajo) entre 3 y 8 veces.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.center,
                    children: seq.isEmpty
                        ? [
                            const Text(
                              'Esperando pulsaciones...',
                              style: TextStyle(color: Colors.white38),
                            ),
                          ]
                        : seq
                              .map(
                                (d) => Chip(
                                  label: Text(d == 'UP' ? '+ Subir' : '- Bajar'),
                                  backgroundColor: const Color(0xFF182A1A),
                                ),
                              )
                              .toList(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      OutlinedButton.icon(
                        onPressed: seq.length < 8
                            ? () {
                                _recordingPattern.value = [...seq, 'UP'];
                              }
                            : null,
                        icon: const Icon(Icons.volume_up),
                        label: const Text('+ Subir'),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: seq.length < 8
                            ? () {
                                _recordingPattern.value = [...seq, 'DOWN'];
                              }
                            : null,
                        icon: const Icon(Icons.volume_down),
                        label: const Text('- Bajar'),
                      ),
                    ],
                  ),
                ],
              );
            },
          ),
          actions: [
            TextButton(
              onPressed: () => _recordingPattern.value = [],
              child: const Text('Limpiar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            ValueListenableBuilder<List<String>>(
              valueListenable: _recordingPattern,
              builder: (context, seq, _) => FilledButton(
                onPressed: seq.length >= 3
                    ? () => Navigator.of(ctx).pop(seq)
                    : null,
                child: const Text('Guardar'),
              ),
            ),
          ],
        );
      },
    );

    await PlatformBridge.setVolumeRecording(false);
    if (saved != null && saved.length >= 3) {
      await _updateConfig(
        _config.copyWith(
          unlockMethod: UnlockMethod.volume,
          volumePattern: saved,
        ),
      );
      _showSnack('Secuencia de volumen guardada (${saved.length} pasos)');
    }
  }

  Future<void> _openPatternSetupDialog({required bool forConfigGuard}) async {
    List<int>? firstAttempt;
    String statusText = 'Dibuja un patrón (mínimo 4 puntos)';

    final result = await showDialog<List<int>>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101410),
              title: Text(
                forConfigGuard
                    ? 'Patrón para proteger Ajustes'
                    : 'Configurar patrón 3x3',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    statusText,
                    style: const TextStyle(color: Colors.white70, fontSize: 13),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  PatternLockGrid(
                    dimension: 240,
                    accentColor: Color(_config.matrixColorValue),
                    onPatternComplete: (pattern) {
                      if (pattern.length < 4) {
                        setModalState(
                          () => statusText = 'Conecta al menos 4 puntos',
                        );
                        return;
                      }
                      if (firstAttempt == null) {
                        setModalState(() {
                          firstAttempt = pattern;
                          statusText = 'Dibuja el mismo patrón otra vez';
                        });
                      } else if (_listsEqual(firstAttempt!, pattern)) {
                        Navigator.of(ctx).pop(pattern);
                      } else {
                        setModalState(() {
                          firstAttempt = null;
                          statusText =
                              'No coinciden. Inténtalo de nuevo (mín. 4 puntos)';
                        });
                      }
                    },
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
              ],
            );
          },
        );
      },
    );

    if (result != null) {
      if (forConfigGuard) {
        await _updateConfig(
          _config.copyWith(
            protectConfig: true,
            configGuardType: 'pattern',
            configPattern: result,
          ),
        );
        _showSnack('Protección por patrón activada para Configuración');
      } else {
        await _updateConfig(_config.copyWith(touchPattern: result));
        _showSnack('Patrón 3x3 guardado (${result.length} puntos)');
      }
    }
  }

  Future<void> _openPinSetupDialog({required bool forConfigGuard}) async {
    final pinController = TextEditingController();
    final confirmController = TextEditingController();
    String? errorText;

    final pin = await showDialog<String>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return AlertDialog(
              backgroundColor: const Color(0xFF101410),
              title: Text(
                forConfigGuard
                    ? 'PIN para proteger Ajustes'
                    : 'Configurar PIN de desbloqueo',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: pinController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: const InputDecoration(
                      labelText: 'Nuevo PIN (4 a 8 dígitos)',
                    ),
                  ),
                  TextField(
                    controller: confirmController,
                    keyboardType: TextInputType.number,
                    obscureText: true,
                    maxLength: 8,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    decoration: InputDecoration(
                      labelText: 'Confirmar PIN',
                      errorText: errorText,
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    final a = pinController.text;
                    final b = confirmController.text;
                    if (a.length < 4 || a.length > 8) {
                      setModalState(
                        () =>
                            errorText = 'El PIN debe tener entre 4 y 8 dígitos',
                      );
                      return;
                    }
                    if (a != b) {
                      setModalState(() => errorText = 'Los PIN no coinciden');
                      return;
                    }
                    Navigator.of(ctx).pop(a);
                  },
                  child: const Text('Guardar'),
                ),
              ],
            );
          },
        );
      },
    );

    pinController.dispose();
    confirmController.dispose();

    if (pin != null) {
      if (forConfigGuard) {
        await _updateConfig(
          _config.copyWith(
            protectConfig: true,
            configGuardType: 'pin',
            configPin: pin,
          ),
        );
        _showSnack('Protección por PIN activada para Configuración');
      } else {
        await _updateConfig(_config.copyWith(pinCode: pin));
        _showSnack('PIN de desbloqueo guardado (${pin.length} dígitos)');
      }
    }
  }

  Future<void> _configureConfigProtection(bool enable) async {
    if (!enable) {
      await _updateConfig(_config.copyWith(protectConfig: false));
      _showSnack('Protección de Configuración desactivada');
      return;
    }

    final choice = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF101410),
        title: const Text('Proteger Configuración'),
        content: const Text(
          'Elige cómo quieres proteger la entrada a esta pantalla de ajustes:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop('pattern'),
            child: const Text('Patrón 3x3'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('pin'),
            child: const Text('PIN Numérico'),
          ),
        ],
      ),
    );

    if (choice == 'pin') {
      await _openPinSetupDialog(forConfigGuard: true);
    } else if (choice == 'pattern') {
      await _openPatternSetupDialog(forConfigGuard: true);
    }
  }

  static bool _listsEqual<T>(List<T> a, List<T> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  String _backgroundModeLabel() {
    switch (_config.backgroundMode) {
      case BackgroundMode.black:
        return 'Negro OLED';
      case BackgroundMode.matrix:
        return 'Matrix ${_config.targetFps} FPS';
      case BackgroundMode.image:
        return 'Imagen propia';
    }
  }

  String _unlockMethodLabel() {
    switch (_config.unlockMethod) {
      case UnlockMethod.volume:
        return 'Botones volumen';
      case UnlockMethod.pattern:
        return _config.patternHidden ? 'Patrón oculto' : 'Patrón 3x3';
      case UnlockMethod.longPress:
        return 'Mantener sector';
      case UnlockMethod.pin:
        return 'PIN numérico';
    }
  }

  Widget _buildGuardLockScreen() {
    final accent = Color(_config.matrixColorValue);
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.admin_panel_settings, size: 52, color: accent),
                const SizedBox(height: 12),
                const Text(
                  'Configuración protegida',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Verifica tu identidad para editar Matrix Lock',
                  style: TextStyle(color: Colors.white60, fontSize: 13),
                ),
                const SizedBox(height: 28),
                if (_config.configGuardType == 'pattern')
                  PatternLockGrid(
                    accentColor: accent,
                    isError: _guardError,
                    onPatternComplete: (attempt) {
                      if (_listsEqual(attempt, _config.configPattern)) {
                        setState(() {
                          _configUnlocked = true;
                          _guardError = false;
                        });
                      } else {
                        HapticFeedback.heavyImpact();
                        setState(() => _guardError = true);
                      }
                    },
                  )
                else
                  PinPadOverlay(
                    expectedLength: _config.configPin.length,
                    accentColor: accent,
                    hasError: _guardError,
                    title: 'PIN de Configuración',
                    onPinSubmitted: (pin) {
                      if (pin == _config.configPin) {
                        setState(() {
                          _configUnlocked = true;
                          _guardError = false;
                        });
                      } else {
                        HapticFeedback.heavyImpact();
                        setState(() => _guardError = true);
                      }
                    },
                  ),
                const SizedBox(height: 16),
                TextButton(
                  onPressed: _openGuardRecovery,
                  child: Text(
                    '¿Olvidaste tu clave?',
                    style: TextStyle(color: accent, fontSize: 13.5),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (!_configUnlocked) {
      return _buildGuardLockScreen();
    }

    final accent = Color(_config.matrixColorValue);
    final shieldNeedsAttention =
        _config.hideNotificationsForLockedApps &&
        (!_permissions.notificationListener ||
            !_permissions.notificationListenerConnected);

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: const Color(0xFF090D09),
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.asset(
                'assets/mc_logo.png',
                width: 26,
                height: 26,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    Icon(Icons.shield_outlined, size: 22, color: accent),
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Matrix Config',
              style: TextStyle(fontWeight: FontWeight.w600, fontSize: 18),
            ),
          ],
        ),
        actions: [
          if (_config.protectConfig)
            IconButton(
              tooltip: 'Bloquear ajustes',
              icon: const Icon(Icons.lock_outline),
              onPressed: () => setState(() => _configUnlocked = false),
            ),
          IconButton(
            tooltip: 'Probar bloqueo ahora',
            icon: Icon(Icons.screen_lock_portrait, color: accent),
            onPressed: PlatformBridge.launchLockNow,
          ),
        ],
      ),
      body: IndexedStack(
        index: _currentTab,
        children: [
          _buildHomeTab(accent),
          _buildNotificationsTab(accent),
          _buildLockTab(accent),
          _buildSettingsTab(accent),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: Color(0x1FFFFFFF), width: 0.8)),
        ),
        child: NavigationBarTheme(
          data: NavigationBarThemeData(
            backgroundColor: const Color(0xFF090D09),
            indicatorColor: accent.withValues(alpha: 0.2),
            labelTextStyle: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? accent : Colors.white60,
              );
            }),
            iconTheme: WidgetStateProperty.resolveWith((states) {
              final selected = states.contains(WidgetState.selected);
              return IconThemeData(
                color: selected ? accent : Colors.white60,
                size: 22,
              );
            }),
          ),
          child: NavigationBar(
            selectedIndex: _currentTab,
            height: 68,
            onDestinationSelected: (idx) {
              setState(() => _currentTab = idx);
              _refreshPermissions();
            },
            destinations: [
              const NavigationDestination(
                icon: Icon(Icons.shield_outlined),
                selectedIcon: Icon(Icons.shield),
                label: 'Inicio',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: shieldNeedsAttention,
                  backgroundColor: Colors.amber,
                  child: const Icon(Icons.notifications_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: shieldNeedsAttention,
                  backgroundColor: Colors.amber,
                  child: const Icon(Icons.notifications_active),
                ),
                label: 'Notificaciones',
              ),
              const NavigationDestination(
                icon: Icon(Icons.lock_outline),
                selectedIcon: Icon(Icons.lock),
                label: 'Bloqueo',
              ),
              NavigationDestination(
                icon: Badge(
                  isLabelVisible: _updateInfo?.available == true,
                  backgroundColor: accent,
                  child: const Icon(Icons.tune_outlined),
                ),
                selectedIcon: Badge(
                  isLabelVisible: _updateInfo?.available == true,
                  backgroundColor: accent,
                  child: const Icon(Icons.tune),
                ),
                label: 'Ajustes',
              ),
            ],
          ),
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 0: INICIO
  // =========================================================================
  Widget _buildHomeTab(Color accent) {
    final notifSummary = !_config.hideNotificationsForLockedApps
        ? 'Desactivado'
        : !_permissions.notificationListener
        ? 'Falta permiso'
        : _permissions.notificationListenerConnected
        ? (_config.shieldAllApps
              ? 'Todas las apps'
              : '${_config.lockedApps.length} apps activas')
        : 'Reconectar';

    final notifOk =
        _config.hideNotificationsForLockedApps &&
        _permissions.notificationListener &&
        _permissions.notificationListenerConnected;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        if (_updateInfo != null && _updateInfo!.available)
          _buildUpdateBanner(accent),
        _buildHeroStatusCard(accent),
        const SizedBox(height: 16),
        _buildSectionHeader('Resumen rápido', Icons.dashboard_outlined),
        Row(
          children: [
            Expanded(
              child: _QuickSummaryTile(
                icon: Icons.notifications_active_outlined,
                iconColor: notifOk ? accent : Colors.amber,
                title: 'Notificaciones',
                value: notifSummary,
                onTap: () => setState(() => _currentTab = 1),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickSummaryTile(
                icon: Icons.wallpaper_outlined,
                iconColor: accent,
                title: 'Fondo OLED',
                value: _backgroundModeLabel(),
                onTap: () => setState(() => _currentTab = 2),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _QuickSummaryTile(
                icon: Icons.lock_open,
                iconColor: accent,
                title: 'Desbloqueo',
                value: _unlockMethodLabel(),
                onTap: () => setState(() => _currentTab = 2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _QuickSummaryTile(
                icon: Icons.verified_user_outlined,
                iconColor: _permissions.grantedCoreCount >= 4
                    ? accent
                    : Colors.amber,
                title: 'Permisos',
                value: '${_permissions.grantedCoreCount}/5 activos',
                onTap: () => setState(() => _currentTab = 3),
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        _buildSectionHeader('Acceso directo en el teléfono', Icons.shortcut),
        _buildShortcutCard(accent),
      ],
    );
  }

  // =========================================================================
  // TAB 1: NOTIFICACIONES PRIVADAS
  // =========================================================================
  Widget _buildNotificationsTab(Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        _buildNotificationHealthBanner(accent),
        const SizedBox(height: 14),
        _buildSectionHeader(
          'Escudo de notificaciones y llamadas',
          Icons.notifications_off_outlined,
        ),
        _buildNotificationShieldCard(accent),
        const SizedBox(height: 16),
        _buildSectionHeader(
          'Probar notificaciones privadas',
          Icons.science_outlined,
        ),
        _buildNotificationTestCard(accent),
      ],
    );
  }

  Widget _buildNotificationHealthBanner(Color accent) {
    final hasPerm = _permissions.notificationListener;
    final connected = _permissions.notificationListenerConnected;

    if (!hasPerm) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF24140E),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.55)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: Colors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Falta activar Acceso a notificaciones',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Sin este permiso Android no permite ocultar el contenido de WhatsApp, Instagram u otras apps.',
              style: TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black,
                    ),
                    onPressed:
                        PlatformBridge.requestNotificationListenerPermission,
                    icon: const Icon(Icons.settings_outlined, size: 18),
                    label: const Text('Activar permiso'),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: PlatformBridge.openAppDetailsSettings,
                  child: const Text('Info app'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (!connected) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF221B0D),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.amber.withValues(alpha: 0.5)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Row(
              children: [
                Icon(Icons.sync_problem, color: Colors.amber),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Escudo desconectado por el sistema',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            const Text(
              'Android/HyperOS pausó el servicio en segundo plano. Toca reconectar para activarlo al instante.',
              style: TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.amber,
                  foregroundColor: Colors.black,
                ),
                onPressed: _reconnectingShield
                    ? null
                    : _reconnectNotificationShield,
                icon: _reconnectingShield
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.refresh, size: 18),
                label: Text(
                  _reconnectingShield
                      ? 'Reconectando...'
                      : 'Reconectar escudo ahora',
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0E2012),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(
              color: accent,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.7),
                  blurRadius: 8,
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Escudo conectado y activo',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                ),
                Text(
                  'Interceptando notificaciones en tiempo real con reconexión automática.',
                  style: TextStyle(color: Colors.white60, fontSize: 11.5),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Forzar reconexión',
            onPressed: _reconnectingShield
                ? null
                : _reconnectNotificationShield,
            icon: _reconnectingShield
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Icon(Icons.refresh, color: accent, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _buildNotificationShieldCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Ocultar notificaciones y llamadas',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Oculta nombre y texto: solo muestra "Notificación" con el color de la app (punto fijo en mensajes, punto parpadeante en llamadas).',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _config.hideNotificationsForLockedApps,
              activeThumbColor: accent,
              onChanged: (v) => _updateConfig(
                _config.copyWith(hideNotificationsForLockedApps: v),
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Alcance de protección:',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(
                    value: false,
                    label: Text('Solo elegidas'),
                    icon: Icon(Icons.checklist_rounded, size: 18),
                  ),
                  ButtonSegment(
                    value: true,
                    label: Text('Todas las apps'),
                    icon: Icon(Icons.all_inclusive, size: 18),
                  ),
                ],
                selected: {_config.shieldAllApps},
                onSelectionChanged: (sel) => _updateConfig(
                  _config.copyWith(shieldAllApps: sel.first),
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _openNotificationAppsPicker,
                icon: Icon(Icons.palette_outlined, color: accent),
                label: Text(
                  _config.shieldAllApps
                      ? 'Personalizar colores por app'
                      : 'Elegir apps y colores (${_config.lockedApps.length} activas)',
                ),
              ),
            ),
            const SizedBox(height: 12),
            const Wrap(
              spacing: 12,
              runSpacing: 6,
              children: [
                _ColorLegendDot(color: Color(0xFF25D366), label: 'WhatsApp'),
                _ColorLegendDot(color: Color(0xFFE1306C), label: 'Instagram'),
                _ColorLegendDot(color: Color(0xFF26A5E4), label: 'Telegram'),
                _ColorLegendDot(color: Color(0xFFEA4335), label: 'Gmail'),
              ],
            ),
            const Divider(height: 22, color: Colors.white12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Pedir clave al tocar la notificación',
                style: TextStyle(fontSize: 14),
              ),
              subtitle: const Text(
                'Opcional: si está desactivado, al tocar "Notificación" se abre el chat directamente.',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _config.requireUnlockOnNotificationTap,
              activeThumbColor: accent,
              onChanged: (v) => _updateConfig(
                _config.copyWith(requireUnlockOnNotificationTap: v),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNotificationTestCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Envía una notificación de prueba para verificar cómo se ven los mensajes (punto fijo) y las llamadas (punto intermitente).',
              style: TextStyle(color: Colors.white70, fontSize: 12.5),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _testPrivateNotification(isCall: false),
                    icon: const Icon(
                      Icons.circle,
                      size: 12,
                      color: Color(0xFF25D366),
                    ),
                    label: const Text('Probar mensaje'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _testPrivateNotification(isCall: true),
                    icon: const Icon(
                      Icons.notifications_active,
                      size: 16,
                      color: Color(0xFFE1306C),
                    ),
                    label: const Text('Probar llamada'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // =========================================================================
  // TAB 2: BLOQUEO DE PANTALLA
  // =========================================================================
  Widget _buildLockTab(Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
      children: [
        _buildSectionHeader('Fondo y ahorro de batería', Icons.battery_saver),
        _buildBackgroundCard(accent),
        const SizedBox(height: 16),
        _buildSectionHeader('Cómo desbloquear la pantalla', Icons.lock_open),
        _buildUnlockMethodCard(accent),
        const SizedBox(height: 16),
        _buildSectionHeader('Activación automática', Icons.bolt_outlined),
        _buildTriggersCard(accent),
      ],
    );
  }

  // =========================================================================
  // TAB 3: AJUSTES, PERMISOS, ACTUALIZACIONES Y CONTACTO
  // =========================================================================
  Widget _buildSettingsTab(Color accent) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 28),
      children: [
        _buildSectionHeader('Seguridad y recuperación', Icons.key_outlined),
        _buildSecurityAndRecoveryCard(accent),
        const SizedBox(height: 16),
        _buildSectionHeader('Permisos de Android', Icons.verified_user_outlined),
        _buildPermissionsCard(),
        const SizedBox(height: 16),
        _buildSectionHeader(
          'Actualizaciones de la app',
          Icons.system_update,
          key: _updatesSectionKey,
        ),
        _buildUpdatesCard(accent),
        const SizedBox(height: 20),
        _buildDeveloperFooter(accent),
      ],
    );
  }

  Widget _buildSectionHeader(String title, IconData icon, {Key? key}) {
    return Padding(
      key: key,
      padding: const EdgeInsets.only(left: 4, bottom: 8),
      child: Row(
        children: [
          Icon(icon, size: 18, color: Color(_config.matrixColorValue)),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUpdateBanner(Color accent) {
    final info = _updateInfo!;
    return Card(
      color: const Color(0xFF0E2412),
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accent.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.new_releases, color: accent),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Actualización disponible: v${info.latestVersion}',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                    ),
                  ),
                ),
              ],
            ),
            if (info.releaseNotes.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                info.releaseNotes,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
            const SizedBox(height: 10),
            if (_downloadingUpdate)
              LinearProgressIndicator(value: _downloadProgress / 100.0)
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: info.downloadUrl.isNotEmpty
                      ? _downloadAndInstall
                      : null,
                  icon: const Icon(Icons.download),
                  label: const Text('Descargar e instalar mejoras'),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeroStatusCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: accent.withValues(alpha: 0.22)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Protector de pantalla activo',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
              ),
              subtitle: Text(
                _config.serviceEnabled
                    ? 'Usa el acceso directo "Bloquear Pantalla" o enciende la pantalla para activar el bloqueo.'
                    : 'El bloqueo automático está pausado. Aún puedes bloquear manualmente o usar el escudo de notificaciones.',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              value: _config.serviceEnabled,
              activeThumbColor: accent,
              onChanged: (val) =>
                  _updateConfig(_config.copyWith(serviceEnabled: val)),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: accent,
                  foregroundColor: Colors.black,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
                onPressed: PlatformBridge.launchLockNow,
                icon: const Icon(Icons.lock),
                label: const Text(
                  'Activar bloqueo ahora (Vista previa)',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildShortcutCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: Icon(Icons.screen_lock_portrait, color: accent),
              title: const Text(
                'Acceso directo: Bloquear Pantalla',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Agrega o quita el ícono de bloqueo rápido en tu menú de apps.',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _shortcuts.deviceLock,
              activeThumbColor: accent,
              onChanged: _toggleDeviceLockShortcut,
            ),
            const SizedBox(height: 6),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _pinDeviceLockShortcut,
                icon: const Icon(Icons.add_to_home_screen, size: 18),
                label: const Text('Fijar "Bloquear Pantalla" en Inicio'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackgroundCard(Color accent) {
    final hasCustomImage =
        _config.wallpaperPath.isNotEmpty &&
        File(_config.wallpaperPath).existsSync();

    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SegmentedButton<BackgroundMode>(
              segments: const [
                ButtonSegment(
                  value: BackgroundMode.black,
                  label: Text('Negro OLED'),
                  icon: Icon(Icons.nightlight_round),
                ),
                ButtonSegment(
                  value: BackgroundMode.matrix,
                  label: Text('Matrix'),
                  icon: Icon(Icons.code),
                ),
                ButtonSegment(
                  value: BackgroundMode.image,
                  label: Text('Imagen'),
                  icon: Icon(Icons.wallpaper),
                ),
              ],
              selected: {_config.backgroundMode},
              onSelectionChanged: (selection) {
                _updateConfig(
                  _config.copyWith(backgroundMode: selection.first),
                );
              },
            ),
            const SizedBox(height: 12),
            if (_config.backgroundMode == BackgroundMode.black)
              const ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(Icons.eco, color: Color(0xFF00FF41)),
                title: Text('Máximo ahorro de batería'),
                subtitle: Text(
                  'Mantiene los píxeles OLED apagados y 0% uso de animación GPU.',
                  style: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
              ),
            if (_config.backgroundMode == BackgroundMode.matrix) ...[
              const Text(
                'Color del efecto',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                children: _matrixPalette.map((colorVal) {
                  final selected = _config.matrixColorValue == colorVal;
                  return GestureDetector(
                    onTap: () => _updateConfig(
                      _config.copyWith(matrixColorValue: colorVal),
                    ),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: Color(colorVal),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: selected ? Colors.white : Colors.white24,
                          width: selected ? 3 : 1,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 14),
              const Text(
                'Fluidez / FPS (menor FPS = menos batería)',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [15, 24, 30, 60].map((fps) {
                  final label = fps == 24
                      ? '24 FPS (Óptimo)'
                      : fps == 15
                      ? '15 FPS (Eco)'
                      : '$fps FPS';
                  return ChoiceChip(
                    label: Text(label),
                    selected: _config.targetFps == fps,
                    onSelected: (_) =>
                        _updateConfig(_config.copyWith(targetFps: fps)),
                  );
                }).toList(),
              ),
              const SizedBox(height: 10),
              Text(
                'Densidad de lluvia: ${(_config.matrixDensity * 100).round()}%',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Slider(
                min: 0.35,
                max: 1.0,
                divisions: 13,
                value: _config.matrixDensity,
                activeColor: accent,
                onChanged: (v) =>
                    setState(() => _config = _config.copyWith(matrixDensity: v)),
                onChangeEnd: (v) =>
                    _updateConfig(_config.copyWith(matrixDensity: v)),
              ),
            ],
            if (_config.backgroundMode == BackgroundMode.image) ...[
              if (hasCustomImage) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.file(
                    File(_config.wallpaperPath),
                    height: 140,
                    width: double.infinity,
                    fit: BoxFit.cover,
                  ),
                ),
                const SizedBox(height: 10),
              ],
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickWallpaper,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(
                        hasCustomImage ? 'Cambiar imagen' : 'Elegir de galería',
                      ),
                    ),
                  ),
                  if (hasCustomImage) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Quitar imagen',
                      onPressed: _clearWallpaper,
                      icon: const Icon(
                        Icons.delete_outline,
                        color: Colors.redAccent,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 10),
              Text(
                'Oscurecimiento OLED del fondo: ${(_config.wallpaperDim * 100).round()}%',
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
              Slider(
                min: 0.0,
                max: 0.9,
                divisions: 18,
                value: _config.wallpaperDim,
                activeColor: accent,
                onChanged: (v) =>
                    setState(() => _config = _config.copyWith(wallpaperDim: v)),
                onChangeEnd: (v) =>
                    _updateConfig(_config.copyWith(wallpaperDim: v)),
              ),
            ],
            const Divider(height: 24, color: Colors.white12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Reducir brillo automáticamente al bloquear'),
              subtitle: Text(
                _config.lockBrightness < 0
                    ? 'Usa el brillo normal del sistema'
                    : 'Brillo al ${(_config.lockBrightness * 100).round()}% (gran ahorro en OLED)',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              value: _config.lockBrightness >= 0,
              activeThumbColor: accent,
              onChanged: (reduce) => _updateConfig(
                _config.copyWith(lockBrightness: reduce ? 0.12 : -1.0),
              ),
            ),
            if (_config.lockBrightness >= 0)
              Slider(
                min: 0.04,
                max: 1.0,
                divisions: 24,
                value: _config.lockBrightness.clamp(0.04, 1.0),
                activeColor: accent,
                onChanged: (v) => setState(
                  () => _config = _config.copyWith(lockBrightness: v),
                ),
                onChangeEnd: (v) =>
                    _updateConfig(_config.copyWith(lockBrightness: v)),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnlockMethodCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _methodChip(
                  UnlockMethod.volume,
                  'Botones volumen',
                  Icons.volume_up,
                ),
                _methodChip(
                  UnlockMethod.pattern,
                  'Patrón 3x3',
                  Icons.pattern,
                ),
                _methodChip(
                  UnlockMethod.longPress,
                  'Mantener sector',
                  Icons.touch_app,
                ),
                _methodChip(
                  UnlockMethod.pin,
                  'PIN numérico',
                  Icons.pin,
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (_config.unlockMethod == UnlockMethod.volume) ...[
              const Text(
                'Secuencia actual:',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: _config.volumePattern
                    .map(
                      (dir) => Chip(
                        label: Text(dir == 'UP' ? '+ Subir' : '- Bajar'),
                        backgroundColor: const Color(0xFF192419),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _openVolumeRecorderDialog,
                icon: const Icon(
                  Icons.fiber_manual_record,
                  color: Colors.redAccent,
                ),
                label: const Text('Grabar nueva secuencia de volumen'),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Esquina de emergencia'),
                subtitle: const Text(
                  'Permite desbloquear manteniendo pulsada la esquina sup. derecha',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
                value: _config.allowEmergencyCornerBackup,
                activeThumbColor: accent,
                onChanged: (v) => _updateConfig(
                  _config.copyWith(allowEmergencyCornerBackup: v),
                ),
              ),
            ],
            if (_config.unlockMethod == UnlockMethod.pattern) ...[
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Patrón invisible (oculto en fondo)'),
                subtitle: const Text(
                  'No muestra puntos ni líneas sobre la pantalla al desbloquear',
                  style: TextStyle(color: Colors.white60, fontSize: 12.5),
                ),
                value: _config.patternHidden,
                activeThumbColor: accent,
                onChanged: (v) =>
                    _updateConfig(_config.copyWith(patternHidden: v)),
              ),
              const SizedBox(height: 6),
              OutlinedButton.icon(
                onPressed: () => _openPatternSetupDialog(forConfigGuard: false),
                icon: const Icon(Icons.edit),
                label: Text(
                  'Cambiar patrón (${_config.touchPattern.length} puntos)',
                ),
              ),
            ],
            if (_config.unlockMethod == UnlockMethod.longPress) ...[
              const Text(
                'Sector de la pantalla para mantener presionado:',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: LongPressSector.values.map((sector) {
                  return ChoiceChip(
                    label: Text(sector.label),
                    selected: _config.longPressSector == sector,
                    onSelected: (_) => _updateConfig(
                      _config.copyWith(longPressSector: sector),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),
              const Text(
                'Duración requerida:',
                style: TextStyle(color: Colors.white70, fontSize: 13),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [1000, 1500, 2000, 3000, 5000].map((ms) {
                  return ChoiceChip(
                    label: Text('${(ms / 1000).toStringAsFixed(1)} s'),
                    selected: _config.longPressDurationMs == ms,
                    onSelected: (_) => _updateConfig(
                      _config.copyWith(longPressDurationMs: ms),
                    ),
                  );
                }).toList(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Sector oculto (sin círculo guía)'),
                value: _config.longPressHidden,
                activeThumbColor: accent,
                onChanged: (v) =>
                    _updateConfig(_config.copyWith(longPressHidden: v)),
              ),
            ],
            if (_config.unlockMethod == UnlockMethod.pin) ...[
              Text(
                'PIN configurado: ${'*' * _config.pinCode.length} (${_config.pinCode.length} dígitos)',
                style: const TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () => _openPinSetupDialog(forConfigGuard: false),
                icon: const Icon(Icons.password),
                label: const Text('Cambiar PIN de desbloqueo'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _methodChip(UnlockMethod method, String label, IconData icon) {
    final selected = _config.unlockMethod == method;
    return ChoiceChip(
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? Colors.black : Colors.white70,
      ),
      label: Text(label),
      selected: selected,
      selectedColor: Color(_config.matrixColorValue),
      labelStyle: TextStyle(
        color: selected ? Colors.black : Colors.white,
        fontWeight: selected ? FontWeight.bold : FontWeight.normal,
      ),
      onSelected: (_) => _updateConfig(_config.copyWith(unlockMethod: method)),
    );
  }

  Widget _buildTriggersCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          SwitchListTile(
            title: const Text('Activar al encender pantalla'),
            subtitle: const Text(
              'Muestra el bloqueo cuando la pantalla se enciende',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
            value: _config.triggerOnScreenOn,
            activeThumbColor: accent,
            onChanged: (v) =>
                _updateConfig(_config.copyWith(triggerOnScreenOn: v)),
          ),
          const Divider(height: 1, color: Colors.white12),
          SwitchListTile(
            title: const Text('Activar al conectar cargador'),
            subtitle: const Text(
              'Ideal como protector OLED mientras carga',
              style: TextStyle(color: Colors.white60, fontSize: 12),
            ),
            value: _config.triggerOnPowerConnected,
            activeThumbColor: accent,
            onChanged: (v) =>
                _updateConfig(_config.copyWith(triggerOnPowerConnected: v)),
          ),
        ],
      ),
    );
  }

  Widget _buildSecurityAndRecoveryCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Proteger esta pantalla de Configuración'),
              subtitle: Text(
                _config.protectConfig
                    ? 'Protegido con ${_config.configGuardType == 'pattern' ? 'Patrón 3x3' : 'PIN'}'
                    : 'Opcional: evita que otras personas cambien tus ajustes',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _config.protectConfig,
              activeThumbColor: accent,
              onChanged: _configureConfigProtection,
            ),
            const Divider(height: 18, color: Colors.white12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                _config.hasRecoveryQuestion
                    ? Icons.check_circle
                    : Icons.help_outline,
                color: _config.hasRecoveryQuestion ? accent : Colors.white54,
              ),
              title: const Text('Paso 1: Pregunta secreta'),
              subtitle: Text(
                _config.hasRecoveryQuestion
                    ? _config.recoveryQuestion
                    : 'Configura una pregunta y respuesta secreta por si olvidas tu patrón o PIN.',
                style: const TextStyle(color: Colors.white60, fontSize: 12.5),
              ),
              trailing: TextButton(
                onPressed: _openRecoveryQuestionSetup,
                child: Text(_config.hasRecoveryQuestion ? 'Cambiar' : 'Crear'),
              ),
            ),
            const Divider(height: 16, color: Colors.white12),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Paso 2: Respaldo con huella dactilar'),
              subtitle: Text(
                _permissions.biometricAvailable || _config.biometricAvailable
                    ? 'Si olvidas patrón y pregunta secreta, podrás recuperar acceso solo con tu huella.'
                    : 'No se detectó huella dactilar registrada en este teléfono.',
                style: const TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _config.biometricRecoveryEnabled,
              activeThumbColor: accent,
              onChanged: (v) => _updateConfig(
                _config.copyWith(biometricRecoveryEnabled: v),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPermissionsCard() {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          _permissionTile(
            title: 'Acceso a notificaciones (Modo privado)',
            subtitle: _permissions.notificationListener
                ? (_permissions.notificationListenerConnected
                      ? 'Conectado y ocultando notificaciones en tiempo real'
                      : 'Permiso otorgado (toca Reconectar en la pestaña Notificaciones)')
                : 'Oculta mensajes y llamadas para mostrar solo "Notificación" + color',
            granted:
                _permissions.notificationListener &&
                _permissions.notificationListenerConnected,
            onTap: _permissions.notificationListener
                ? _reconnectNotificationShield
                : PlatformBridge.requestNotificationListenerPermission,
            actionLabel: _permissions.notificationListener
                ? 'Reconectar'
                : 'Activar',
          ),
          const Divider(height: 1, color: Colors.white12),
          _permissionTile(
            title: 'Mostrar sobre otras apps',
            subtitle: 'Necesario para activar el bloqueo de pantalla al instante',
            granted: _permissions.overlay,
            onTap: PlatformBridge.requestOverlayPermission,
          ),
          const Divider(height: 1, color: Colors.white12),
          _permissionTile(
            title: 'Notificaciones',
            subtitle:
                'Para mostrar las notificaciones privadas, servicio y avisos de actualización',
            granted: _permissions.notifications,
            onTap: () async {
              await PlatformBridge.requestNotificationPermission();
              await _refreshPermissions();
            },
          ),
          const Divider(height: 1, color: Colors.white12),
          _permissionTile(
            title: 'Instalar actualizaciones APK',
            subtitle: 'Permite instalar mejoras directamente desde la app',
            granted: _permissions.installPackages,
            onTap: PlatformBridge.requestInstallPermission,
          ),
          const Divider(height: 1, color: Colors.white12),
          _permissionTile(
            title: 'Optimización de batería (Sin restricciones)',
            subtitle:
                'MUY recomendado en Xiaomi/HyperOS para que las notificaciones privadas no se desconecten',
            granted: _permissions.batteryIgnored,
            onTap: PlatformBridge.requestBatteryOptimizationExemption,
          ),
          if (!_permissions.notificationListener) ...[
            const Divider(height: 1, color: Colors.white12),
            ListTile(
              dense: true,
              leading: const Icon(
                Icons.info_outline,
                size: 18,
                color: Colors.amber,
              ),
              title: const Text(
                '¿Android muestra "Configuración restringida"?',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
              subtitle: const Text(
                'Abre Info de la app → toca los 3 puntos (⋮) arriba → "Permitir configuración restringida".',
                style: TextStyle(color: Colors.white60, fontSize: 11.5),
              ),
              trailing: TextButton(
                onPressed: PlatformBridge.openAppDetailsSettings,
                child: const Text('Abrir info'),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _permissionTile({
    required String title,
    required String subtitle,
    required bool granted,
    required VoidCallback onTap,
    String actionLabel = 'Activar',
  }) {
    return ListTile(
      title: Text(title),
      subtitle: Text(
        subtitle,
        style: const TextStyle(color: Colors.white60, fontSize: 12),
      ),
      trailing: granted
          ? const Icon(Icons.check_circle, color: Color(0xFF00FF41))
          : TextButton(onPressed: onTap, child: Text(actionLabel)),
      onTap: granted ? null : onTap,
    );
  }

  Widget _buildUpdatesCard(Color accent) {
    return Card(
      color: const Color(0xFF111611),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Versión instalada: v${_config.appVersionName} (build ${_config.appVersionCode})',
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(
              'Canal: github.com/${_config.githubOwner}/${_config.githubRepo}',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Notificar nuevas actualizaciones'),
              subtitle: const Text(
                'Comprueba automáticamente cada 12h sin drenar batería (WorkManager)',
                style: TextStyle(color: Colors.white60, fontSize: 12),
              ),
              value: _config.autoUpdateCheckEnabled,
              activeThumbColor: accent,
              onChanged: (v) =>
                  _updateConfig(_config.copyWith(autoUpdateCheckEnabled: v)),
            ),
            const SizedBox(height: 8),
            if (_downloadingUpdate) ...[
              LinearProgressIndicator(value: _downloadProgress / 100.0),
              const SizedBox(height: 8),
              Text(
                'Descargando actualización: $_downloadProgress%',
                style: const TextStyle(color: Colors.white70, fontSize: 12.5),
              ),
            ] else
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _checkingUpdates
                          ? null
                          : () => _checkForUpdates(),
                      icon: _checkingUpdates
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.refresh),
                      label: const Text('Buscar actualizaciones'),
                    ),
                  ),
                  if (_updateInfo?.available == true &&
                      _updateInfo!.downloadUrl.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _downloadAndInstall,
                        icon: const Icon(Icons.system_update_alt),
                        label: Text('Instalar v${_updateInfo!.latestVersion}'),
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDeveloperFooter(Color accent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 20),
      decoration: BoxDecoration(
        color: const Color(0xFF0A0E0A),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Column(
        children: [
          Container(
            width: 66,
            height: 66,
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: Colors.black,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white12),
            ),
            child: Image.asset(
              'assets/mc_logo.png',
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  Icon(Icons.shield_outlined, color: accent, size: 32),
            ),
          ),
          const SizedBox(height: 12),
          const Text(
            'MC Digital Solutions',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 16,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Manuel Criollo',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 4),
          const Text(
            'Contacto: +57 322 6406370',
            style: TextStyle(color: Colors.white70, fontSize: 12.5),
          ),
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFFF6B9D),
                side: const BorderSide(color: Color(0x99E1306C)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onPressed: () => _openExternalUrl(_instagramUrl),
              icon: const Icon(Icons.camera_alt_outlined, size: 19),
              label: const Text(
                'Instagram  •  @mcdigitalsolutions23',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFF1A3A24),
                foregroundColor: const Color(0xFF25D366),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0x9925D366)),
                ),
              ),
              onPressed: () => _openExternalUrl(_whatsappUrl),
              icon: const Icon(Icons.chat_bubble_outline, size: 19),
              label: const Text(
                'WhatsApp  •  +57 322 6406370',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(
            'Matrix Lock Security • v${_config.appVersionName}',
            style: const TextStyle(color: Colors.white38, fontSize: 11.5),
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

class _QuickSummaryTile extends StatelessWidget {
  const _QuickSummaryTile({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Ink(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF111611),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: Colors.white10),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: iconColor, size: 22),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(color: Colors.white60, fontSize: 12),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                fontSize: 13.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ColorLegendDot extends StatelessWidget {
  const _ColorLegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 11.5),
        ),
      ],
    );
  }
}

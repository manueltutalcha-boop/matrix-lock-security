import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/lock_config.dart';
import '../services/platform_bridge.dart';
import '../widgets/matrix_atlas_effect.dart';
import '../widgets/pattern_lock_grid.dart';
import '../widgets/pin_pad_overlay.dart';
import '../widgets/recovery_dialog.dart';

class MatrixLockScreen extends StatefulWidget {
  const MatrixLockScreen({super.key, this.initialConfig});

  final LockConfig? initialConfig;

  @override
  State<MatrixLockScreen> createState() => _MatrixLockScreenState();
}

class _MatrixLockScreenState extends State<MatrixLockScreen>
    with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode();
  final List<LogicalKeyboardKey> _volumeHistory = [];

  LockConfig _config = const LockConfig();
  List<ShieldedAlert> _alerts = const [];
  bool _pinPromptVisible = false;
  bool _unlockError = false;
  bool _recoveryDialogOpen = false;
  int _failedAttempts = 0;
  Timer? _errorResetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialConfig != null) {
      _config = widget.initialConfig!;
      _alerts = _config.shieldedAlerts;
      _maybeTriggerRecovery(_config);
    } else {
      _loadConfig();
    }

    PlatformBridge.channel.setMethodCallHandler(_onNativeCall);
    _focusNode.requestFocus();
  }

  void _maybeTriggerRecovery(LockConfig config) {
    if (!config.startRecovery || _recoveryDialogOpen) return;
    _recoveryDialogOpen = true;
    PlatformBridge.consumeStartRecovery();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _openRecovery(alreadyMarkedOpen: true);
      } else {
        _recoveryDialogOpen = false;
      }
    });
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'onConfigUpdated' && call.arguments is Map) {
      final updated = LockConfig.fromMap(
        Map<Object?, Object?>.from(call.arguments as Map),
      );
      if (mounted) {
        setState(() {
          _config = updated;
          _alerts = updated.shieldedAlerts;
          _pinPromptVisible = false;
          _unlockError = false;
          _failedAttempts = 0;
          _volumeHistory.clear();
        });
        _maybeTriggerRecovery(updated);
      }
    } else if (call.method == 'onShieldedAlertsUpdated' &&
        call.arguments is List) {
      final parsed = (call.arguments as List)
          .whereType<Map>()
          .map((e) => ShieldedAlert.fromMap(Map<Object?, Object?>.from(e)))
          .toList();
      if (mounted) {
        setState(() => _alerts = parsed);
      }
    }
    return null;
  }

  Future<void> _loadConfig() async {
    final loaded = await PlatformBridge.getConfig();
    if (!mounted) return;
    setState(() {
      _config = loaded;
      _alerts = loaded.shieldedAlerts;
    });
    _maybeTriggerRecovery(loaded);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _volumeHistory.clear();
      _loadConfig();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (!_focusNode.hasFocus) {
        _focusNode.requestFocus();
      }
    }
  }

  @override
  void dispose() {
    _errorResetTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (_config.isAppLockMode || _config.unlockMethod != UnlockMethod.volume) {
      return KeyEventResult.ignored;
    }

    final key = event.logicalKey;
    final isUp = key == LogicalKeyboardKey.audioVolumeUp;
    final isDown = key == LogicalKeyboardKey.audioVolumeDown;
    if (!isUp && !isDown) return KeyEventResult.ignored;

    if (event is KeyDownEvent) {
      _volumeHistory.add(key);
      final target = _config.volumePattern;
      if (_volumeHistory.length > target.length) {
        _volumeHistory.removeAt(0);
      }
      if (_volumeHistory.length == target.length) {
        var matched = true;
        for (var i = 0; i < target.length; i++) {
          final expectedKey = target[i] == 'UP'
              ? LogicalKeyboardKey.audioVolumeUp
              : LogicalKeyboardKey.audioVolumeDown;
          if (_volumeHistory[i] != expectedKey) {
            matched = false;
            break;
          }
        }
        if (matched) {
          _dismissScreensaver();
        }
      }
    }
    return KeyEventResult.handled;
  }

  void _dismissScreensaver() {
    _volumeHistory.clear();
    _failedAttempts = 0;
    HapticFeedback.mediumImpact();
    PlatformBridge.unlockScreen();
  }

  void _triggerError() {
    HapticFeedback.heavyImpact();
    _errorResetTimer?.cancel();
    setState(() {
      _unlockError = true;
      _failedAttempts++;
    });
    _errorResetTimer = Timer(const Duration(milliseconds: 900), () {
      if (mounted) setState(() => _unlockError = false);
    });
  }

  void _onPatternAttempt(List<int> attempt) {
    final target = _config.touchPattern;
    if (attempt.length == target.length) {
      var matched = true;
      for (var i = 0; i < target.length; i++) {
        if (attempt[i] != target[i]) {
          matched = false;
          break;
        }
      }
      if (matched) {
        _dismissScreensaver();
        return;
      }
    }
    _triggerError();
  }

  void _onPinAttempt(String pin) {
    if (pin == _config.pinCode) {
      _dismissScreensaver();
    } else {
      _triggerError();
    }
  }

  Future<void> _openRecovery({bool alreadyMarkedOpen = false}) async {
    if (!alreadyMarkedOpen && _recoveryDialogOpen) return;
    _recoveryDialogOpen = true;
    try {
      final accent = Color(
        _config.isAppLockMode
            ? _config.targetAppColorValue
            : _config.matrixColorValue,
      );
      final preferPattern = _config.isAppLockMode
          ? _config.appUnlockMethod == AppUnlockMethod.pattern
          : _config.unlockMethod == UnlockMethod.pattern;

      final recovered = await showRecoveryDialog(
        context,
        config: _config,
        resetConfigGuard: false,
        accentColor: accent,
        preferPatternReset: preferPattern,
      );
      if (recovered && mounted) {
        _dismissScreensaver();
      }
    } finally {
      _recoveryDialogOpen = false;
    }
  }

  Widget _buildBackground() {
    switch (_config.backgroundMode) {
      case BackgroundMode.black:
        return const ColoredBox(color: Colors.black);
      case BackgroundMode.image:
        final path = _config.wallpaperPath;
        if (path.isNotEmpty && File(path).existsSync()) {
          return Stack(
            fit: StackFit.expand,
            children: [
              Image.file(
                File(path),
                fit: BoxFit.cover,
                filterQuality: FilterQuality.medium,
              ),
              ColoredBox(
                color: Colors.black.withValues(alpha: _config.wallpaperDim),
              ),
            ],
          );
        }
        return const ColoredBox(color: Colors.black);
      case BackgroundMode.matrix:
        return MatrixAtlasEffect(
          primaryColor: Color(_config.matrixColorValue),
          targetFps: _config.targetFps,
          density: _config.matrixDensity,
        );
    }
  }

  Widget _buildAppLockBody() {
    final accent = Color(_config.targetAppColorValue);
    final usePattern = _config.appUnlockMethod == AppUnlockMethod.pattern;

    return ColoredBox(
      color: Colors.black,
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 28),
            // Discreet colored indicator dot representing the protected app
            Container(
              width: 18,
              height: 18,
              decoration: BoxDecoration(
                color: accent,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: accent.withValues(alpha: 0.6),
                    blurRadius: 14,
                    spreadRadius: 2,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _unlockError ? 'Clave incorrecta' : 'Acceso protegido',
              style: TextStyle(
                color: _unlockError ? Colors.redAccent : Colors.white70,
                fontSize: 16,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
            const Spacer(),
            if (usePattern)
              PatternLockGrid(
                hiddenMode: _config.patternHidden,
                accentColor: accent,
                isError: _unlockError,
                dimension: _config.patternHidden ? 320 : 280,
                onPatternComplete: _onPatternAttempt,
              )
            else
              PinPadOverlay(
                expectedLength: _config.pinCode.length,
                accentColor: accent,
                hasError: _unlockError,
                title: 'Ingresa tu PIN',
                onPinSubmitted: _onPinAttempt,
              ),
            const Spacer(),
            Padding(
              padding: const EdgeInsets.only(bottom: 20, left: 24, right: 24),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton.icon(
                    onPressed: PlatformBridge.cancelAppLock,
                    icon: const Icon(
                      Icons.home_outlined,
                      size: 18,
                      color: Colors.white54,
                    ),
                    label: const Text(
                      'Salir',
                      style: TextStyle(color: Colors.white54),
                    ),
                  ),
                  TextButton(
                    onPressed: _openRecovery,
                    child: Text(
                      '¿Olvidaste tu clave?',
                      style: TextStyle(
                        color: accent.withValues(alpha: 0.85),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildUnlockLayer() {
    final accent = Color(_config.matrixColorValue);
    switch (_config.unlockMethod) {
      case UnlockMethod.volume:
        if (!_config.allowEmergencyCornerBackup) {
          return const SizedBox.shrink();
        }
        return Positioned(
          top: 0,
          right: 0,
          child: GestureDetector(
            onLongPress: _dismissScreensaver,
            child: const SizedBox(width: 100, height: 100),
          ),
        );

      case UnlockMethod.pattern:
        final showRecoveryLink =
            !_config.patternHidden || _failedAttempts >= 2;
        return Stack(
          fit: StackFit.expand,
          children: [
            Center(
              child: PatternLockGrid(
                hiddenMode: _config.patternHidden,
                accentColor: accent,
                isError: _unlockError,
                dimension: _config.patternHidden ? 340 : 280,
                onPatternComplete: _onPatternAttempt,
              ),
            ),
            if (showRecoveryLink)
              Positioned(
                bottom: 24,
                left: 0,
                right: 0,
                child: Center(
                  child: TextButton(
                    onPressed: _openRecovery,
                    child: Text(
                      '¿Olvidaste tu patrón?',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.55),
                        fontSize: 13,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );

      case UnlockMethod.longPress:
        return _LongPressSectorZone(
          sector: _config.longPressSector,
          durationMs: _config.longPressDurationMs,
          hidden: _config.longPressHidden,
          accentColor: accent,
          onCompleted: _dismissScreensaver,
        );

      case UnlockMethod.pin:
        if (!_pinPromptVisible) {
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _pinPromptVisible = true),
            child: const SizedBox.expand(),
          );
        }
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => setState(() => _pinPromptVisible = false),
          child: ColoredBox(
            color: Colors.black.withValues(alpha: 0.72),
            child: Center(
              child: GestureDetector(
                onTap: () {},
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    PinPadOverlay(
                      expectedLength: _config.pinCode.length,
                      accentColor: accent,
                      hasError: _unlockError,
                      onPinSubmitted: _onPinAttempt,
                    ),
                    const SizedBox(height: 14),
                    TextButton(
                      onPressed: _openRecovery,
                      child: const Text(
                        '¿Olvidaste tu PIN?',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: Colors.black,
        body: _config.isAppLockMode
            ? _buildAppLockBody()
            : Focus(
                focusNode: _focusNode,
                autofocus: true,
                onKeyEvent: _onKeyEvent,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildBackground(),
                    _buildUnlockLayer(),
                    if (_alerts.isNotEmpty)
                      Positioned(
                        top: 44,
                        left: 16,
                        right: 16,
                        child: _ShieldedAlertsOverlay(
                          alerts: _alerts,
                          onAlertTap: (alert) {
                            PlatformBridge.openShieldedAlert(alert.packageName);
                          },
                        ),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

class _ShieldedAlertsOverlay extends StatelessWidget {
  const _ShieldedAlertsOverlay({
    required this.alerts,
    required this.onAlertTap,
  });

  final List<ShieldedAlert> alerts;
  final ValueChanged<ShieldedAlert> onAlertTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: alerts.take(4).map((alert) {
        final dotColor = Color(alert.colorValue);
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: GestureDetector(
            onTap: () => onAlertTap(alert),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xCC0A0A0A),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: dotColor.withValues(alpha: 0.45),
                  width: 1,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _AlertDot(color: dotColor, blinking: alert.isCall),
                  const SizedBox(width: 10),
                  const Text(
                    'Notificación',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _AlertDot extends StatefulWidget {
  const _AlertDot({required this.color, required this.blinking});

  final Color color;
  final bool blinking;

  @override
  State<_AlertDot> createState() => _AlertDotState();
}

class _AlertDotState extends State<_AlertDot>
    with SingleTickerProviderStateMixin {
  AnimationController? _blinkController;

  @override
  void initState() {
    super.initState();
    _syncBlinking();
  }

  @override
  void didUpdateWidget(covariant _AlertDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.blinking != widget.blinking) {
      _syncBlinking();
    }
  }

  void _syncBlinking() {
    if (widget.blinking) {
      _blinkController ??= AnimationController(
        vsync: this,
        duration: const Duration(milliseconds: 520),
      )..repeat(reverse: true);
    } else {
      _blinkController?.dispose();
      _blinkController = null;
    }
  }

  @override
  void dispose() {
    _blinkController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _blinkController;
    if (controller == null) {
      return Container(
        width: 11,
        height: 11,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withValues(alpha: 0.7),
              blurRadius: 6,
            ),
          ],
        ),
      );
    }

    return FadeTransition(
      opacity: Tween<double>(begin: 0.15, end: 1.0).animate(controller),
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: widget.color.withValues(alpha: 0.85),
              blurRadius: 10,
              spreadRadius: 1,
            ),
          ],
        ),
      ),
    );
  }
}

class _LongPressSectorZone extends StatefulWidget {
  const _LongPressSectorZone({
    required this.sector,
    required this.durationMs,
    required this.hidden,
    required this.accentColor,
    required this.onCompleted,
  });

  final LongPressSector sector;
  final int durationMs;
  final bool hidden;
  final Color accentColor;
  final VoidCallback onCompleted;

  @override
  State<_LongPressSectorZone> createState() => _LongPressSectorZoneState();
}

class _LongPressSectorZoneState extends State<_LongPressSectorZone>
    with SingleTickerProviderStateMixin {
  late final AnimationController _holdController;
  int? _activePointer;

  @override
  void initState() {
    super.initState();
    _holdController = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: widget.durationMs),
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed) {
          _activePointer = null;
          widget.onCompleted();
        }
      });
  }

  @override
  void didUpdateWidget(covariant _LongPressSectorZone oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.durationMs != widget.durationMs) {
      _holdController.duration = Duration(milliseconds: widget.durationMs);
    }
  }

  @override
  void dispose() {
    _holdController.dispose();
    super.dispose();
  }

  Alignment _alignmentForSector() {
    switch (widget.sector) {
      case LongPressSector.topRight:
        return Alignment.topRight;
      case LongPressSector.topLeft:
        return Alignment.topLeft;
      case LongPressSector.bottomRight:
        return Alignment.bottomRight;
      case LongPressSector.bottomLeft:
        return Alignment.bottomLeft;
      case LongPressSector.center:
        return Alignment.center;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: _alignmentForSector(),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (event) {
            if (_activePointer != null) return;
            _activePointer = event.pointer;
            _holdController.forward(from: 0);
          },
          onPointerUp: (event) {
            if (event.pointer == _activePointer) {
              _activePointer = null;
              _holdController.reset();
            }
          },
          onPointerCancel: (event) {
            if (event.pointer == _activePointer) {
              _activePointer = null;
              _holdController.reset();
            }
          },
          child: SizedBox(
            width: 112,
            height: 112,
            child: widget.hidden
                ? null
                : AnimatedBuilder(
                    animation: _holdController,
                    builder: (context, _) {
                      return Center(
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox(
                              width: 56,
                              height: 56,
                              child: CircularProgressIndicator(
                                value: _holdController.value > 0
                                    ? _holdController.value
                                    : 0.08,
                                strokeWidth: 3,
                                color: widget.accentColor.withValues(
                                  alpha: _holdController.value > 0 ? 0.9 : 0.25,
                                ),
                              ),
                            ),
                            Icon(
                              Icons.fingerprint,
                              size: 24,
                              color: widget.accentColor.withValues(
                                alpha: _holdController.value > 0 ? 0.9 : 0.3,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ),
      ),
    );
  }
}

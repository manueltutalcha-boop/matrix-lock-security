import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/lock_config.dart';
import '../services/platform_bridge.dart';
import '../widgets/matrix_atlas_effect.dart';
import '../widgets/pattern_lock_grid.dart';
import '../widgets/pin_pad_overlay.dart';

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
  bool _pinPromptVisible = false;
  bool _unlockError = false;
  Timer? _errorResetTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialConfig != null) {
      _config = widget.initialConfig!;
    } else {
      _loadConfig();
    }

    PlatformBridge.channel.setMethodCallHandler(_onNativeCall);
    _focusNode.requestFocus();
  }

  Future<dynamic> _onNativeCall(MethodCall call) async {
    if (call.method == 'onConfigUpdated' && call.arguments is Map) {
      final updated = LockConfig.fromMap(
        Map<Object?, Object?>.from(call.arguments as Map),
      );
      if (mounted) {
        setState(() {
          _config = updated;
          _pinPromptVisible = false;
          _unlockError = false;
          _volumeHistory.clear();
        });
      }
    }
    return null;
  }

  Future<void> _loadConfig() async {
    final loaded = await PlatformBridge.getConfig();
    if (!mounted) return;
    setState(() => _config = loaded);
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
    if (_config.unlockMethod != UnlockMethod.volume) {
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
    HapticFeedback.mediumImpact();
    PlatformBridge.unlockScreen();
    SystemNavigator.pop();
  }

  void _triggerError() {
    HapticFeedback.heavyImpact();
    _errorResetTimer?.cancel();
    setState(() => _unlockError = true);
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
        return Center(
          child: PatternLockGrid(
            hiddenMode: _config.patternHidden,
            accentColor: accent,
            isError: _unlockError,
            dimension: _config.patternHidden ? 340 : 280,
            onPatternComplete: _onPatternAttempt,
          ),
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
                child: PinPadOverlay(
                  expectedLength: _config.pinCode.length,
                  accentColor: accent,
                  hasError: _unlockError,
                  onPinSubmitted: _onPinAttempt,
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
        body: Focus(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _onKeyEvent,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _buildBackground(),
              _buildUnlockLayer(),
            ],
          ),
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

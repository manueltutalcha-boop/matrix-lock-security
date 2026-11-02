import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  runApp(const MatrixLockApp());
}

class MatrixLockApp extends StatelessWidget {
  const MatrixLockApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: MatrixLockScreen(),
    );
  }
}

class MatrixLockScreen extends StatefulWidget {
  const MatrixLockScreen({super.key});

  @override
  State<MatrixLockScreen> createState() => _MatrixLockScreenState();
}

class _MatrixLockScreenState extends State<MatrixLockScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _screenChannel = MethodChannel(
    'com.example.matrix_lock/screen',
  );
  final FocusNode _focusNode = FocusNode();
  static const List<LogicalKeyboardKey> _passcode = [
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeUp,
    LogicalKeyboardKey.audioVolumeDown,
    LogicalKeyboardKey.audioVolumeDown,
    LogicalKeyboardKey.audioVolumeDown,
  ];
  final List<LogicalKeyboardKey> _currentInput = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _focusNode.requestFocus();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _currentInput.clear();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      if (!_focusNode.hasFocus) {
        _focusNode.requestFocus();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final isVolumeKey =
        key == LogicalKeyboardKey.audioVolumeUp ||
        key == LogicalKeyboardKey.audioVolumeDown;
    if (!isVolumeKey) return KeyEventResult.ignored;

    if (event is KeyDownEvent) {
      _currentInput.add(key);
      if (_currentInput.length > _passcode.length) {
        _currentInput.removeAt(0);
      }
      _checkPasscode();
    }
    return KeyEventResult.handled;
  }

  void _dismissScreensaver() {
    _currentInput.clear();
    _screenChannel
        .invokeMethod<void>('moveToBackground')
        .catchError((Object _) {});
    SystemNavigator.pop();
  }

  void _checkPasscode() {
    if (_currentInput.length != _passcode.length) return;
    for (var index = 0; index < _passcode.length; index++) {
      if (_currentInput[index] != _passcode[index]) return;
    }
    _dismissScreensaver();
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
            children: [
              const MatrixEffect(),
              Positioned(
                top: 0,
                right: 0,
                child: GestureDetector(
                  onLongPress: _dismissScreensaver,
                  child: Container(
                    width: 100,
                    height: 100,
                    color: Colors.transparent,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// --- WIDGET DEL EFECTO MATRIX (60/120 FPS CON DELTA DE TIEMPO) ---

class MatrixEffect extends StatefulWidget {
  const MatrixEffect({super.key});

  @override
  State<MatrixEffect> createState() => _MatrixEffectState();
}

class MatrixColumn {
  MatrixColumn({
    required this.y,
    required this.speed,
    required this.trailLength,
  });

  double y;
  double speed;
  final int trailLength;
}

class FrameClock {
  final Stopwatch _stopwatch = Stopwatch();
  int _lastMicros = 0;

  void start() {
    if (!_stopwatch.isRunning) {
      _stopwatch.start();
      _lastMicros = _stopwatch.elapsedMicroseconds;
    }
  }

  void stop() {
    _stopwatch.stop();
  }

  /// Factor normalizado a 60 FPS (1.0 en 60 Hz, 0.5 en 120 Hz).
  double nextFrameFactor() {
    if (!_stopwatch.isRunning) return 1.0;
    final nowMicros = _stopwatch.elapsedMicroseconds;
    final deltaMicros = nowMicros - _lastMicros;
    _lastMicros = nowMicros;
    if (deltaMicros <= 0 || deltaMicros > 100000) {
      return 1.0;
    }
    return (deltaMicros / 1000000.0) * 60.0;
  }
}

class _MatrixEffectState extends State<MatrixEffect>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _controller;
  final FrameClock _frameClock = FrameClock();
  final Random _random = Random();
  final List<MatrixColumn> _columns = [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _frameClock.start();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 1),
    )..repeat();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _frameClock.start();
      if (!_controller.isAnimating) {
        _controller.repeat();
      }
    } else {
      _frameClock.stop();
      if (_controller.isAnimating) {
        _controller.stop();
      }
    }
  }

  void _configureColumns(double width, double height) {
    final count = (width / MatrixPainter.fontSize).ceil();
    if (_columns.length == count) return;
    _columns
      ..clear()
      ..addAll(
        List.generate(
          count,
          (_) => MatrixColumn(
            y: _random.nextDouble() * height - height,
            speed: _random.nextDouble() * 8.0 + 6.0,
            trailLength: _random.nextInt(12) + 8,
          ),
        ),
      );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _frameClock.stop();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _configureColumns(constraints.maxWidth, constraints.maxHeight);
        return CustomPaint(
          size: Size(constraints.maxWidth, constraints.maxHeight),
          painter: MatrixPainter(
            animation: _controller,
            columns: _columns,
            frameClock: _frameClock,
            random: _random,
          ),
        );
      },
    );
  }
}

class MatrixPainter extends CustomPainter {
  MatrixPainter({
    required Listenable animation,
    required this.columns,
    required this.frameClock,
    required this.random,
  }) : super(repaint: animation);

  static const double fontSize = 18;
  static const String characters =
      'ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ'
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const Color matrixGreen = Color(0xFF00FF41);

  static final TextPainter _textPainter = TextPainter(
    textDirection: TextDirection.ltr,
  );

  final List<MatrixColumn> columns;
  final FrameClock frameClock;
  final Random random;

  @override
  void paint(Canvas canvas, Size size) {
    final frameFactor = frameClock.nextFrameFactor();
    final height = size.height > 0 ? size.height : 500.0;

    for (var i = 0; i < columns.length; i++) {
      final column = columns[i];

      column.y += column.speed * frameFactor;
      if (column.y > height + fontSize * column.trailLength) {
        column
          ..y = -random.nextDouble() * height
          ..speed = random.nextDouble() * 8.0 + 6.0;
      }

      final x = i * fontSize;
      for (var trailIndex = column.trailLength; trailIndex >= 0; trailIndex--) {
        final y = column.y - trailIndex * fontSize;
        if (y < -fontSize || y > height + fontSize) {
          continue;
        }

        final isHead = trailIndex == 0;
        final opacity = isHead ? 1.0 : 1 - trailIndex / (column.trailLength + 1);
        final character = characters[random.nextInt(characters.length)];

        _textPainter.text = TextSpan(
          text: character,
          style: TextStyle(
            color: isHead ? Colors.white : matrixGreen.withValues(alpha: opacity),
            fontSize: fontSize,
            fontFamily: 'monospace',
            fontWeight: isHead ? FontWeight.bold : FontWeight.normal,
            shadows: [
              Shadow(
                blurRadius: isHead ? 10 : 6 * opacity,
                color: matrixGreen.withValues(alpha: opacity),
              ),
            ],
          ),
        );
        _textPainter.layout();
        _textPainter.paint(canvas, Offset(x, y));
      }
    }
  }

  @override
  bool shouldRepaint(covariant MatrixPainter oldDelegate) => true;
}

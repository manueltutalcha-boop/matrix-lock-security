import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Ultra-low-power Matrix rain renderer using a pre-baked glyph atlas,
/// single-call `canvas.drawRawAtlas`, zero per-frame allocations, and FPS capping.
class MatrixAtlasEffect extends StatefulWidget {
  const MatrixAtlasEffect({
    super.key,
    this.primaryColor = const Color(0xFF00FF41),
    this.targetFps = 24,
    this.density = 0.75,
  });

  final Color primaryColor;
  final int targetFps;
  final double density;

  @override
  State<MatrixAtlasEffect> createState() => _MatrixAtlasEffectState();
}

class _MatrixColumn {
  _MatrixColumn({
    required this.y,
    required this.speedPxPerSec,
    required this.trailLength,
    required this.charIndices,
  });

  double y;
  double speedPxPerSec;
  final int trailLength;
  final List<int> charIndices;
}

class _GlyphAtlas {
  _GlyphAtlas({
    required this.image,
    required this.cellSize,
    required this.columns,
    required this.glyphRects,
  });

  final ui.Image image;
  final double cellSize;
  final int columns;
  final List<Rect> glyphRects;

  void dispose() {
    image.dispose();
  }
}

class _MatrixAtlasEffectState extends State<MatrixAtlasEffect>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const String _characters =
      'ｦｧｨｩｪｫｬｭｮｯｰｱｲｳｴｵｶｷｸｹｺｻｼｽｾｿﾀﾁﾂﾃﾄﾅﾆﾇﾈﾉﾊﾋﾌﾍﾎﾏﾐﾑﾒﾓﾔﾕﾖﾗﾘﾙﾚﾛﾜﾝ'
      '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';
  static const double _baseFontSize = 18.0;
  static const int _atlasCols = 10;
  static const double _atlasCellPx = 32.0;

  late final Ticker _ticker;
  final ValueNotifier<int> _frameTick = ValueNotifier<int>(0);
  final Random _random = Random();
  final List<_MatrixColumn> _columns = [];

  _GlyphAtlas? _atlas;
  Duration _lastTickElapsed = Duration.zero;
  Duration _lastRenderElapsed = Duration.zero;
  double _lastWidth = 0;
  double _lastHeight = 0;
  double _lastDensity = -1;

  // Reusable typed buffers for canvas.drawRawAtlas (zero GC pressure per frame)
  Float32List _rstTransforms = Float32List(0);
  Float32List _srcRects = Float32List(0);
  Int32List _colors = Int32List(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _atlas = _buildGlyphAtlas();
    _ticker = createTicker(_onTick)..start();
  }

  @override
  void didUpdateWidget(covariant MatrixAtlasEffect oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.density != widget.density) {
      _lastDensity = -1;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (!_ticker.isActive) {
        _lastTickElapsed = Duration.zero;
        _lastRenderElapsed = Duration.zero;
        _ticker.start();
      }
    } else {
      if (_ticker.isActive) {
        _ticker.stop();
      }
    }
  }

  _GlyphAtlas _buildGlyphAtlas() {
    final rows = (_characters.length / _atlasCols).ceil();
    final widthPx = (_atlasCols * _atlasCellPx).toInt();
    final heightPx = (rows * _atlasCellPx).toInt();

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    final rects = <Rect>[];

    // Pre-bake white glyphs with a subtle halo ONCE; drawRawAtlas tints via BlendMode.modulate.
    for (var i = 0; i < _characters.length; i++) {
      final col = i % _atlasCols;
      final row = i ~/ _atlasCols;
      final cellX = col * _atlasCellPx;
      final cellY = row * _atlasCellPx;

      textPainter.text = TextSpan(
        text: _characters[i],
        style: const TextStyle(
          color: Colors.white,
          fontSize: _baseFontSize,
          fontFamily: 'monospace',
          fontWeight: FontWeight.w600,
          shadows: [
            Shadow(blurRadius: 6, color: Color(0xAAFFFFFF)),
          ],
        ),
      );
      textPainter.layout();

      final dx = cellX + (_atlasCellPx - textPainter.width) * 0.5;
      final dy = cellY + (_atlasCellPx - textPainter.height) * 0.5;
      textPainter.paint(canvas, Offset(dx, dy));

      rects.add(Rect.fromLTWH(cellX, cellY, _atlasCellPx, _atlasCellPx));
    }

    final picture = recorder.endRecording();
    final image = picture.toImageSync(widthPx, heightPx);
    picture.dispose();

    return _GlyphAtlas(
      image: image,
      cellSize: _atlasCellPx,
      columns: _atlasCols,
      glyphRects: rects,
    );
  }

  void _onTick(Duration elapsed) {
    final minFrameMicros = 1000000 ~/ widget.targetFps.clamp(10, 60);
    final elapsedMicros = elapsed.inMicroseconds;
    final sinceRender = elapsedMicros - _lastRenderElapsed.inMicroseconds;
    if (_lastRenderElapsed != Duration.zero && sinceRender < minFrameMicros) {
      return;
    }

    final dtSeconds = _lastTickElapsed == Duration.zero
        ? (minFrameMicros / 1000000.0)
        : ((elapsedMicros - _lastTickElapsed.inMicroseconds) / 1000000.0)
            .clamp(0.004, 0.12);

    _lastTickElapsed = elapsed;
    _lastRenderElapsed = elapsed;
    _advanceSimulation(dtSeconds);
    _frameTick.value++;
  }

  void _configureColumns(double width, double height, double density) {
    if (width <= 0 || height <= 0) return;
    if (_lastWidth == width &&
        _lastHeight == height &&
        _lastDensity == density &&
        _columns.isNotEmpty) {
      return;
    }
    _lastWidth = width;
    _lastHeight = height;
    _lastDensity = density;

    final spacing = _baseFontSize / density.clamp(0.35, 1.0);
    final count = max(6, (width / spacing).floor());
    final maxTrail = (10 + (density * 8).round()).clamp(8, 18);

    _columns
      ..clear()
      ..addAll(
        List.generate(count, (_) {
          final trail = _random.nextInt(maxTrail - 5) + 6;
          return _MatrixColumn(
            y: _random.nextDouble() * height - height,
            speedPxPerSec: (_random.nextDouble() * 240.0) + 190.0,
            trailLength: trail,
            charIndices: List<int>.generate(
              trail + 1,
              (_) => _random.nextInt(_characters.length),
            ),
          );
        }),
      );

    final maxSprites = count * (maxTrail + 1);
    if (_rstTransforms.length < maxSprites * 4) {
      _rstTransforms = Float32List(maxSprites * 4);
      _srcRects = Float32List(maxSprites * 4);
      _colors = Int32List(maxSprites);
    }
  }

  void _advanceSimulation(double dtSeconds) {
    if (_columns.isEmpty || _lastHeight <= 0) return;

    for (var i = 0; i < _columns.length; i++) {
      final column = _columns[i];
      column.y += column.speedPxPerSec * dtSeconds;
      if (column.y > _lastHeight + _baseFontSize * column.trailLength) {
        column.y = -_random.nextDouble() * _lastHeight * 0.8;
        column.speedPxPerSec = (_random.nextDouble() * 240.0) + 190.0;
      }

      // Mutate only 1-2 glyphs per column per step to reduce RNG work and look crisp.
      final charList = column.charIndices;
      if (charList.isNotEmpty) {
        charList[0] = _random.nextInt(_characters.length);
        if (_random.nextInt(5) == 0) {
          final idx = _random.nextInt(charList.length);
          charList[idx] = _random.nextInt(_characters.length);
        }
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    _frameTick.dispose();
    _atlas?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        _configureColumns(
          constraints.maxWidth,
          constraints.maxHeight,
          widget.density,
        );
        return CustomPaint(
          size: Size(constraints.maxWidth, constraints.maxHeight),
          isComplex: true,
          willChange: true,
          painter: _MatrixAtlasPainter(
            repaint: _frameTick,
            atlas: _atlas,
            columns: _columns,
            primaryColor: widget.primaryColor,
            density: widget.density,
            rstTransforms: _rstTransforms,
            srcRects: _srcRects,
            colors: _colors,
          ),
        );
      },
    );
  }
}

class _MatrixAtlasPainter extends CustomPainter {
  _MatrixAtlasPainter({
    required Listenable repaint,
    required this.atlas,
    required this.columns,
    required this.primaryColor,
    required this.density,
    required this.rstTransforms,
    required this.srcRects,
    required this.colors,
  }) : super(repaint: repaint);

  final _GlyphAtlas? atlas;
  final List<_MatrixColumn> columns;
  final Color primaryColor;
  final double density;
  final Float32List rstTransforms;
  final Float32List srcRects;
  final Int32List colors;

  static final Paint _atlasPaint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final glyphAtlas = atlas;
    if (glyphAtlas == null || columns.isEmpty) return;

    final spacing = size.width / columns.length;
    final cellSize = glyphAtlas.cellSize;
    final halfCell = cellSize * 0.5;
    final baseR = (primaryColor.r * 255.0).round() & 0xFF;
    final baseG = (primaryColor.g * 255.0).round() & 0xFF;
    final baseB = (primaryColor.b * 255.0).round() & 0xFF;

    var spriteCount = 0;
    final maxCapacity = colors.length;

    for (var colIdx = 0; colIdx < columns.length; colIdx++) {
      final column = columns[colIdx];
      final x = colIdx * spacing + spacing * 0.5;

      for (var trailIdx = column.trailLength; trailIdx >= 0; trailIdx--) {
        if (spriteCount >= maxCapacity) break;

        final y = column.y - trailIdx * _MatrixAtlasEffectState._baseFontSize;
        if (y < -cellSize || y > size.height + cellSize) continue;

        final charIndex = column.charIndices[trailIdx];
        final src = glyphAtlas.glyphRects[charIndex];
        final isHead = trailIdx == 0;
        final alpha = isHead
            ? 255
            : ((1.0 - (trailIdx / (column.trailLength + 1))) * 220)
                  .round()
                  .clamp(20, 220);

        final tOffset = spriteCount * 4;
        // RSTransform(scos=1, ssin=0, tx=x-halfCell, ty=y-halfCell)
        rstTransforms[tOffset] = 1.0;
        rstTransforms[tOffset + 1] = 0.0;
        rstTransforms[tOffset + 2] = x - halfCell;
        rstTransforms[tOffset + 3] = y - halfCell;

        srcRects[tOffset] = src.left;
        srcRects[tOffset + 1] = src.top;
        srcRects[tOffset + 2] = src.right;
        srcRects[tOffset + 3] = src.bottom;

        colors[spriteCount] = isHead
            ? 0xFFFFFFFF
            : (alpha << 24) | (baseR << 16) | (baseG << 8) | baseB;

        spriteCount++;
      }
    }

    if (spriteCount == 0) return;

    canvas.drawRawAtlas(
      glyphAtlas.image,
      Float32List.sublistView(rstTransforms, 0, spriteCount * 4),
      Float32List.sublistView(srcRects, 0, spriteCount * 4),
      Int32List.sublistView(colors, 0, spriteCount),
      BlendMode.modulate,
      Offset.zero & size,
      _atlasPaint,
    );
  }

  @override
  bool shouldRepaint(covariant _MatrixAtlasPainter oldDelegate) {
    return oldDelegate.primaryColor != primaryColor ||
        oldDelegate.density != density ||
        oldDelegate.atlas != atlas;
  }
}

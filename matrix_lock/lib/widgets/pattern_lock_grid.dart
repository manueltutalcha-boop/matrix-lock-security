import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PatternLockGrid extends StatefulWidget {
  const PatternLockGrid({
    super.key,
    required this.onPatternComplete,
    this.hiddenMode = false,
    this.accentColor = const Color(0xFF00FF41),
    this.dimension = 280,
    this.isError = false,
  });

  final ValueChanged<List<int>> onPatternComplete;
  final bool hiddenMode;
  final Color accentColor;
  final double dimension;
  final bool isError;

  @override
  State<PatternLockGrid> createState() => _PatternLockGridState();
}

class _PatternLockGridState extends State<PatternLockGrid> {
  final List<int> _selectedNodes = [];
  Offset? _dragPoint;

  Offset _nodeCenter(int index, Size size) {
    final col = index % 3;
    final row = index ~/ 3;
    final cellW = size.width / 3;
    final cellH = size.height / 3;
    return Offset(cellW * (col + 0.5), cellH * (row + 0.5));
  }

  int? _hitTest(Offset position, Size size) {
    final hitRadius = (size.width / 3) * 0.34;
    for (var i = 0; i < 9; i++) {
      final center = _nodeCenter(i, size);
      if ((position - center).distance <= hitRadius) {
        return i;
      }
    }
    return null;
  }

  int? _intermediateNode(int a, int b) {
    final ax = a % 3;
    final ay = a ~/ 3;
    final bx = b % 3;
    final by = b ~/ 3;
    if ((ax + bx).isEven && (ay + by).isEven) {
      final mx = (ax + bx) ~/ 2;
      final my = (ay + by) ~/ 2;
      final mid = my * 3 + mx;
      if (mid != a && mid != b) return mid;
    }
    return null;
  }

  void _handlePoint(Offset localPosition, Size size) {
    final hit = _hitTest(localPosition, size);
    var changed = false;
    if (hit != null && !_selectedNodes.contains(hit)) {
      if (_selectedNodes.isNotEmpty) {
        final mid = _intermediateNode(_selectedNodes.last, hit);
        if (mid != null && !_selectedNodes.contains(mid)) {
          _selectedNodes.add(mid);
        }
      }
      _selectedNodes.add(hit);
      HapticFeedback.selectionClick();
      changed = true;
    }
    if (!widget.hiddenMode || changed) {
      setState(() {
        _dragPoint = localPosition;
      });
    } else {
      _dragPoint = localPosition;
    }
  }

  void _finishPattern() {
    if (_selectedNodes.isEmpty) return;
    final completed = List<int>.unmodifiable(_selectedNodes);
    setState(() {
      _selectedNodes.clear();
      _dragPoint = null;
    });
    widget.onPatternComplete(completed);
  }

  @override
  Widget build(BuildContext context) {
    final size = Size.square(widget.dimension);
    return SizedBox.square(
      dimension: widget.dimension,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanStart: (details) => _handlePoint(details.localPosition, size),
        onPanUpdate: (details) => _handlePoint(details.localPosition, size),
        onPanEnd: (_) => _finishPattern(),
        onPanCancel: _finishPattern,
        child: CustomPaint(
          size: size,
          painter: _PatternPainter(
            selectedNodes: _selectedNodes,
            dragPoint: _dragPoint,
            hiddenMode: widget.hiddenMode,
            accentColor: widget.isError ? Colors.redAccent : widget.accentColor,
          ),
        ),
      ),
    );
  }
}

class _PatternPainter extends CustomPainter {
  _PatternPainter({
    required this.selectedNodes,
    required this.dragPoint,
    required this.hiddenMode,
    required this.accentColor,
  });

  final List<int> selectedNodes;
  final Offset? dragPoint;
  final bool hiddenMode;
  final Color accentColor;

  Offset _nodeCenter(int index, Size size) {
    final col = index % 3;
    final row = index ~/ 3;
    return Offset(
      (size.width / 3) * (col + 0.5),
      (size.height / 3) * (row + 0.5),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (hiddenMode) return;

    final ringPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;

    final activeRingPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4;

    final dotPaint = Paint()
      ..color = Colors.white54
      ..style = PaintingStyle.fill;

    final activeDotPaint = Paint()
      ..color = accentColor
      ..style = PaintingStyle.fill;

    final linePaint = Paint()
      ..color = accentColor.withValues(alpha: 0.7)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    if (selectedNodes.isNotEmpty) {
      final path = Path();
      final first = _nodeCenter(selectedNodes.first, size);
      path.moveTo(first.dx, first.dy);
      for (var i = 1; i < selectedNodes.length; i++) {
        final next = _nodeCenter(selectedNodes[i], size);
        path.lineTo(next.dx, next.dy);
      }
      if (dragPoint != null) {
        path.lineTo(dragPoint!.dx, dragPoint!.dy);
      }
      canvas.drawPath(path, linePaint);
    }

    for (var i = 0; i < 9; i++) {
      final center = _nodeCenter(i, size);
      final isSelected = selectedNodes.contains(i);
      canvas.drawCircle(
        center,
        isSelected ? 18 : 14,
        isSelected ? activeRingPaint : ringPaint,
      );
      canvas.drawCircle(
        center,
        isSelected ? 7 : 4,
        isSelected ? activeDotPaint : dotPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PatternPainter oldDelegate) {
    return oldDelegate.hiddenMode != hiddenMode ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.dragPoint != dragPoint ||
        oldDelegate.selectedNodes.length != selectedNodes.length;
  }
}

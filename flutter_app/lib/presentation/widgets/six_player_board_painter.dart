import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../game/six_player_board_geometry.dart';
import 'board_painter.dart';

class SixPlayerBoardPainter extends CustomPainter {
  const SixPlayerBoardPainter(
      {required this.activeColor, required this.labels});

  final String? activeColor;
  final Map<String, String> labels;

  @override
  void paint(Canvas canvas, Size size) {
    const geometryCenter = SixPlayerBoardGeometry.center;
    const colors = SixPlayerBoardGeometry.colors;
    const track = SixPlayerBoardGeometry.track;
    final cell = size.width / SixPlayerBoardGeometry.gridSize;
    canvas.save();
    canvas.scale(cell);

    final outer = Path()
      ..addPolygon(
          List.generate(colors.length, (side) {
            final corner = SixPlayerBoardGeometry.corner(side);
            return geometryCenter + (corner - geometryCenter) * 1.12;
          }),
          true);
    canvas.drawPath(outer, Paint()..color = const Color(0xFF18284C));
    canvas.drawPath(
        outer,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.06
          ..color = const Color(0xFF617193));

    for (var side = 0; side < colors.length; side++) {
      final name = colors[side];
      final color = BoardPainter.colorOf(name);
      final corner = SixPlayerBoardGeometry.corner(side);
      final home = SixPlayerBoardGeometry.laneCenter(side, 5);
      final start =
          SixPlayerBoardGeometry.ringCenter(track.startOffsets[name]!);
      canvas.drawLine(
          corner,
          home,
          Paint()
            ..strokeWidth = 0.26
            ..color = color.withValues(alpha: 0.55));
      canvas.drawLine(
          SixPlayerBoardGeometry.baseCenter(side),
          start,
          Paint()
            ..strokeWidth = 0.20
            ..color = color.withValues(alpha: 0.55));
      for (var step = 0; step < 5; step++) {
        _cell(canvas, SixPlayerBoardGeometry.laneCenter(side, step),
            color.withValues(alpha: 0.88));
      }
      canvas.drawCircle(home, 0.46, Paint()..color = color);
      canvas.drawCircle(home, 0.29, Paint()..color = const Color(0xFF19274C));
      _drawBase(canvas, side, color, labels[name] ?? 'P${side + 1}',
          active: name == activeColor);
    }

    for (var square = 0; square < track.length; square++) {
      final center = SixPlayerBoardGeometry.ringCenter(square);
      final slot = square % SixPlayerBoardGeometry.cellsPerSide;
      if (slot == 1) {
        final color = BoardPainter.colorOf(
            colors[square ~/ SixPlayerBoardGeometry.cellsPerSide]);
        _cell(canvas, center, color);
        final next =
            SixPlayerBoardGeometry.ringCenter((square + 1) % track.length);
        final direction = (next - center) / (next - center).distance;
        final perpendicular = Offset(-direction.dy, direction.dx);
        final arrow = Path()
          ..addPolygon([
            center + direction * 0.26,
            center - direction * 0.15 + perpendicular * 0.18,
            center - direction * 0.15 - perpendicular * 0.18,
          ], true);
        canvas.drawPath(arrow, Paint()..color = Colors.white);
      } else if (track.safeSquares.contains(square)) {
        _cell(canvas, center, const Color(0xFFFFE8A4));
        canvas.drawCircle(
            center, 0.16, Paint()..color = const Color(0xFF8E5F0B));
      } else {
        _cell(canvas, center, const Color(0xFFF2F4FA));
      }
    }

    canvas.drawCircle(geometryCenter, 0.55, Paint()..color = AppColors.gold);
    canvas.drawCircle(
        geometryCenter, 0.40, Paint()..color = const Color(0xFF1E2C51));
    canvas.restore();
  }

  void _cell(Canvas canvas, Offset center, Color color) {
    final tile = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 0.86, height: 0.86),
      const Radius.circular(0.19),
    );
    canvas.drawRRect(tile, Paint()..color = color);
  }

  void _drawBase(Canvas canvas, int side, Color color, String name,
      {required bool active}) {
    final center = SixPlayerBoardGeometry.baseCenter(side);
    final rect = Rect.fromCenter(center: center, width: 3.08, height: 3.03);
    final base = RRect.fromRectAndRadius(rect, const Radius.circular(0.45));
    canvas.drawRRect(
        base,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color.lerp(color, Colors.white, 0.15)!,
              BoardPainter.darkOf(color)
            ],
          ).createShader(rect));
    canvas.drawRRect(
        base,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = active ? 0.14 : 0.06
          ..color = active ? AppColors.goldLight : Colors.white38);

    for (var i = 0; i < 4; i++) {
      final slot = SixPlayerBoardGeometry.baseSlot(side, i);
      canvas.drawCircle(slot, 0.50, Paint()..color = Colors.white70);
      canvas.drawCircle(
          slot, 0.41, Paint()..color = BoardPainter.darkOf(color));
    }

    final label = TextPainter(
      text: TextSpan(
          text: name,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 0.66,
            fontWeight: FontWeight.w800,
          )),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, center - Offset(label.width / 2, 1.31));
    label.dispose();
  }

  @override
  bool shouldRepaint(SixPlayerBoardPainter oldDelegate) =>
      oldDelegate.activeColor != activeColor || oldDelegate.labels != labels;
}

import 'dart:math' as math;
import 'dart:ui';

import 'board_geometry.dart';

class SixPlayerBoardGeometry {
  SixPlayerBoardGeometry._();

  static const colors = ['red', 'green', 'yellow', 'blue', 'purple', 'orange'];
  static const gridSize = 24;
  static const cellsPerSide = 8;
  static const track = LudoTrack(
    length: 6 * cellsPerSide,
    startOffsets: {
      'red': 1,
      'green': 9,
      'yellow': 17,
      'blue': 25,
      'purple': 33,
      'orange': 41,
    },
    safeSquares: {1, 5, 9, 13, 17, 21, 25, 29, 33, 37, 41, 45},
  );

  static const center = Offset(gridSize / 2, gridSize / 2);
  static const _ringRadius = 8.0;

  static final _directions = List<Offset>.generate(colors.length, (side) {
    final angle = -math.pi / 2 + side * math.pi / 3;
    return Offset(math.cos(angle), math.sin(angle));
  }, growable: false);

  static Offset corner(int side) => center + _directions[side] * _ringRadius;

  static Offset ringCenter(int square) {
    final side = square ~/ cellsPerSide;
    return Offset.lerp(corner(side), corner((side + 1) % colors.length),
        (square % cellsPerSide) / cellsPerSide)!;
  }

  static Offset baseCenter(int side) => center + _directions[side] * 10.3;

  static Offset baseSlot(int side, int tokenIndex) =>
      baseCenter(side) +
      Offset(
        tokenIndex.isEven ? -0.72 : 0.72,
        tokenIndex < 2 ? -0.05 : 0.98,
      );

  static Offset laneCenter(int side, int step) =>
      center + _directions[side] * (_ringRadius - 1.14 * (step + 1));

  static Offset tokenCenter(String color, int position, int tokenIndex) {
    final side = colors.indexOf(color);
    if (position < 0) return baseSlot(side, tokenIndex);
    if (track.isOnRing(position)) {
      return ringCenter(track.absoluteSquare(color, position));
    }
    return laneCenter(
        side, position.clamp(track.length, track.home) - track.length);
  }
}

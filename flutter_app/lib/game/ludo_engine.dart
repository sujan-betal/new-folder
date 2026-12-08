import 'board_geometry.dart';

/// Pure Ludo rules engine shared by local play and online state rendering.
class LudoEngine {
  LudoEngine._();

  static const int basePos = -1;
  static const int trackEnd = BoardGeometry.trackLength - 1;
  static const int laneStart = BoardGeometry.trackLength;
  static const int homeDone = laneStart + 5;

  static List<int> initialTokens() => [basePos, basePos, basePos, basePos];

  /// Target position per token index; null where the token cannot move.
  static List<int?> legalTargets(List<int> tokens, int dice,
      {LudoTrack track = BoardGeometry.track}) {
    final targets = List<int?>.filled(tokens.length, null);
    for (var i = 0; i < tokens.length; i++) {
      final pos = tokens[i];
      if (pos == track.home) continue;
      if (pos == basePos) {
        if (dice == 6) targets[i] = 0;
        continue;
      }
      final target = pos + dice;
      if (target <= track.home) targets[i] = target;
    }
    return targets;
  }

  static bool hasAnyMove(List<int> tokens, int dice,
          {LudoTrack track = BoardGeometry.track}) =>
      legalTargets(tokens, dice, track: track).any((t) => t != null);

  /// The squares a legal move can land on for this roll.
  static Set<int> landingPositions(List<int> tokens, int dice,
          {LudoTrack track = BoardGeometry.track}) =>
      legalTargets(tokens, dice, track: track).whereType<int>().toSet();

  static MoveResult applyMove(
    Map<String, List<int>> allTokens,
    String color,
    int tokenIndex,
    int dice, {
    LudoTrack track = BoardGeometry.track,
  }) {
    final tokens = allTokens[color]!;
    final current = tokens[tokenIndex];

    final target = current == basePos ? 0 : current + dice;
    if (target > track.home) throw StateError('Move overshoots home');
    tokens[tokenIndex] = target;
    return _resolveMove(allTokens, color, target, current, track);
  }

  static bool isFinished(List<int> tokens,
          {LudoTrack track = BoardGeometry.track}) =>
      tokens.every((p) => p == track.home);

  /// Capture/finish resolution for a token that has ALREADY been moved
  /// (animated step by step) to [finalPos].
  static MoveResult resolveAfterMove(
    Map<String, List<int>> allTokens,
    String color,
    int finalPos, {
    LudoTrack track = BoardGeometry.track,
  }) =>
      _resolveMove(allTokens, color, finalPos, -2, track);

  static MoveResult _resolveMove(
    Map<String, List<int>> allTokens,
    String color,
    int finalPos,
    int from,
    LudoTrack track,
  ) {
    final capturedColors = <String>{};
    final victims = <CapturedToken>[];
    if (track.isOnRing(finalPos) && !track.isSafe(color, finalPos)) {
      final square = track.absoluteSquare(color, finalPos);
      for (final other in track.startOffsets.keys) {
        final opponentTokens = allTokens[other];
        if (other == color || opponentTokens == null) continue;
        for (var i = 0; i < opponentTokens.length; i++) {
          final position = opponentTokens[i];
          if (!track.isOnRing(position) ||
              track.absoluteSquare(other, position) != square) {
            continue;
          }
          opponentTokens[i] = basePos;
          capturedColors.add(other);
          victims.add(
              CapturedToken(color: other, tokenIndex: i, fromPos: position));
        }
      }
    }

    return MoveResult(
      from: from,
      to: finalPos,
      captured: victims.isNotEmpty,
      capturedColors: capturedColors.toList(),
      victims: victims,
      reachedHome: finalPos == track.home,
      finished: isFinished(allTokens[color]!, track: track),
    );
  }

  static int tokensHome(List<int> tokens,
          {LudoTrack track = BoardGeometry.track}) =>
      tokens.where((p) => p == track.home).length;

  static int progressOf(List<int> tokens) =>
      tokens.where((p) => p != basePos).fold(0, (sum, p) => sum + p);

  static String nextColor(
    List<String> order,
    String current,
    Map<String, List<int>> tokens, {
    LudoTrack track = BoardGeometry.track,
  }) {
    final index = order.indexOf(current);
    for (var step = 1; step <= order.length; step++) {
      final candidate = order[(index + step) % order.length];
      if (!isFinished(tokens[candidate]!, track: track)) return candidate;
    }
    return current;
  }
}

class CapturedToken {
  const CapturedToken({
    required this.color,
    required this.tokenIndex,
    required this.fromPos,
  });

  final String color;
  final int tokenIndex;

  /// Ring position the victim occupied when it was cut.
  final int fromPos;
}

/// Visual effect kinds for the presentation layer.
enum FxKind { flame, sparkle }

/// One board square where an effect should play.
class FxSpot {
  const FxSpot({
    required this.color,
    required this.tokenIndex,
    required this.pos,
  });

  final String color;
  final int tokenIndex;
  final int pos;
}

/// A numbered visual event (kill flames / home sparkles) for the UI.
class BoardFx {
  const BoardFx({required this.id, required this.kind, required this.spots});

  final int id;
  final FxKind kind;
  final List<FxSpot> spots;
}

class MoveResult {
  MoveResult({
    required this.from,
    required this.to,
    required this.captured,
    required this.capturedColors,
    this.victims = const [],
    required this.reachedHome,
    required this.finished,
  });

  final int from;
  final int to;
  final bool captured;
  final List<String> capturedColors;
  final List<CapturedToken> victims;
  final bool reachedHome;
  final bool finished;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/constants/app_colors.dart';
import '../../game/board_geometry.dart';
import '../../game/ludo_engine.dart';
import '../../game/six_player_board_geometry.dart';
import 'board_painter.dart';
import 'flame_burst.dart';
import 'pawn_token.dart';
import 'six_player_board_painter.dart';

class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.tokens,
    required this.currentColor,
    required this.movable,
    this.onTokenTap,
    this.highlightCurrent = true,
    this.boardFx,
    this.landings = const {},
    this.labels = const {},
    this.sixPlayers = false,
  });

  /// Four pawn positions relative to each player's start.
  final Map<String, List<int>> tokens;
  final String currentColor;
  final Set<int> movable;

  /// Relative positions the movable tokens would land on - ringed on the board
  /// so the player can see where a throw leads before committing.
  final Set<int> landings;

  /// Player name per colour, drawn just outside each base.
  final Map<String, String> labels;

  /// (color, tokenIndex) -> tap
  final void Function(String color, int tokenIndex)? onTokenTap;
  final bool highlightCurrent;

  /// Latest visual event (kill flames / home sparkles).
  final BoardFx? boardFx;
  final bool sixPlayers;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> {
  int? _lastFxId;
  final List<_ActiveBurst> _bursts = [];

  /// Must match the controller's per-cell hop interval so the arc and the
  /// next board update stay in step.
  static const Duration _hop = Duration(milliseconds: 105);

  /// Room reserved above and below the grid for the player names.
  double labelStripFor(double side) => side * 0.075;

  void _consumeFx(double cell) {
    final fx = widget.boardFx;
    if (fx == null || fx.id == _lastFxId) return;
    _lastFxId = fx.id;
    _bursts.clear();
    for (final spot in fx.spots) {
      final center = _tokenCenter(spot.color, spot.pos, spot.tokenIndex, cell);
      _bursts.add(_ActiveBurst(
        key: ValueKey('fx_${fx.id}_${spot.color}_${spot.tokenIndex}'),
        center: center,
        style: fx.kind == FxKind.flame ? FxStyle.flame : FxStyle.sparkle,
      ));
    }
  }

  Offset _tokenCenter(String color, int position, int index, double cell) {
    if (widget.sixPlayers) {
      return SixPlayerBoardGeometry.tokenCenter(color, position, index) * cell;
    }
    return BoardGeometry.tokenCenter(
        color: color, pos: position, tokenIndex: index, cell: cell);
  }

  bool _canMove(_TokenEntry entry) =>
      entry.color == widget.currentColor &&
      widget.movable.contains(entry.tokenIndex);

  void _tapNearPawn(Offset tap, List<_TokenEntry> entries, double cell) {
    var closestDistance = cell * 1.1;
    _TokenEntry? closest;
    for (final entry in entries.where(_canMove)) {
      final distance = (entry.center - tap).distance;
      if (distance < closestDistance) {
        closest = entry;
        closestDistance = distance;
      }
    }
    if (closest != null) {
      widget.onTokenTap?.call(closest.color, closest.tokenIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        // Gold-lipped frame around the playing grid.
        // Ludo King gives the board a thin white margin, nothing more.
        const framePad = 5.0;
        final outer = constraints.biggest.shortestSide;
        final labelStrip = widget.sixPlayers ? 0.0 : labelStripFor(outer);
        final side = math.max(0.0, outer - framePad * 2 - labelStrip * 2);
        final gridSize = widget.sixPlayers
            ? SixPlayerBoardGeometry.gridSize
            : BoardGeometry.gridSize;
        final cell = side / gridSize;
        final activeColor =
            widget.highlightCurrent ? widget.currentColor : null;

        _consumeFx(cell);

        final tokens = widget.tokens;
        final entries = <_TokenEntry>[];
        tokens.forEach((color, positions) {
          for (var i = 0; i < positions.length; i++) {
            final center = _tokenCenter(color, positions[i], i, cell);
            entries.add(_TokenEntry(color, i, center));
          }
        });

        // Fan out tokens that share a spot so none hides behind another.
        final grouped = <String, List<_TokenEntry>>{};
        for (final e in entries) {
          final key = '${e.center.dx.toStringAsFixed(1)}:'
              '${e.center.dy.toStringAsFixed(1)}';
          grouped.putIfAbsent(key, () => []).add(e);
        }
        for (final group in grouped.values) {
          if (group.length <= 1) continue;
          final spread = cell * 0.24;
          for (var i = 0; i < group.length; i++) {
            final angle = 2 * math.pi * i / group.length - math.pi / 2;
            group[i].center = Offset(
              group[i].center.dx + spread * math.cos(angle),
              group[i].center.dy + spread * math.sin(angle),
            );
          }
        }

        return Container(
          width: outer,
          height: outer,
          padding: EdgeInsets.fromLTRB(
            framePad,
            framePad + labelStrip,
            framePad,
            framePad + labelStrip,
          ),
          decoration: BoxDecoration(
            color: widget.sixPlayers ? const Color(0xFF243B6B) : Colors.white,
            border: widget.sixPlayers
                ? Border.all(color: AppColors.gold.withValues(alpha: 0.55))
                : null,
            borderRadius:
                BorderRadius.circular(widget.sixPlayers ? 18 : framePad * 0.6),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.45),
                blurRadius: 16,
                offset: const Offset(0, 7),
              ),
            ],
          ),
          child: SizedBox(
            width: side,
            height: side,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: widget.sixPlayers &&
                      widget.movable.isNotEmpty &&
                      widget.onTokenTap != null
                  ? (details) =>
                      _tapNearPawn(details.localPosition, entries, cell)
                  : null,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: CustomPaint(
                      painter: widget.sixPlayers
                          ? SixPlayerBoardPainter(
                              activeColor: activeColor, labels: widget.labels)
                          : BoardPainter(activeColor: activeColor),
                    ),
                  ),
                  // Names live in the margin just outside each base, the way
                  // Ludo King writes "You" and "Bot" beside the board.
                  if (!widget.sixPlayers)
                    ..._nameLabels(side, cell, labelStrip),
                  for (final spot in _landingSpots(cell))
                    _LandingHalo(
                      key: ValueKey(
                          'land_${widget.currentColor}_${spot.dx}_${spot.dy}'),
                      center: spot,
                      size: cell,
                      color: BoardPainter.colorOf(widget.currentColor),
                    ),
                  for (final e in entries.where((entry) => !_canMove(entry)))
                    _token(e, cell),
                  for (final e in entries.where(_canMove)) _token(e, cell),
                  for (final burst in _bursts)
                    Positioned(
                      key: burst.key,
                      left: burst.center.dx - cell * 1.1,
                      top: burst.center.dy - cell * 1.1,
                      width: cell * 2.2,
                      height: cell * 2.2,
                      child: FlameBurst(
                        style: burst.style,
                        onFinished: () => _removeBurst(burst.key),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  /// Player names, positioned in the strip above (top-row bases) and below
  /// (bottom-row bases) the board.
  List<Widget> _nameLabels(double side, double cell, double labelStrip) {
    if (widget.labels.isEmpty) return const [];
    final out = <Widget>[];
    for (final entry in widget.labels.entries) {
      final origin = BoardGeometry.baseOrigins[entry.key];
      if (origin == null || entry.value.isEmpty) continue;
      final topRow = origin.dy < 4;
      out.add(
        Positioned(
          key: ValueKey('name_${entry.key}'),
          left: 0,
          right: 0,
          top: topRow ? -labelStrip * 0.92 : side + labelStrip * 0.12,
          height: labelStrip,
          child: Center(
            child: Text(
              entry.value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: labelStrip * 0.62,
                fontWeight: FontWeight.w900,
                height: 1.0,
                color: Colors.white,
                // Halo rather than a box, so it sits on the dark backdrop.
                shadows: const [
                  Shadow(color: Color(0xE6000000), blurRadius: 4),
                  Shadow(color: Color(0xE6000000), blurRadius: 4),
                  Shadow(color: Color(0xCC000000), blurRadius: 1),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return out;
  }

  /// Centres of the squares the current throw can reach. Two tokens that can
  /// land on the same square get one ring - stacked halos on one square just
  /// look like a rendering bug.
  List<Offset> _landingSpots(double cell) {
    final seen = <int>{};
    final spots = <Offset>[];
    for (final pos in widget.landings) {
      final c = _tokenCenter(widget.currentColor, pos, 0, cell);
      final key = (c.dx * 4).round() * 100000 + (c.dy * 4).round();
      if (seen.add(key)) spots.add(c);
    }
    return spots;
  }

  void _removeBurst(Key key) {
    if (!mounted) return;
    setState(() {
      _bursts.removeWhere((b) => b.key == key);
    });
  }

  Widget _token(_TokenEntry entry, double cell) {
    final color = BoardPainter.colorOf(entry.color);
    final canMove = _canMove(entry);
    final size = cell * 0.86;

    return _HoppingToken(
      key: ValueKey('${entry.color}_${entry.tokenIndex}'),
      center: entry.center,
      size: size,
      color: color,
      glowing: canMove,
      duration: _hop,
      onTap: canMove && widget.onTokenTap != null
          ? () => widget.onTokenTap!(entry.color, entry.tokenIndex)
          : null,
      pulse: canMove,
    );
  }
}

/// Animates a pawn from where it was to where the engine just put it, adding
/// the little arc + squash that makes a move read as a hop rather than a slide.
class _HoppingToken extends StatefulWidget {
  const _HoppingToken({
    super.key,
    required this.center,
    required this.size,
    required this.color,
    required this.glowing,
    required this.duration,
    this.onTap,
    this.pulse = false,
  });

  final Offset center;
  final double size;
  final Color color;

  /// Gold halo + rim while the token is a legal target.
  final bool glowing;
  final Duration duration;
  final VoidCallback? onTap;

  /// Heartbeat halo while the token is a legal target.
  final bool pulse;

  @override
  State<_HoppingToken> createState() => _HoppingTokenState();
}

class _HoppingTokenState extends State<_HoppingToken>
    with TickerProviderStateMixin {
  late final AnimationController _hop = AnimationController(
    vsync: this,
    duration: widget.duration,
  );
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 620),
  );
  late final Animation<double> _pulseScale =
      Tween<double>(begin: 0.93, end: 1.09).animate(
    CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
  );

  Offset _from = Offset.zero;
  Offset _current = Offset.zero;
  bool _started = false;
  bool _teleport = false;
  double _t = 0;

  @override
  void initState() {
    super.initState();
    _current = widget.center;
    _from = widget.center;
    _hop.addListener(_tick);
    if (widget.pulse) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(covariant _HoppingToken oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _hop.duration = widget.duration;
    }
    if (widget.center != oldWidget.center) {
      _from = _current;
      _started = true;
      // A token cut on the track is yanked back to its yard - arc that and it
      // would sail backwards across the board, so jump it flat instead.
      _teleport = (_current - widget.center).distance >
          (widget.size + widget.size) * 1.5;
      _hop.forward(from: 0);
    }
    if (widget.pulse && !_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    } else if (!widget.pulse && _pulse.isAnimating) {
      _pulse.stop();
      _pulse.value = 0;
    }
  }

  void _tick() {
    // easeInOutCubic on a per-cell hop gives one continuous-looking glide
    // instead of a stop-start stair.
    final eased = Curves.easeInOutCubic.transform(_hop.value);
    setState(() {
      _t = _hop.value;
      _current = Offset.lerp(_from, widget.center, eased)!;
    });
  }

  @override
  void dispose() {
    _hop
      ..removeListener(_tick)
      ..dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final center = reduceMotion ? widget.center : _current;
    final arc =
        _started && !_teleport && !reduceMotion ? math.sin(_t * math.pi) : 0.0;
    final size = widget.size;
    final scale = 1.0 + arc * 0.05;

    // footRatio is where the painted pawn meets the ground inside its box.
    const footRatio = PawnToken.heightRatio;

    // Seat the pawn slightly below the square's centre so it reads as standing
    // in the cell rather than floating above it - while keeping the foot
    // inside the recessed cradle painted in the yard.
    const seatDrop = 0.26;

    // The pawn raises itself off the board via PawnToken.hop so its shadow
    // stays planted; only the squash and the drift live out here.
    Widget pawn = PawnToken(
      size: size,
      color: widget.color,
      glowing: widget.glowing,
      hop: arc,
    );
    if (widget.onTap != null) {
      // The detector wraps the painted pawn (not the whole slot) so a tall hit
      // area never steals taps meant for the token in the row above.
      pawn = GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: widget.onTap,
        child: pawn,
      );
    }

    Widget body = Transform.scale(
      scale: scale,
      // Keep the feet pinned while the body stretches on the way up.
      child: Transform.translate(
        offset: Offset(0, size * footRatio * (1 - scale)),
        child: pawn,
      ),
    );

    if (widget.pulse && !reduceMotion) {
      body = ScaleTransition(scale: _pulseScale, child: body);
    }

    return Positioned(
      left: center.dx - size / 2,
      top: center.dy - size * footRatio + size * seatDrop,
      width: size,
      height: size * (footRatio + 0.1),
      child: body,
    );
  }
}

class _TokenEntry {
  _TokenEntry(this.color, this.tokenIndex, this.center);

  final String color;
  final int tokenIndex;
  Offset center;
}

/// Breathing ring on a square the current throw can reach.
class _LandingHalo extends StatefulWidget {
  const _LandingHalo({
    super.key,
    required this.center,
    required this.size,
    required this.color,
  });

  final Offset center;
  final double size;
  final Color color;

  @override
  State<_LandingHalo> createState() => _LandingHaloState();
}

class _LandingHaloState extends State<_LandingHalo>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 760),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.center.dx - widget.size,
      top: widget.center.dy - widget.size,
      width: widget.size * 2,
      height: widget.size * 2,
      child: IgnorePointer(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_controller.value);
            return CustomPaint(
              painter: _LandingHaloPainter(
                color: widget.color,
                pulse: t,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LandingHaloPainter extends CustomPainter {
  _LandingHaloPainter({required this.color, required this.pulse});

  final Color color;
  final double pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 2; // half-extent == one board cell
    final center = Offset(size.width / 2, size.height / 2);

    // Soft coloured wash so the square reads as "goes here" at a glance.
    canvas.drawCircle(
      center,
      s * (0.86 + pulse * 0.06),
      Paint()
        ..color = color.withValues(alpha: 0.18 + pulse * 0.14)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, s * 0.10),
    );
    // Crisp ring.
    canvas.drawCircle(
      center,
      s * (0.72 + pulse * 0.10),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * (0.09 + pulse * 0.05)
        ..color = Colors.white.withValues(alpha: 0.55 + pulse * 0.45),
    );
    canvas.drawCircle(
      center,
      s * (0.72 + pulse * 0.10),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.05
        ..color = Color.lerp(color, Colors.white, pulse * 0.6)!
            .withValues(alpha: 0.95),
    );
    // Four corner ticks - reads as a target marker, not a glow blob.
    for (var i = 0; i < 4; i++) {
      final a = math.pi / 4 + i * math.pi / 2;
      final dir = Offset(math.cos(a), math.sin(a));
      final from = center + dir * (s * 0.86);
      final to = center + dir * (s * 1.0);
      canvas.drawLine(
        from,
        to,
        Paint()
          ..strokeWidth = s * 0.07
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: 0.5 + pulse * 0.5),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _LandingHaloPainter oldDelegate) =>
      oldDelegate.pulse != pulse || oldDelegate.color != color;
}

class _ActiveBurst {
  const _ActiveBurst({
    required this.key,
    required this.center,
    required this.style,
  });

  final Key key;
  final Offset center;
  final FxStyle style;
}

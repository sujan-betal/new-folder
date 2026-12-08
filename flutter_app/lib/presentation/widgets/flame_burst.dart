import 'dart:math' as math;

import 'package:flame/components.dart';
import 'package:flame/game.dart';
import 'package:flame/particles.dart';
import 'package:flutter/material.dart';

enum FxStyle { flame, sparkle }

class FlameBurst extends StatefulWidget {
  const FlameBurst({super.key, required this.style, required this.onFinished});

  final FxStyle style;
  final VoidCallback onFinished;

  @override
  State<FlameBurst> createState() => _FlameBurstState();
}

class _FlameBurstState extends State<FlameBurst> {
  late final _BurstGame _game = _BurstGame(widget.style, () {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onFinished();
    });
  });

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: RepaintBoundary(child: GameWidget(game: _game)),
      );
}

class _BurstGame extends FlameGame {
  _BurstGame(this.style, this.onFinished);

  final FxStyle style;
  final VoidCallback onFinished;
  static const _duration = 0.72;
  double _elapsed = 0;

  @override
  Color backgroundColor() => Colors.transparent;

  @override
  Future<void> onLoad() async {
    final capture = style == FxStyle.flame;
    final radius = size.x * 0.45;
    final random = math.Random(capture ? 7 : 13);
    final bright = capture ? const Color(0xFFFFE6A2) : const Color(0xFFFFF3CF);
    final dark = capture ? const Color(0xFFF24F37) : const Color(0xFFFFB935);

    await add(ParticleSystemComponent(
      position: size / 2,
      particle: ComposedParticle(
        lifespan: _duration,
        applyLifespanToChildren: false,
        children: [
          ComputedParticle(
            lifespan: 0.4,
            renderer: (canvas, p) {
              final t = p.progress;
              final ink = Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 1 + (1 - t) * 2
                ..color = bright.withValues(alpha: (1 - t) * 0.88);
              canvas.drawCircle(Offset.zero, radius * (0.28 + 0.68 * t), ink);
            },
          ),
          ...List.generate(22, (index) {
            final angle = index * math.pi * 2 / 22 + random.nextDouble() * 0.3;
            final distance = 0.35 + random.nextDouble() * 0.55;
            final width = radius * (0.065 + random.nextDouble() * 0.095);
            final color = Color.lerp(bright, dark, random.nextDouble())!;
            return ComputedParticle(
              lifespan: 0.43 + random.nextDouble() * 0.28,
              renderer: (canvas, p) {
                final t = p.progress;
                final travel =
                    radius * distance * Curves.easeOutCubic.transform(t);
                final point = Offset(
                  math.cos(angle) * travel,
                  math.sin(angle) * travel - (capture ? radius * t * 0.19 : 0),
                );
                final scale = width * (1 - t * 0.7);
                final paint = Paint()..color = color.withValues(alpha: 1 - t);
                if (capture || index.isEven) {
                  canvas.drawCircle(point, scale, paint);
                } else {
                  final star = Path()
                    ..moveTo(point.dx, point.dy - scale * 1.8)
                    ..lineTo(point.dx + scale, point.dy)
                    ..lineTo(point.dx, point.dy + scale * 1.8)
                    ..lineTo(point.dx - scale, point.dy)
                    ..close();
                  canvas.drawPath(star, paint);
                }
              },
            );
          }),
        ],
      ),
    ));
  }

  @override
  void update(double dt) {
    super.update(dt);
    if (_elapsed >= _duration) return;
    _elapsed += dt;
    if (_elapsed >= _duration) onFinished();
  }
}

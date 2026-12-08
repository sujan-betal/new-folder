import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

class VictoryBadge extends StatelessWidget {
  const VictoryBadge({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: 192,
        height: 94,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (!MediaQuery.disableAnimationsOf(context))
              Positioned.fill(
                child: ExcludeSemantics(
                  child: Lottie.asset(
                    'assets/animations/victory_confetti.json',
                    fit: BoxFit.contain,
                    repeat: false,
                  ),
                ),
              ),
            child,
          ],
        ),
      );
}

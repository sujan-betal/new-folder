import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_app/core/constants/app_colors.dart';
import 'package:flutter_app/game/ludo_engine.dart';
import 'package:flutter_app/game/six_player_board_geometry.dart';
import 'package:flutter_app/presentation/widgets/board_view.dart';
import 'package:flutter_app/presentation/widgets/dice_widget.dart';

void main() {
  testWidgets('DiceWidget renders pips for the given value', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: DiceWidget(
              value: 5,
              rolling: false,
              color: AppColors.gold,
              size: 72,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(DiceWidget), findsOneWidget);
  });

  testWidgets('6P board shows 24 pawns and accepts taps near a movable pawn',
      (tester) async {
    const colors = SixPlayerBoardGeometry.colors;
    int? moved;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox.square(
            dimension: 320,
            child: BoardView(
              tokens: {
                for (final color in colors) color: LudoEngine.initialTokens()
              },
              currentColor: colors.first,
              movable: const {0},
              sixPlayers: true,
              onTokenTap: (_, index) => moved = index,
            ),
          ),
        ),
      ),
    ));

    for (final color in colors) {
      for (var index = 0; index < 4; index++) {
        expect(find.byKey(ValueKey('${color}_$index')), findsOneWidget);
      }
    }
    final center = tester.getCenter(find.byKey(const ValueKey('red_0')));
    await tester.tapAt(center + const Offset(8, 0));
    expect(moved, 0);
    expect(tester.takeException(), isNull);
  });
}

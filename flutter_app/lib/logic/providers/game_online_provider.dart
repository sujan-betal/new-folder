import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/network/realtime_client.dart';
import '../../core/sound/haptics.dart';
import '../../core/sound/sound_manager.dart';
import '../../data/models/room_model.dart';
import '../../data/repositories/game_repository.dart';
import '../../game/ludo_engine.dart';
import 'auth_provider.dart';

class GameOnlineProvider extends ChangeNotifier {
  GameOnlineProvider(this._repository, this._auth, this._realtime);

  final GameRepository _repository;
  final AuthProvider _auth;
  final RealtimeClient _realtime;

  OnlineGameModel? game;
  bool busy = false;
  String? error;
  String? lastRollLabel;

  /// Board tokens. While a hop animation is in flight this holds the
  /// cell-by-cell intermediate position of the moving token(s); otherwise it
  /// mirrors `game.tokens`.
  Map<String, List<int>> displayTokens = {};

  BoardFx? boardFx;
  int _fxSeq = 0;
  Map<String, List<int>>? _prevTokens;

  Timer? _hopTimer;
  Timer? _fallsBackPoll;
  Timer? _rollClearTimer;
  final Map<String, int> _diceFaces = {};
  String? _rollingColor;
  String? _lastRollId;
  List<_Hop> _hops = [];
  int _socketUpdates = 0;
  bool _disposed = false;
  bool _polling = false;

  static const List<String> colorOrder = ['red', 'green', 'yellow', 'blue'];

  static const int _hopIntervalMs = 125;

  int get myUserId => _auth.user?.id ?? -1;

  Map<String, dynamic>? get myParticipant {
    for (final p in game?.participants ?? const []) {
      if ((p['user_id'] as num?)?.toInt() == myUserId && p['is_bot'] != true) {
        return p;
      }
    }
    return null;
  }

  String? get myColor => myParticipant?['color'] as String?;

  bool get isMyTurn =>
      game != null && game!.isActive && game!.currentTurn == myColor;

  bool get canRoll =>
      isMyTurn &&
      !busy &&
      game?.diceValue == null &&
      _hops.isEmpty &&
      _rollingColor == null;

  bool isRolling(String color) => _rollingColor == color;

  int diceFaceOf(String color) => _diceFaces[color] ?? 1;

  Future<void> load(int gameId) async {
    error = null;
    final socketUpdates = _socketUpdates;
    _realtime.connectGame(gameId, _handleState);
    try {
      final fresh = await _repository.get(gameId);
      if (!_disposed && socketUpdates == _socketUpdates) {
        _applyServerState(fresh);
      }
    } catch (e) {
      if (!_disposed && game == null) error = e.toString();
    }
    if (_disposed) return;
    if (!_finishedNotified) _startFallbackPolling(gameId);
    notifyListeners();
  }

  /// Safety net: if the socket silently fails, a slow poll keeps the game
  /// state converging so nobody gets stuck.
  void _startFallbackPolling(int gameId) {
    _fallsBackPoll?.cancel();
    _fallsBackPoll = Timer.periodic(const Duration(seconds: 6), (_) async {
      if (_realtime.isReady || _polling) return;
      final socketUpdates = _socketUpdates;
      _polling = true;
      try {
        final fresh = await _repository.get(gameId);
        if (!_disposed && socketUpdates == _socketUpdates) {
          _applyServerState(fresh);
        }
      } catch (_) {
        // The next poll or Socket.IO reconnect will try again.
      } finally {
        _polling = false;
      }
    });
  }

  void _handleState(Map<String, dynamic> message) {
    final data = message['game'];
    if (data is! Map) return;
    _socketUpdates += 1;
    final roll = message['roll'];
    _applyServerState(
      OnlineGameModel.fromJson(Map<String, dynamic>.from(data)),
      rollId: roll is Map ? roll['id'] as String? : null,
      rollColor: roll is Map ? roll['color'] as String? : null,
      rollValue: roll is Map ? (roll['value'] as num?)?.toInt() : null,
    );
  }

  void _applyServerState(OnlineGameModel fresh,
      {String? rollId, String? rollColor, int? rollValue}) {
    if (_finishedNotified) return;
    final old = game;
    final tilesChanged = old?.tokens.toString() != fresh.tokens.toString();
    game = fresh;
    error = null;

    if (rollId != null &&
        rollId != _lastRollId &&
        rollColor != null &&
        rollValue != null) {
      _lastRollId = rollId;
      _markRolling(rollColor, rollValue);
    } else if (fresh.diceValue case final value?) {
      _diceFaces[fresh.currentTurn] = value;
    }

    if (old == null) {
      displayTokens = _deepCopy(fresh.tokens);
    } else if (tilesChanged) {
      _animateMoves(displayTokens, fresh.tokens);
    }

    if (_hops.isEmpty) {
      _detectFx();
    }
    if (fresh.isActive &&
        fresh.diceValue == null &&
        fresh.currentTurn == myColor &&
        old?.currentTurn != myColor) {
      SoundManager.instance.turn();
    }
    notifyListeners();
    if (!fresh.isActive && _hops.isEmpty) _notifyFinishedOnce();
  }

  void _markRolling(String color, int value) {
    _rollingColor = color;
    _diceFaces[color] = value;
    lastRollLabel = '${_capitalize(color)} rolled $value';
    SoundManager.instance.diceRoll();
    Haptics.instance.medium();
    if (value == 6) {
      SoundManager.instance.six();
      Haptics.instance.success();
    }
    _rollClearTimer?.cancel();
    _rollClearTimer = Timer(const Duration(seconds: 1), () {
      _rollingColor = null;
      notifyListeners();
    });
  }

  // --------------------------------------------------------------------
  // Hop animation: a moved token glides over the intermediate cells, the
  // Ludo King signature motion, for BOTH local and remote players.
  // --------------------------------------------------------------------
  void _animateMoves(
      Map<String, List<int>> current, Map<String, List<int>> target) {
    _hopTimer?.cancel();
    _hops = [];

    final hops = <_Hop>[];
    for (final color in target.keys) {
      final before = current[color] ?? LudoEngine.initialTokens();
      final after = target[color]!;
      for (var i = 0; i < after.length && i < before.length; i++) {
        final b = before[i];
        final a = after[i];
        if (b == a) continue;
        if (b == LudoEngine.basePos) {
          // Popping out of base onto the start square.
          hops.add(_Hop(color, i, [0]));
        } else if (a > b && a - b <= 6) {
          hops.add(_Hop(color, i, List<int>.generate(a - b, (k) => b + 1 + k)));
        }
        // else: capture/return-to-base is not hop-animated; the flame fx at
        // the victim square sells the jump instantly (like Ludo King).
      }
    }

    if (hops.isEmpty) {
      displayTokens = _deepCopy(target);
      return;
    }

    _hops = hops;
    _hopTimer = Timer.periodic(
        const Duration(milliseconds: _hopIntervalMs), (_) => _tickHops());
    _tickHops(notify: false);
  }

  void _tickHops({bool notify = true}) {
    final latest = game!;
    if (_hops.isEmpty) return;
    if (_hops.every((hop) => hop.step == hop.path.length)) {
      _hopTimer?.cancel();
      _hops = [];
      displayTokens = _deepCopy(latest.tokens);
      _detectFx();
      notifyListeners();
      if (!latest.isActive) _notifyFinishedOnce();
      return;
    }
    final display = _deepCopy(displayTokens);
    var released = false;
    for (final hop in _hops) {
      if (hop.step == hop.path.length) continue;
      if (hop.step == 0) {
        released |= display[hop.color]![hop.tokenIndex] == LudoEngine.basePos;
        Haptics.instance.light();
      }
      display[hop.color]![hop.tokenIndex] = hop.path[hop.step++];
    }
    displayTokens = display;
    if (released) {
      SoundManager.instance.release();
    } else {
      SoundManager.instance.move();
    }
    if (notify) notifyListeners();
  }

  /// Detects kills / home entries by diffing the previous token snapshot.
  void _detectFx() {
    final g = game;
    if (g == null) return;
    final prev = _prevTokens;
    _prevTokens = {
      for (final e in g.tokens.entries) e.key: List<int>.of(e.value),
    };
    if (prev == null) return;

    final fire = <FxSpot>[];
    final sparkle = <FxSpot>[];
    prev.forEach((color, before) {
      final after = g.tokens[color];
      if (after == null) return;
      for (var i = 0; i < before.length && i < after.length; i++) {
        final was = before[i];
        final now = after[i];
        if (was >= 0 &&
            was <= LudoEngine.trackEnd &&
            now == LudoEngine.basePos) {
          fire.add(FxSpot(color: color, tokenIndex: i, pos: was));
        } else if (was != LudoEngine.homeDone && now == LudoEngine.homeDone) {
          sparkle.add(
              FxSpot(color: color, tokenIndex: i, pos: LudoEngine.homeDone));
        }
      }
    });

    if (fire.isNotEmpty) {
      boardFx = BoardFx(id: ++_fxSeq, kind: FxKind.flame, spots: fire);
      SoundManager.instance.capture();
      Haptics.instance.heavy();
    } else if (sparkle.isNotEmpty) {
      boardFx = BoardFx(id: ++_fxSeq, kind: FxKind.sparkle, spots: sparkle);
      SoundManager.instance.home();
      Haptics.instance.success();
    }
  }

  bool _finishedNotified = false;
  VoidCallback? onFinished;

  void _notifyFinishedOnce() {
    if (_finishedNotified) return;
    _finishedNotified = true;
    _fallsBackPoll?.cancel();
    _realtime.disconnect();
    if (game?.winnerId != null && game!.winnerId == myUserId) {
      SoundManager.instance.win();
    } else {
      SoundManager.instance.lose();
    }
    onFinished?.call();
  }

  Future<void> rollDice() async {
    if (!canRoll) {
      SoundManager.instance.invalid();
      Haptics.instance.error();
      return;
    }
    final gameId = game!.id;
    final socketUpdates = _socketUpdates;
    busy = true;
    error = null;
    notifyListeners();
    try {
      SoundManager.instance.diceThrow();
      final result = await _repository.roll(gameId);
      if (!_disposed && socketUpdates == _socketUpdates) {
        final fresh = await _repository.get(gameId);
        if (!_disposed && socketUpdates == _socketUpdates) {
          _applyServerState(
            fresh,
            rollId: result['roll_id'] as String?,
            rollColor: result['color'] as String?,
            rollValue: (result['rolled_value'] as num?)?.toInt(),
          );
        }
      }
    } catch (e) {
      error = e.toString();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> moveToken(int tokenIndex) async {
    final allowed = computeMovableForMe();
    if (game == null || busy || !allowed.contains(tokenIndex)) {
      SoundManager.instance.invalid();
      Haptics.instance.error();
      return;
    }
    final socketUpdates = _socketUpdates;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final fresh = await _repository.move(game!.id, tokenIndex);
      if (!_disposed && socketUpdates == _socketUpdates) {
        _applyServerState(fresh);
      }
    } catch (e) {
      error = e.toString();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Legal target indices for my color given the current server dice.
  Set<int> computeMovableForMe() {
    final g = game;
    final color = myColor;
    if (g == null ||
        color == null ||
        !isMyTurn ||
        g.diceValue == null ||
        _rollingColor != null ||
        _hops.isNotEmpty) {
      return {};
    }
    final tokens = g.tokens[color] ?? LudoEngine.initialTokens();
    final targets = LudoEngine.legalTargets(tokens, g.diceValue!);
    return {
      for (var i = 0; i < targets.length; i++)
        if (targets[i] != null) i,
    };
  }

  /// Convenience for UI: current movable set (recomputed from server state).
  Set<int> get movableForMe => computeMovableForMe();

  Map<String, dynamic>? participantOf(String color) {
    for (final p in game?.participants ?? const []) {
      if ((p['color'] ?? '') == color) return p;
    }
    return null;
  }

  String nameOf(String color) {
    final p = participantOf(color);
    if (p == null) return _capitalize(color);
    if (p['is_bot'] == true) return 'CPU';
    final username = (p['username'] ?? '').toString();
    if (username.isEmpty) return _capitalize(color);
    final id = (p['user_id'] as num?)?.toInt();
    return id == myUserId ? '$username (You)' : username;
  }

  String avatarOf(String color) {
    final p = participantOf(color);
    final avatar = p == null ? '' : (p['avatar'] ?? '').toString();
    return avatar.isEmpty ? '\u{1F3B2}' : avatar;
  }

  List<String> get activeColors {
    final colors = game?.tokens.keys.toList() ?? [];
    colors
        .sort((a, b) => colorOrder.indexOf(a).compareTo(colorOrder.indexOf(b)));
    return colors;
  }

  int tokensHomeOf(String color) =>
      LudoEngine.tokensHome(game?.tokens[color] ?? const []);

  Map<String, List<int>> _deepCopy(Map<String, List<int>> src) => {
        for (final e in src.entries) e.key: List<int>.of(e.value),
      };

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  @override
  void dispose() {
    _disposed = true;
    _hopTimer?.cancel();
    _fallsBackPoll?.cancel();
    _rollClearTimer?.cancel();
    _realtime.disconnect();
    super.dispose();
  }
}

class _Hop {
  _Hop(this.color, this.tokenIndex, this.path);

  final String color;
  final int tokenIndex;
  final List<int> path;
  int step = 0;
}

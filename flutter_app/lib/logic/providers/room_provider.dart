import 'package:flutter/foundation.dart';

import '../../core/network/realtime_client.dart';
import '../../data/models/room_model.dart';
import '../../data/repositories/room_repository.dart';

class RoomProvider extends ChangeNotifier {
  RoomProvider(this._repository, this._realtime);

  final RoomRepository _repository;
  final RealtimeClient _realtime;

  List<RoomModel> openRooms = [];
  RoomModel? room;
  bool loading = false;
  String? error;

  /// Fired when the host closes the room (everyone is kicked back).
  VoidCallback? onClosed;

  /// Fired for EVERY player the moment the game starts - the server pushes
  /// `game_started` to the whole room, so no one is stuck in the lobby.
  void Function(int gameId)? onGameStarted;

  Future<void> loadOpenRooms() async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      openRooms = await _repository.openRooms();
    } catch (e) {
      error = e.toString();
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> createRoom(
      {required String name, required int maxPlayers}) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      room = await _repository.create(name: name, maxPlayers: maxPlayers);
      _subscribe();
      return true;
    } catch (e) {
      error = e.toString();
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  Future<bool> join(String code) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      room = await _repository.join(code);
      _subscribe();
      return true;
    } catch (e) {
      error = e.toString();
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  /// Fetch + subscribe again (used when the waiting room re-attaches, e.g.
  /// after a deep-link join while the app was already running).
  Future<bool> attach(String code) async {
    loading = true;
    error = null;
    notifyListeners();
    try {
      room = await _repository.get(code);
      _subscribe();
      return true;
    } catch (e) {
      error = e.toString();
      return false;
    } finally {
      loading = false;
      notifyListeners();
    }
  }

  void _subscribe() {
    final code = room?.code;
    if (code == null) return;
    _realtime.connectRoom(code, _handleState);
  }

  void _handleState(Map<String, dynamic> message) {
    if (message['closed'] == true) {
      room = null;
      _realtime.disconnect();
      notifyListeners();
      onClosed?.call();
      return;
    }

    final data = message['room'];
    if (data is Map) {
      _applyRoom(RoomModel.fromJson(Map<String, dynamic>.from(data)));
    }
  }

  void _applyRoom(RoomModel fresh) {
    room = fresh;
    notifyListeners();
    final activeGameId = fresh.activeGameId;
    if (activeGameId != null) onGameStarted?.call(activeGameId);
  }

  Future<void> refresh() async {
    final current = room;
    if (current == null || _realtime.isReady) return;
    try {
      final fresh = await _repository.get(current.code);
      if (identical(room, current) && !_realtime.isReady) _applyRoom(fresh);
    } catch (_) {}
  }

  Future<void> toggleReady() async {
    if (room == null) return;
    try {
      room = await _repository.toggleReady(room!.code);
      notifyListeners();
    } catch (e) {
      error = e.toString();
      notifyListeners();
    }
  }

  Future<void> leave() async {
    _realtime.disconnect();
    if (room == null) return;
    try {
      await _repository.leave(room!.code);
    } finally {
      room = null;
      notifyListeners();
    }
  }

  /// Detach from the live room WITHOUT touching app-wide state - used when the
  /// waiting room screen is popped so the shared provider stays usable.
  void disconnect() {
    _realtime.disconnect();
  }

  @override
  void dispose() {
    _realtime.disconnect();
    super.dispose();
  }
}

import 'package:socket_io_client/socket_io_client.dart' as io;

import '../constants/api_endpoints.dart';
import 'token_storage.dart';

class RealtimeClient {
  RealtimeClient(this._storage);

  final TokenStorage _storage;
  io.Socket? _socket;
  bool _hasSnapshot = false;

  bool get isReady => _hasSnapshot && _socket?.connected == true;

  void connectRoom(String code, void Function(Map<String, dynamic>) onState) {
    _connect('room_state', {'room_code': code}, onState);
  }

  void connectGame(int id, void Function(Map<String, dynamic>) onState) {
    _connect('game_state', {'game_id': id}, onState);
  }

  void _connect(
    String event,
    Map<String, dynamic> subscription,
    void Function(Map<String, dynamic>) onState,
  ) {
    disconnect();
    final token = _storage.read();
    if (token == null || token.isEmpty) return;

    final socket = io.io(
      ApiEndpoints.baseUrl,
      io.OptionBuilder()
          .setTransports(['websocket'])
          .setPath('/api/v1/socket.io')
          .setAuth({'token': token, ...subscription})
          .enableForceNew()
          .disableAutoConnect()
          .enableReconnection()
          .build(),
    );
    _socket = socket;
    socket.on(event, (data) {
      if (_socket != socket || data is! Map) return;
      _hasSnapshot = true;
      onState(Map<String, dynamic>.from(data));
    });
    socket.onDisconnect((_) {
      if (_socket == socket) _hasSnapshot = false;
    });
    socket.connect();
  }

  void disconnect() {
    final socket = _socket;
    _socket = null;
    _hasSnapshot = false;
    socket?.dispose();
  }
}

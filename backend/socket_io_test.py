"""Socket.IO integration check using FastAPI's in-process WebSocket client."""

import json
from contextlib import contextmanager
from unittest.mock import patch

from sqlalchemy import update

from ws_test import TestClient, _register, app
from src.config.database import AsyncSessionLocal
from src.models.room_model import Room


PATH = "/api/v1/socket.io/?EIO=4&transport=websocket"
UPGRADE = {"upgrade": "websocket"}


def _auth(headers, **target):
    return {"token": headers["Authorization"].removeprefix("Bearer "), **target}


def _socket_event(packet, name):
    assert packet.startswith("42"), packet
    event, data = json.loads(packet[2:])
    assert event == name, packet
    return data


@contextmanager
def _subscribe(client, auth, event):
    with client.websocket_connect(PATH, headers=UPGRADE.copy()) as socket:
        assert socket.receive_text().startswith("0")
        socket.send_text("40" + json.dumps(auth))
        first = socket.receive_text()
        assert not first.startswith("44"), first
        second = socket.receive_text()
        connected, update = (first, second) if first.startswith("40") else (second, first)
        assert connected.startswith("40"), connected
        yield socket, _socket_event(update, event)


def _assert_rejected(client, auth, message):
    with client.websocket_connect(PATH, headers=UPGRADE.copy()) as socket:
        assert socket.receive_text().startswith("0")
        socket.send_text("40" + json.dumps(auth))
        rejected = socket.receive_text()
        assert rejected.startswith("44") and message in rejected, rejected


def _post(client, path, headers, payload=None):
    response = client.post(f"/api/v1/{path}", headers=headers, json=payload)
    body = response.json()
    assert body["success"], body
    return body["data"]


def _check_four_player_room(client, host, guests):
    rejected = client.post("/api/v1/rooms", headers=host, json={"max_players": 3})
    assert rejected.status_code == 422, rejected.text

    room = _post(client, "rooms", host, {"name": "Four players", "max_players": 4})
    code = room["code"]

    async def simulate_old_room():
        async with AsyncSessionLocal() as db:
            await db.execute(update(Room).where(Room.code == code).values(max_players=3))
            await db.commit()

    client.portal.call(simulate_old_room)
    payload = {"mode": "online", "room_code": code}
    for guest in guests[:2]:
        joined = _post(client, "rooms/join", guest, {"code": code})
        assert joined["max_players"] == 4, joined
        rejected = client.post("/api/v1/games/start", headers=host, json=payload)
        assert rejected.status_code == 400, rejected.text
        assert rejected.json()["message"] == "Need 4 players to start"

    _post(client, "rooms/join", guests[2], {"code": code})
    game = _post(client, "games/start", host, payload)
    assert len(game["state"]["participants"]) == 4
    duplicate = client.post("/api/v1/games/start", headers=host, json=payload)
    assert duplicate.status_code == 400, duplicate.text


def run():
    with TestClient(app) as client:
        host = _register(client, "socket_host")
        guest = _register(client, "socket_guest")
        outsider = _register(client, "socket_outsider")
        room = _post(client, "rooms", host, {"name": "Socket room", "max_players": 2})
        code = room["code"]

        _assert_rejected(client, {"token": "bad", "room_code": code}, "Unauthorized")
        _assert_rejected(client, _auth(outsider, room_code=code), "Not in room")
        with _subscribe(client, _auth(host, room_code=code.lower()), "room_state") as (
            lobby, snapshot
        ):
            assert len(snapshot["room"]["players"]) == 1
            _post(client, "rooms/join", guest, {"code": code})
            joined = _socket_event(lobby.receive_text(), "room_state")
            assert len(joined["room"]["players"]) == 2

            with _subscribe(client, _auth(guest, room_code=code), "room_state") as (
                guest_lobby, snapshot
            ):
                assert len(snapshot["room"]["players"]) == 2
                _post(client, f"rooms/{code}/ready", guest)
                for socket in (lobby, guest_lobby):
                    ready = _socket_event(socket.receive_text(), "room_state")
                    assert all(player["is_ready"] for player in ready["room"]["players"])
                game = _post(client, "games/start", host, {"mode": "online", "room_code": code})
                game_id = game["id"]
                for socket in (lobby, guest_lobby):
                    started = _socket_event(socket.receive_text(), "room_state")
                    assert started["game_started"]
                    assert started["room"]["active_game_id"] == game_id

        _assert_rejected(client, _auth(outsider, game_id=game_id), "Not in game")
        with _subscribe(client, _auth(guest, room_code=code), "room_state") as (_, snapshot):
            assert snapshot["game_started"] and snapshot["room"]["active_game_id"] == game_id

        with _subscribe(client, _auth(guest, game_id=game_id), "game_state") as (match, snapshot):
            assert snapshot["game"]["id"] == game_id
            first_color = snapshot["game"]["current_turn"]
            first, second = (host, guest) if first_color == "red" else (guest, host)
            with patch("src.services.game_service.ludo_engine.roll_dice", return_value=2):
                roll = _post(client, f"games/{game_id}/roll", first)
            update = _socket_event(match.receive_text(), "game_state")
            assert update["roll"] == {"id": roll["roll_id"], "color": first_color, "value": 2}
            assert update["game"]["dice_value"] is None

            second_color = update["game"]["current_turn"]
            with patch("src.services.game_service.ludo_engine.roll_dice", return_value=6):
                _post(client, f"games/{game_id}/roll", second)
            assert _socket_event(match.receive_text(), "game_state")["game"]["dice_value"] == 6
            _post(client, f"games/{game_id}/move", second, {"token_index": 0})
            moved = _socket_event(match.receive_text(), "game_state")
            assert moved["game"]["state"]["tokens"][second_color][0] == 0

        with _subscribe(client, _auth(guest, game_id=game_id), "game_state") as (_, snapshot):
            assert snapshot["game"]["state"]["tokens"][second_color][0] == 0

        fourth = _register(client, "socket_fourth")
        _check_four_player_room(client, host, [guest, outsider, fourth])

    print("Socket.IO and 2P/4P room checks passed")


if __name__ == "__main__":
    run()

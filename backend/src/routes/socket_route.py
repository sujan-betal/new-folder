from sqlalchemy import select
from socketio.exceptions import ConnectionRefusedError

from src.config.database import AsyncSessionLocal
from src.models.user_model import User
from src.services.game_service import get_game_by_id, serialize_game
from src.services.room_service import get_room_by_code, serialize_room
from src.utils.security import decode_token
from src.utils.ws_hub import socket_server, socket_topic_lock


@socket_server.event
async def connect(sid, environ, auth):
    token = auth.get("token") if isinstance(auth, dict) else None
    claims = decode_token(token) if isinstance(token, str) and token else None
    try:
        user_id = int(claims["sub"])
    except (TypeError, KeyError, ValueError):
        raise ConnectionRefusedError("Unauthorized") from None

    room_code = auth.get("room_code")
    game_id = auth.get("game_id")
    if isinstance(room_code, str) and 1 <= len(room_code) <= 16 and game_id is None:
        topic = f"room:{room_code.upper()}"
    elif room_code is None and type(game_id) is int and 0 < game_id <= 2**63 - 1:
        topic = f"game:{game_id}"
    else:
        raise ConnectionRefusedError("Select a room or game")

    async with AsyncSessionLocal() as db, socket_topic_lock(topic):
        active_user = await db.scalar(
            select(User.id).where(User.id == user_id, User.is_active.is_(True))
        )
        if active_user is None:
            raise ConnectionRefusedError("Unauthorized")

        if room_code is not None:
            result = await get_room_by_code(db, room_code)
            room = result.get("room")
            if room is None or not any(p.user_id == user_id for p in room.players):
                raise ConnectionRefusedError("Not in room")
            event = "room_state"
            data = serialize_room(room)
            snapshot = {
                "kind": "room",
                "room": data,
                "game_started": data["active_game_id"] is not None,
            }
        else:
            game = await get_game_by_id(db, game_id)
            if game is None or not any(
                p["user_id"] == user_id and not p.get("is_bot", False)
                for p in game.state.get("participants", [])
            ):
                raise ConnectionRefusedError("Not in game")
            event = "game_state"
            snapshot = {"kind": "game", "game": serialize_game(game)}

        await socket_server.enter_room(sid, topic)
        await socket_server.emit(event, snapshot, to=sid)

"""Publish room and game snapshots to Socket.IO and legacy WebSockets."""

from __future__ import annotations

import asyncio
import json
import logging
from typing import Any

import socketio

from src.config.settings import settings

logger = logging.getLogger("ws_hub")

socket_server = socketio.AsyncServer(
    async_mode="asgi", cors_allowed_origins=settings.CORS_ORIGINS
)
_socket_topic_locks = tuple(asyncio.Lock() for _ in range(32))


def socket_topic_lock(topic: str) -> asyncio.Lock:
    """Order the initial snapshot and subsequent Socket.IO updates together."""
    return _socket_topic_locks[hash(topic) % len(_socket_topic_locks)]


class _Topic:
    __slots__ = ("sockets", "retained", "lock")

    def __init__(self) -> None:
        self.sockets: set[Any] = set()
        self.retained: dict[str, Any] | None = None
        self.lock = asyncio.Lock()


_topics: dict[str, _Topic] = {}
_topics_lock = asyncio.Lock()


async def _get_topic(name: str) -> _Topic:
    async with _topics_lock:
        topic = _topics.get(name)
        if topic is None:
            topic = _Topic()
            _topics[name] = topic
        return topic


async def subscribe(name: str, websocket: Any) -> bool:
    """Attach a client to a topic, sending any retained payload immediately.

    Returns True when a retained payload was delivered (so the caller can skip
    building/sending its own redundant snapshot).
    """
    topic = await _get_topic(name)
    async with topic.lock:
        topic.sockets.add(websocket)
        retained = topic.retained
    if retained is not None:
        try:
            await websocket.send_text(json.dumps(retained))
        except Exception:  # noqa: BLE001 - client may race-disconnect
            return True
        return True
    return False


async def unsubscribe(name: str, websocket: Any) -> None:
    async with _topics_lock:
        topic = _topics.get(name)
    if topic is None:
        return
    async with topic.lock:
        topic.sockets.discard(websocket)
        if not topic.sockets:
            _topics.pop(name, None)


async def publish(name: str, payload: dict[str, Any]) -> None:
    """Fan out a snapshot to Socket.IO and older WebSocket clients."""
    async with socket_topic_lock(name):
        await socket_server.emit(f"{payload['kind']}_state", payload, to=name)

    topic = await _get_topic(name)
    async with topic.lock:
        topic.retained = payload
        targets = list(topic.sockets)

    text = json.dumps(payload)
    for ws in targets:
        try:
            await ws.send_text(text)
        except Exception:  # noqa: BLE001
            topic.sockets.discard(ws)

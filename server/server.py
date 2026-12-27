#!/usr/bin/env python3
"""Persistent Dreamcore multiplayer directory/state server.

The game client talks to this service through the companion bridge.  It is
deliberately transport-agnostic: one JSON object per TCP line, so a native
UE4SS bridge can be swapped in later without changing the server protocol.
"""

from __future__ import annotations

import argparse
import asyncio
import hashlib
import json
import os
import secrets
import sqlite3
import time
import uuid
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any


PROTOCOL_VERSION = 1
PING_INTERVAL = 5.0
SNAPSHOT_INTERVAL = 0.1
PLAYER_TIMEOUT = 15.0
CHAT_WINDOW = 5.0
CHAT_LIMIT = 8

STAGES: dict[str, dict[str, Any]] = {
    "hub": {"map": "/Game/Valen/Maps/MainMenuMap", "unlock_after": None},
    "dreampools": {
        "map": "/Game/Maps/Dreampools/Dreampools",
        "unlock_after": None,
    },
    "signal_core": {
        "map": "/Game/Maps/Dreampools/Dreampools",
        "unlock_after": None,
    },
}

BEACONS: dict[str, dict[str, Any]] = {
    # Coordinates are intentionally configuration, not baked into the protocol.
    # Adjust them after we identify the final beacon actors in each level.
    "signal_dreampools": {
        "stage": "dreampools",
        "x": 500.0,
        "y": -850.0,
        "z": 690.0,
        "radius": 180.0,
        "label": "Dreampools signal beacon",
    },
}


def now() -> float:
    return time.time()


def clean_text(value: Any, limit: int) -> str:
    text = str(value or "").replace("\r", " ").replace("\n", " ").strip()
    return text[:limit]


def token_hash(token: str) -> str:
    return hashlib.sha256(token.encode("utf-8")).hexdigest()


class Store:
    def __init__(self, path: Path) -> None:
        self.path = path
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.db = sqlite3.connect(path)
        self.db.row_factory = sqlite3.Row
        self.db.executescript(
            """
            CREATE TABLE IF NOT EXISTS players (
                player_id TEXT PRIMARY KEY,
                resume_hash TEXT UNIQUE NOT NULL,
                name TEXT NOT NULL,
                avatar_id TEXT NOT NULL,
                stage_id TEXT NOT NULL,
                x REAL NOT NULL DEFAULT 0,
                y REAL NOT NULL DEFAULT 0,
                z REAL NOT NULL DEFAULT 0,
                yaw REAL NOT NULL DEFAULT 0,
                anim_state TEXT NOT NULL DEFAULT 'idle',
                last_seen REAL NOT NULL,
                online INTEGER NOT NULL DEFAULT 0,
                banned INTEGER NOT NULL DEFAULT 0,
                muted INTEGER NOT NULL DEFAULT 0
            );
            CREATE TABLE IF NOT EXISTS objectives (
                beacon_id TEXT PRIMARY KEY,
                complete INTEGER NOT NULL DEFAULT 0,
                completed_by TEXT,
                completed_at REAL
            );
            """
        )
        for beacon_id in BEACONS:
            self.db.execute(
                "INSERT OR IGNORE INTO objectives(beacon_id) VALUES (?)", (beacon_id,)
            )
        self.db.commit()

    def player_by_resume(self, resume: str) -> sqlite3.Row | None:
        return self.db.execute(
            "SELECT * FROM players WHERE resume_hash = ?", (token_hash(resume),)
        ).fetchone()

    def player(self, player_id: str) -> sqlite3.Row | None:
        return self.db.execute(
            "SELECT * FROM players WHERE player_id = ?", (player_id,)
        ).fetchone()

    def create_player(self, name: str, avatar_id: str) -> tuple[str, str]:
        player_id = str(uuid.uuid4())
        resume = secrets.token_urlsafe(32)
        t = now()
        self.db.execute(
            """INSERT INTO players
               (player_id,resume_hash,name,avatar_id,stage_id,last_seen,online)
               VALUES (?,?,?,?,?,?,1)""",
            (player_id, token_hash(resume), name or "Explorer", avatar_id, "hub", t),
        )
        self.db.commit()
        return player_id, resume

    def update_player(self, player_id: str, **fields: Any) -> None:
        fields["last_seen"] = now()
        if not fields:
            return
        columns = ", ".join(f"{key} = ?" for key in fields)
        self.db.execute(
            f"UPDATE players SET {columns} WHERE player_id = ?",
            (*fields.values(), player_id),
        )
        self.db.commit()

    def objective_rows(self) -> list[sqlite3.Row]:
        return list(self.db.execute("SELECT * FROM objectives ORDER BY beacon_id"))

    def complete_objective(self, beacon_id: str, player_id: str) -> bool:
        cur = self.db.execute(
            "UPDATE objectives SET complete=1,completed_by=?,completed_at=? "
            "WHERE beacon_id=? AND complete=0",
            (player_id, now(), beacon_id),
        )
        self.db.commit()
        return cur.rowcount == 1

    def set_online(self, player_id: str, online: bool) -> None:
        self.update_player(player_id, online=1 if online else 0)

    def roster(self) -> list[dict[str, Any]]:
        rows = self.db.execute(
            "SELECT player_id,name,avatar_id,stage_id,online,last_seen FROM players "
            "WHERE banned=0 ORDER BY name COLLATE NOCASE"
        )
        return [dict(row) for row in rows]

    def objective_state(self) -> list[dict[str, Any]]:
        return [dict(row) for row in self.objective_rows()]


@dataclass
class Client:
    reader: asyncio.StreamReader
    writer: asyncio.StreamWriter
    player_id: str | None = None
    resume_token: str | None = None
    last_seen: float = field(default_factory=now)
    chat_times: list[float] = field(default_factory=list)

    async def send(self, payload: dict[str, Any]) -> bool:
        if self.writer.is_closing():
            return False
        payload.setdefault("protocol", PROTOCOL_VERSION)
        try:
            self.writer.write((json.dumps(payload, separators=(",", ":")) + "\n").encode())
            await self.writer.drain()
            return True
        except (ConnectionError, BrokenPipeError, asyncio.IncompleteReadError):
            return False

    async def close(self) -> None:
        if not self.writer.is_closing():
            self.writer.close()
            await self.writer.wait_closed()


class DreamcoreServer:
    def __init__(self, store: Store, admin_token: str | None) -> None:
        self.store = store
        self.admin_token = admin_token
        self.clients: dict[str, Client] = {}
        self.server: asyncio.AbstractServer | None = None

    async def run(self, host: str, port: int) -> None:
        self.server = await asyncio.start_server(self.handle, host, port)
        sockets = self.server.sockets or []
        addresses = ", ".join(str(sock.getsockname()) for sock in sockets)
        print(f"Dreamcore server listening on {addresses}")
        asyncio.create_task(self.maintenance())
        async with self.server:
            await self.server.serve_forever()

    async def handle(self, reader: asyncio.StreamReader, writer: asyncio.StreamWriter) -> None:
        client = Client(reader, writer)
        peer = writer.get_extra_info("peername")
        try:
            first = await asyncio.wait_for(reader.readline(), 15)
            if not first:
                return
            hello = json.loads(first)
            if hello.get("type") != "hello":
                await client.send({"type": "error", "code": "hello_required"})
                return
            if not await self.login(client, hello):
                return
            print(f"connected {client.player_id} from {peer}")
            await self.send_initial(client)
            while not reader.at_eof():
                line = await asyncio.wait_for(reader.readline(), PLAYER_TIMEOUT)
                if not line:
                    break
                client.last_seen = now()
                message = json.loads(line)
                await self.dispatch(client, message)
        except (asyncio.TimeoutError, ConnectionError, BrokenPipeError):
            pass
        except (json.JSONDecodeError, TypeError, ValueError) as exc:
            try:
                await client.send({"type": "error", "code": "bad_message", "detail": str(exc)})
            except Exception:
                pass
        finally:
            await self.disconnect(client)

    async def login(self, client: Client, hello: dict[str, Any]) -> bool:
        name = clean_text(hello.get("name"), 24) or "Explorer"
        avatar = clean_text(hello.get("avatar_id"), 48) or "dreamcore_default"
        resume = clean_text(hello.get("resume_token"), 256)
        row = self.store.player_by_resume(resume) if resume else None
        if row and row["banned"]:
            await client.send({"type": "error", "code": "banned"})
            return False
        if row:
            client.player_id = row["player_id"]
            client.resume_token = resume
            self.store.update_player(client.player_id, name=name, avatar_id=avatar, online=1)
        else:
            client.player_id, client.resume_token = self.store.create_player(name, avatar)
        assert client.player_id and client.resume_token
        old = self.clients.get(client.player_id)
        if old:
            await old.close()
        self.clients[client.player_id] = client
        self.store.set_online(client.player_id, True)
        return True

    async def send_initial(self, client: Client) -> None:
        assert client.player_id
        row = self.store.player(client.player_id)
        await client.send(
            {
                "type": "welcome",
                "player_id": client.player_id,
                "resume_token": client.resume_token,
                "name": row["name"],
                "avatar_id": row["avatar_id"],
                "stage_id": row["stage_id"],
                "stages": self.unlocked_stages(),
                "objectives": [],
            }
        )
        await self.send_roster(client)

    async def dispatch(self, client: Client, message: dict[str, Any]) -> None:
        if not client.player_id:
            return
        kind = message.get("type")
        if kind == "ping":
            await client.send({"type": "pong", "server_time": now()})
        elif kind == "state":
            await self.state(client, message)
        elif kind == "chat":
            await self.chat(client, message)
        elif kind == "stage_enter":
            await self.stage_enter(client, message)
        elif kind == "beacon_activate":
            await self.beacon_activate(client, message)
        elif kind == "roster":
            await self.send_roster(client)
        elif kind == "moderate":
            await self.moderate(client, message)
        else:
            await client.send({"type": "error", "code": "unknown_message", "message_type": kind})

    async def state(self, client: Client, message: dict[str, Any]) -> None:
        stage = clean_text(message.get("stage_id"), 64)
        if not stage:
            await client.send({"type": "error", "code": "unknown_stage", "stage_id": stage})
            return
        # Stages are an open social-space catalog. Unknown IDs are accepted so
        # the map catalog can grow without a server binary update.
        STAGES.setdefault(stage, {"map": stage, "unlock_after": None})
        row = self.store.player(client.player_id)
        fields: dict[str, Any] = {
            "stage_id": stage,
            "x": float(message.get("x", row["x"])),
            "y": float(message.get("y", row["y"])),
            "z": float(message.get("z", row["z"])),
            "yaw": float(message.get("yaw", row["yaw"])),
            "anim_state": clean_text(message.get("anim_state"), 32) or "idle",
        }
        self.store.update_player(client.player_id, **fields)
        # No objective or progression gate: stage movement is always allowed.

    async def stage_enter(self, client: Client, message: dict[str, Any]) -> None:
        await self.state(client, {**message, "type": "state"})
        await client.send({"type": "stage_changed", "stage_id": message.get("stage_id")})
        await self.broadcast_roster()

    async def chat(self, client: Client, message: dict[str, Any]) -> None:
        row = self.store.player(client.player_id)
        t = now()
        client.chat_times = [stamp for stamp in client.chat_times if t - stamp < CHAT_WINDOW]
        if row["muted"] or len(client.chat_times) >= CHAT_LIMIT:
            await client.send({"type": "error", "code": "chat_rate_limited"})
            return
        client.chat_times.append(t)
        text = clean_text(message.get("text"), 300)
        if not text:
            return
        packet = {
            "type": "chat",
            "player_id": client.player_id,
            "name": row["name"],
            "stage_id": row["stage_id"],
            "text": text,
            "server_time": t,
        }
        await self.broadcast(packet)

    async def beacon_activate(self, client: Client, message: dict[str, Any]) -> None:
        beacon_id = clean_text(message.get("beacon_id"), 64)
        beacon = BEACONS.get(beacon_id)
        row = self.store.player(client.player_id)
        if not beacon or row["stage_id"] != beacon["stage"]:
            await client.send({"type": "error", "code": "invalid_beacon"})
            return
        await self.complete_beacon(client, beacon_id)

    async def complete_beacon(self, client: Client, beacon_id: str) -> None:
        if not self.store.complete_objective(beacon_id, client.player_id):
            return
        packet = {
            "type": "objective",
            "beacon_id": beacon_id,
            "objectives": self.store.objective_state(),
            "unlocked_stages": self.unlocked_stages(),
            "completed_by": client.player_id,
        }
        await self.broadcast(packet)

    async def moderate(self, client: Client, message: dict[str, Any]) -> None:
        if not self.admin_token or message.get("admin_token") != self.admin_token:
            await client.send({"type": "error", "code": "admin_required"})
            return
        target = clean_text(message.get("player_id"), 64)
        action = clean_text(message.get("action"), 16)
        if action == "kick" and target in self.clients:
            await self.clients[target].send({"type": "error", "code": "kicked"})
            await self.clients[target].close()
        elif action in {"ban", "mute", "unmute"}:
            field_name = "banned" if action == "ban" else "muted"
            value = 0 if action == "unmute" else 1
            self.store.update_player(target, **{field_name: value})
            if action == "ban" and target in self.clients:
                await self.clients[target].close()
        else:
            await client.send({"type": "error", "code": "unknown_moderation_action"})

    async def send_roster(self, client: Client) -> bool:
        return await client.send({"type": "roster", "players": self.store.roster()})

    async def broadcast_roster(self) -> None:
        for player_id, client in list(self.clients.items()):
            if not await self.send_roster(client):
                self.clients.pop(player_id, None)
                self.store.set_online(player_id, False)

    async def broadcast(self, packet: dict[str, Any]) -> None:
        for player_id, client in list(self.clients.items()):
            if not await client.send(packet):
                self.clients.pop(player_id, None)
                self.store.set_online(player_id, False)

    async def broadcast_snapshots(self) -> None:
        rows = [dict(row) for row in self.store.db.execute(
            "SELECT player_id,name,avatar_id,stage_id,x,y,z,yaw,anim_state,last_seen "
            "FROM players WHERE online=1 AND banned=0"
        )]
        for client in list(self.clients.values()):
            own = self.store.player(client.player_id)
            visible = [row for row in rows if row["stage_id"] == own["stage_id"]]
            if not await client.send({"type": "snapshot", "stage_id": own["stage_id"], "players": visible}):
                self.clients.pop(client.player_id, None)
                self.store.set_online(client.player_id, False)

    async def maintenance(self) -> None:
        last_ping = 0.0
        while True:
            await asyncio.sleep(SNAPSHOT_INTERVAL)
            t = now()
            for player_id, client in list(self.clients.items()):
                if t - client.last_seen > PLAYER_TIMEOUT:
                    self.store.set_online(player_id, False)
                    await client.close()
                    self.clients.pop(player_id, None)
                elif t - getattr(client, "last_ping", 0.0) >= PING_INTERVAL:
                    if not await client.send({"type": "ping", "server_time": t}):
                        self.store.set_online(player_id, False)
                        self.clients.pop(player_id, None)
                        await client.close()
                        continue
                    client.last_ping = t
            await self.broadcast_snapshots()
            if t - last_ping >= PING_INTERVAL:
                await self.broadcast_roster()
                last_ping = t

    async def disconnect(self, client: Client) -> None:
        if client.player_id and self.clients.get(client.player_id) is client:
            self.clients.pop(client.player_id, None)
            self.store.set_online(client.player_id, False)
            await self.broadcast_roster()
        await client.close()

    def stage_unlocked(self, stage_id: str) -> bool:
        return stage_id in STAGES

    def unlocked_stages(self) -> list[str]:
        return [stage_id for stage_id in STAGES if self.stage_unlocked(stage_id)]

    def nearby_beacon(self, stage: str, x: float, y: float, z: float) -> str | None:
        for beacon_id, beacon in BEACONS.items():
            if beacon["stage"] != stage:
                continue
            distance_sq = sum(
                (value - target) ** 2
                for value, target in ((x, beacon["x"]), (y, beacon["y"]), (z, beacon["z"]))
            )
            if distance_sq <= beacon["radius"] ** 2:
                return beacon_id
        return None


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default=os.environ.get("DREAMCORE_SERVER_HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int, default=int(os.environ.get("DREAMCORE_SERVER_PORT", "8787")))
    parser.add_argument("--db", type=Path, default=Path("dreamcore-multiplayer.sqlite3"))
    parser.add_argument("--admin-token", default=os.environ.get("DREAMCORE_ADMIN_TOKEN"))
    args = parser.parse_args()
    try:
        asyncio.run(DreamcoreServer(Store(args.db), args.admin_token).run(args.host, args.port))
    except KeyboardInterrupt:
        print("server stopped")


if __name__ == "__main__":
    main()

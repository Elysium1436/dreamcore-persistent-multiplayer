#!/usr/bin/env python3
"""File-backed bridge between an UE4SS Lua mod and the persistent server.

The first bridge deliberately uses ordinary files so it is easy to inspect and
replace.  A native UE4SS C++ transport can use the same line protocol later.
"""

from __future__ import annotations

import argparse
import asyncio
import json
import os
import time
from pathlib import Path
from typing import Any


def clean(value: Any, limit: int = 512) -> str:
    return str(value or "").replace("\t", " ").replace("\r", " ").replace("\n", " ")[:limit]


class Bridge:
    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.directory = Path(args.directory)
        self.directory.mkdir(parents=True, exist_ok=True)
        self.outbox = self.directory / "outbox.tsv"
        self.inbox = self.directory / "inbox.tsv"
        self.token_path = self.directory / "resume.token"
        self.outbox.touch()
        self.inbox.touch()
        self.outbox_offset = 0
        self.writer: asyncio.StreamWriter | None = None
        self.connected = asyncio.Event()
        self.stop = asyncio.Event()

    def resume_token(self) -> str:
        if self.token_path.exists():
            return self.token_path.read_text(encoding="utf-8").strip()
        return ""

    def emit(self, *parts: Any) -> None:
        line = "\t".join(clean(part) for part in parts) + "\n"
        with self.inbox.open("a", encoding="utf-8", newline="") as handle:
            handle.write(line)

    async def connect_loop(self) -> None:
        while not self.stop.is_set():
            try:
                reader, writer = await asyncio.open_connection(self.args.host, self.args.port)
                self.writer = writer
                hello = {
                    "type": "hello",
                    "name": self.args.name,
                    "avatar_id": self.args.avatar,
                }
                token = self.resume_token()
                if token:
                    hello["resume_token"] = token
                await self.send_json(hello)
                self.connected.set()
                self.emit("connection", "connected", str(self.args.host), str(self.args.port))
                await self.read_loop(reader)
            except (ConnectionError, OSError, asyncio.IncompleteReadError) as exc:
                self.emit("connection", "disconnected", str(exc))
            finally:
                self.connected.clear()
                if self.writer:
                    self.writer.close()
                    try:
                        await self.writer.wait_closed()
                    except Exception:
                        pass
                self.writer = None
            await asyncio.sleep(self.args.reconnect_delay)

    async def read_loop(self, reader: asyncio.StreamReader) -> None:
        while not reader.at_eof() and not self.stop.is_set():
            line = await asyncio.wait_for(reader.readline(), 30)
            if not line:
                return
            packet = json.loads(line)
            await self.route(packet)

    async def route(self, packet: dict[str, Any]) -> None:
        kind = packet.get("type")
        if kind == "ping":
            await self.send_json({"type": "ping"})
        elif kind == "pong":
            self.emit("pong", packet.get("server_time", ""))
        elif kind == "welcome":
            token = clean(packet.get("resume_token", ""), 1024)
            if token:
                self.token_path.write_text(token, encoding="utf-8")
            self.emit(
                "welcome",
                packet.get("player_id", ""),
                token,
                packet.get("name", ""),
                packet.get("avatar_id", ""),
                packet.get("stage_id", "hub"),
                json.dumps(packet.get("stages", []), separators=(",", ":")),
            )
            for objective in packet.get("objectives", []):
                self.emit("objective", objective.get("beacon_id", ""), objective.get("complete", 0))
        elif kind == "snapshot":
            self.emit("snapshot", packet.get("stage_id", ""), len(packet.get("players", [])))
            for player in packet.get("players", []):
                self.emit(
                    "player",
                    player.get("player_id", ""),
                    player.get("name", ""),
                    player.get("avatar_id", "dreamcore_default"),
                    player.get("stage_id", ""),
                    player.get("x", 0),
                    player.get("y", 0),
                    player.get("z", 0),
                    player.get("yaw", 0),
                    player.get("anim_state", "idle"),
                )
        elif kind == "roster":
            self.emit("roster", len(packet.get("players", [])))
            for player in packet.get("players", []):
                self.emit(
                    "roster_player",
                    player.get("player_id", ""),
                    player.get("name", ""),
                    player.get("avatar_id", "dreamcore_default"),
                    player.get("stage_id", "hub"),
                    player.get("online", 0),
                )
        elif kind == "chat":
            self.emit("chat", packet.get("player_id", ""), packet.get("name", ""), packet.get("stage_id", ""), packet.get("text", ""))
        elif kind == "objective":
            self.emit("objective_update", packet.get("beacon_id", ""), json.dumps(packet.get("objectives", []), separators=(",", ":")), json.dumps(packet.get("unlocked_stages", []), separators=(",", ":")))
        elif kind == "stage_changed":
            self.emit("stage_changed", packet.get("stage_id", ""))
        elif kind == "error":
            self.emit("error", packet.get("code", ""), packet.get("detail", ""))

    async def send_json(self, packet: dict[str, Any]) -> None:
        if not self.writer or self.writer.is_closing():
            return
        self.writer.write((json.dumps(packet, separators=(",", ":")) + "\n").encode())
        await self.writer.drain()

    async def outbox_loop(self) -> None:
        while not self.stop.is_set():
            if self.writer and not self.writer.is_closing():
                try:
                    with self.outbox.open("r", encoding="utf-8") as handle:
                        handle.seek(self.outbox_offset)
                        chunk = handle.read()
                        self.outbox_offset = handle.tell()
                    for raw in chunk.splitlines():
                        await self.forward(raw.split("\t"))
                except (OSError, UnicodeError) as exc:
                    self.emit("error", "outbox", str(exc))
            await asyncio.sleep(0.05)

    async def forward(self, parts: list[str]) -> None:
        if not parts:
            return
        kind = parts[0]
        try:
            if kind == "state" and len(parts) >= 7:
                await self.send_json({"type": "state", "stage_id": parts[1], "x": float(parts[2]), "y": float(parts[3]), "z": float(parts[4]), "yaw": float(parts[5]), "anim_state": parts[6]})
            elif kind == "chat" and len(parts) >= 2:
                await self.send_json({"type": "chat", "text": "\t".join(parts[1:])})
            elif kind == "stage" and len(parts) >= 2:
                await self.send_json({"type": "stage_enter", "stage_id": parts[1]})
            elif kind == "beacon" and len(parts) >= 2:
                await self.send_json({"type": "beacon_activate", "beacon_id": parts[1]})
            elif kind == "roster":
                await self.send_json({"type": "roster"})
            elif kind == "ping":
                await self.send_json({"type": "ping"})
        except (ValueError, TypeError) as exc:
            self.emit("error", "outbox_message", str(exc))

    async def run(self) -> None:
        await asyncio.gather(self.connect_loop(), self.outbox_loop())


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", default=os.environ.get("DREAMCORE_SERVER_HOST", "127.0.0.1"))
    parser.add_argument("--port", type=int, default=int(os.environ.get("DREAMCORE_SERVER_PORT", "8787")))
    parser.add_argument("--directory", required=True)
    parser.add_argument("--name", default=os.environ.get("DREAMCORE_PLAYER_NAME", "Explorer"))
    parser.add_argument("--avatar", default=os.environ.get("DREAMCORE_AVATAR_ID", "dreamcore_default"))
    parser.add_argument("--reconnect-delay", type=float, default=2.0)
    args = parser.parse_args()
    try:
        asyncio.run(Bridge(args).run())
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()

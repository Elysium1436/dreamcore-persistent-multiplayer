"""Exercise presence, travel and global chat against the actual TCP server."""
import asyncio
import json
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "server"))
from server import DreamcoreServer, Store


class Peer:
    def __init__(self, reader, writer):
        self.reader, self.writer = reader, writer

    async def send(self, packet):
        self.writer.write((json.dumps(packet) + "\n").encode())
        await self.writer.drain()

    async def read(self, kind, predicate=lambda p: True):
        async def next_match():
            while True:
                data = await self.reader.readline()
                if not data:
                    raise AssertionError("connection closed")
                packet = json.loads(data)
                if packet.get("type") == kind and predicate(packet):
                    return packet
        return await asyncio.wait_for(next_match(), 3)

    async def close(self):
        self.writer.close()
        await self.writer.wait_closed()


class StageServerTests(unittest.IsolatedAsyncioTestCase):
    async def asyncSetUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = Path(self.tmp.name) / "server.sqlite3"
        self.store = Store(self.path)
        self.server = DreamcoreServer(self.store, None)
        self.listener = await asyncio.start_server(self.server.handle, "127.0.0.1", 0)
        self.port = self.listener.sockets[0].getsockname()[1]
        self.peers = []

    async def asyncTearDown(self):
        for peer in self.peers:
            await peer.close()
        await asyncio.sleep(0.05)
        self.listener.close()
        await self.listener.wait_closed()
        self.store.db.close()
        self.tmp.cleanup()

    async def connect(self, name, token=None):
        peer = Peer(*(await asyncio.open_connection("127.0.0.1", self.port)))
        self.peers.append(peer)
        hello = {"type": "hello", "name": name, "avatar_id": "dreamcore_default"}
        if token:
            hello["resume_token"] = token
        await peer.send(hello)
        return peer, await peer.read("welcome")

    async def test_chat_stage_filter_and_resume(self):
        alice, aw = await self.connect("Alice")
        bob, bw = await self.connect("Bob")
        for peer, stage in ((alice, "dreampools"), (bob, "other-stage")):
            await peer.send({"type": "stage_enter", "stage_id": stage})
            self.assertEqual(stage, (await peer.read("stage_changed"))["stage_id"])
        await self.server.broadcast_snapshots()
        first = await alice.read("snapshot")
        second = await bob.read("snapshot")
        self.assertEqual([aw["player_id"]], [p["player_id"] for p in first["players"]])
        self.assertEqual([bw["player_id"]], [p["player_id"] for p in second["players"]])
        await alice.send({"type": "chat", "text": "Across stages"})
        self.assertEqual("Across stages", (await bob.read("chat"))["text"])
        await bob.send({"type": "stage_enter", "stage_id": "dreampools"})
        await bob.read("stage_changed")
        await self.server.broadcast_snapshots()
        joined = await alice.read("snapshot")
        self.assertEqual({aw["player_id"], bw["player_id"]}, {p["player_id"] for p in joined["players"]})
        resumed, welcome = await self.connect("Alice", aw["resume_token"])
        self.assertEqual(aw["player_id"], welcome["player_id"])
        self.assertEqual("dreampools", welcome["stage_id"])
        await asyncio.sleep(0.05)
        self.assertEqual(1, self.store.player(aw["player_id"])["online"])
        await resumed.send({"type": "stage_enter", "stage_id": ""})
        self.assertEqual("unknown_stage", (await resumed.read("error"))["code"])
        self.assertEqual("dreampools", self.store.player(aw["player_id"])["stage_id"])

    async def test_restart_clears_stale_presence_without_deleting_progress_tables(self):
        _, welcome = await self.connect("Alice")
        self.store.db.execute("CREATE TABLE objectives (beacon_id TEXT PRIMARY KEY)")
        self.store.db.execute("INSERT INTO objectives VALUES ('legacy')")
        self.store.db.commit()
        reopened = Store(self.path)
        try:
            self.assertEqual(0, reopened.player(welcome["player_id"])["online"])
            self.assertEqual("legacy", reopened.db.execute("SELECT beacon_id FROM objectives").fetchone()[0])
        finally:
            reopened.db.close()

    async def test_avatar_choice_is_broadcast_and_survives_travel_and_resume(self):
        alice, aw = await self.connect("Alice")
        bob, _ = await self.connect("Bob")
        await alice.send({"type": "avatar_select", "avatar_id": "local_humanoid_1"})
        self.assertEqual("local_humanoid_1", (await alice.read("avatar_changed"))["avatar_id"])
        await alice.send({"type": "stage_enter", "stage_id": "dreampools"})
        await alice.read("stage_changed")
        await bob.send({"type": "stage_enter", "stage_id": "dreampools"})
        await bob.read("stage_changed")
        await self.server.broadcast_snapshots()
        snapshot = await bob.read("snapshot", lambda p: len(p["players"]) == 2)
        alice_state = next(p for p in snapshot["players"] if p["player_id"] == aw["player_id"])
        self.assertEqual("local_humanoid_1", alice_state["avatar_id"])
        resumed, welcome = await self.connect("Alice", aw["resume_token"])
        self.assertEqual("local_humanoid_1", welcome["avatar_id"])
        await resumed.send({"type": "avatar_select", "avatar_id": "../bad"})
        self.assertEqual("invalid_avatar", (await resumed.read("error"))["code"])
        self.assertEqual("local_humanoid_1", self.store.player(aw["player_id"])["avatar_id"])

    async def test_long_stage_ids_do_not_merge_and_confirmation_is_normalized(self):
        alice, aw = await self.connect("Alice")
        bob, bw = await self.connect("Bob")
        prefix = "/game/maps/" + "long_directory/" * 6
        first_stage, second_stage = prefix + "one", prefix + "two"
        await alice.send({"type": "stage_enter", "stage_id": "  " + first_stage + "  "})
        self.assertEqual(first_stage, (await alice.read("stage_changed"))["stage_id"])
        await bob.send({"type": "stage_enter", "stage_id": second_stage})
        await bob.read("stage_changed")
        await self.server.broadcast_snapshots()
        self.assertEqual([aw["player_id"]], [p["player_id"] for p in (await alice.read("snapshot"))["players"]])
        self.assertEqual([bw["player_id"]], [p["player_id"] for p in (await bob.read("snapshot"))["players"]])


if __name__ == "__main__":
    unittest.main()

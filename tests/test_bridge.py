import asyncio
import sys
import tempfile
import unittest
import subprocess
from argparse import Namespace
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "server"))
from bridge import Bridge


class BridgeTests(unittest.TestCase):
    def test_avatar_selection_round_trip(self):
        async def exercise(directory):
            bridge = Bridge(Namespace(directory=str(directory), identity_directory=None))
            sent = []
            async def capture(packet):
                sent.append(packet)
            bridge.send_json = capture
            await bridge.forward(["avatar", "local_humanoid_1"])
            self.assertEqual(sent, [{"type": "avatar_select", "avatar_id": "local_humanoid_1"}])
            await bridge.route({"type": "avatar_changed", "avatar_id": "local_humanoid_1"})
            self.assertEqual(bridge.inbox.read_text(), "avatar_changed\tlocal_humanoid_1\n")
        with tempfile.TemporaryDirectory() as temp:
            asyncio.run(exercise(Path(temp)))

    def test_old_outbox_commands_are_not_replayed_and_identity_is_stable(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            session = root / "session"
            session.mkdir()
            old = b"chat\told message\n"
            (session / "outbox.tsv").write_bytes(old)
            identity = root / "identity"
            args = Namespace(directory=str(session), identity_directory=str(identity))
            bridge = Bridge(args)
            self.assertEqual(bridge.outbox_offset, len(old))
            asyncio.run(bridge.route({"type": "welcome", "resume_token": "secret", "player_id": "123", "name": "Alice"}))
            self.assertEqual((identity / "resume.token").read_text(), "secret")
            self.assertNotIn("secret", (session / "inbox.tsv").read_text())
            new_session = root / "session2"
            other = Bridge(Namespace(directory=str(new_session), identity_directory=str(identity)))
            self.assertEqual(other.resume_token(), "secret")

    def test_incomplete_line_waits_for_newline(self):
        async def exercise(directory):
            bridge = Bridge(Namespace(directory=str(directory), identity_directory=None))
            class Writer:
                def is_closing(self):
                    return False
            bridge.writer = Writer()
            received = []
            async def forward(parts):
                received.append(parts)
            bridge.forward = forward
            task = asyncio.create_task(bridge.outbox_loop())
            with bridge.outbox.open("ab") as outbox:
                outbox.write(b"chat\tpartial")
            await asyncio.sleep(0.15)
            self.assertEqual(received, [])
            with bridge.outbox.open("ab") as outbox:
                outbox.write(b" message\n")
            await asyncio.sleep(0.15)
            self.assertEqual(received, [["chat", "partial message"]])
            bridge.stop.set()
            await task
        with tempfile.TemporaryDirectory() as temp:
            asyncio.run(exercise(Path(temp)))

    def test_game_process_exit_stops_monitor(self):
        async def exercise(directory):
            bridge = Bridge(Namespace(directory=str(directory), identity_directory=None))
            child = subprocess.Popen([sys.executable, "-c", "import time; time.sleep(0.5)"])
            try:
                await asyncio.wait_for(bridge.monitor_game(child.pid), timeout=5)
            finally:
                child.wait(timeout=5)
        with tempfile.TemporaryDirectory() as temp:
            asyncio.run(exercise(Path(temp)))


if __name__ == "__main__":
    unittest.main()

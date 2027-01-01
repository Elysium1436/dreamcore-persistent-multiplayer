import sys
import tempfile
import threading
import time
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "tools"))
from debug_client import send, status


class DebugClientTests(unittest.TestCase):
    def test_requires_explicit_test_session_and_valid_arguments(self):
        with tempfile.TemporaryDirectory() as tmp:
            session = Path(tmp)
            with self.assertRaisesRegex(ValueError, "not ready"):
                send(session, "travel", ["dreampools"], 0.01)
            (session / "debug-events.tsv").write_text("1\tready\talice\n", encoding="utf-8")
            with self.assertRaises(ValueError):
                send(session, "chat_send", ["hello\ntravel\tdreampools"], 0.01)
            self.assertFalse((session / "test-control.tsv").exists())

    def test_receives_acknowledgement_and_shows_latest_presence(self):
        with tempfile.TemporaryDirectory() as tmp:
            session = Path(tmp)
            events = session / "debug-events.tsv"
            events.write_text("1\tready\talice\n", encoding="utf-8")
            def game():
                control = session / "test-control.tsv"
                for _ in range(100):
                    if control.exists() and control.read_text(encoding="utf-8"):
                        with events.open("a", encoding="utf-8") as f:
                            f.write("2\tcommand\ttravel\n")
                        return
                    time.sleep(0.01)
            thread = threading.Thread(target=game)
            thread.start()
            self.assertTrue(send(session, "travel", ["dreampools"], 2))
            thread.join()
            self.assertEqual((session / "test-control.tsv").read_text(), "travel\tdreampools\n")
            (session / "inbox.tsv").write_text("chat\tprivate message\nsnapshot\tdreampools\t1\nplayer\tAlice\n", encoding="utf-8")
            report = status(session)
            self.assertIn("player\tAlice", report)
            self.assertNotIn("private message", report)


if __name__ == "__main__":
    unittest.main()

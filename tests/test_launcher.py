import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "server"))
from launcher_ui import validate


class LauncherValidationTests(unittest.TestCase):
    def test_join_values_and_missing_game(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            with self.assertRaisesRegex(ValueError, "Dreamcore was not found"):
                validate("Alice", "alice", "127.0.0.1", "8787", str(path))
            exe = path / "Dreamcore/Binaries/Win64/Dreamcore-Win64-Shipping.exe"
            exe.parent.mkdir(parents=True)
            exe.touch()
            self.assertEqual(validate("Alice", "alice", "127.0.0.1", "8787", str(path)), 8787)
            for port in ("0", "65536", "not-a-port"):
                with self.assertRaises(ValueError):
                    validate("Alice", "alice", "127.0.0.1", port, str(path))
            with self.assertRaises(ValueError):
                validate("Alice", "../outside", "127.0.0.1", "8787", str(path))


if __name__ == "__main__":
    unittest.main()

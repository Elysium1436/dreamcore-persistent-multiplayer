import json
import socket
import sys
import threading
import tempfile
import unittest
from types import SimpleNamespace
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "server"))
from launcher_ui import Launcher, invite_code, parse_endpoint, probe_server, validate


class LauncherValidationTests(unittest.TestCase):
    def test_connection_probe_identifies_server_and_never_sends_credentials(self):
        def serve(response):
            listener = socket.socket()
            listener.bind(("127.0.0.1", 0))
            listener.listen(1)
            port = listener.getsockname()[1]
            received = []
            def worker():
                with listener, listener.accept()[0] as client:
                    received.append(client.recv(1024))
                    client.sendall(response)
            thread = threading.Thread(target=worker)
            thread.start()
            result = probe_server("127.0.0.1", port)
            thread.join(timeout=3)
            self.assertFalse(thread.is_alive())
            return result, received
        result, sent = serve(b'{"type":"error","code":"hello_required"}\n')
        self.assertEqual(result, "reachable")
        self.assertEqual(json.loads(sent[0]), {"type": "probe"})
        self.assertEqual(serve(b'{"hello":"other service"}\n')[0], "wrong_service")
        self.assertEqual(serve(b'not json\n')[0], "wrong_service")

    def test_host_startup_status_reports_early_failure(self):
        messages = []
        ui = SimpleNamespace(status=SimpleNamespace(set=messages.append))
        Launcher.host_status(ui, SimpleNamespace(poll=lambda: 1))
        self.assertIn("stopped", messages[-1])
        Launcher.host_status(ui, SimpleNamespace(poll=lambda: None))
        self.assertIn("running", messages[-1])

    def test_invites_round_trip_ipv4_dns_and_ipv6(self):
        for host, port in (("192.168.1.5", 8787), ("example.org", 19000), ("2001:db8::1", 8787)):
            with self.subTest(host=host):
                code = invite_code(host, port)
                self.assertEqual(parse_endpoint(code, 1), (host, port))
        self.assertEqual(parse_endpoint("example.org:9000", 8787), ("example.org", 9000))
        self.assertEqual(parse_endpoint("2001:db8::1", 8787), ("2001:db8::1", 8787))
        self.assertEqual(parse_endpoint("[2001:db8::1]:9000", 8787), ("2001:db8::1", 9000))

    def test_rejects_malformed_and_unsafe_invites(self):
        for address in ("", "https://example.org:8787", "dreamcoremp://user@example.org:8787",
                        "dreamcoremp://example.org:8787/extra", "example.org:0", "example.org:65536",
                        'host" extra', "example.org\nother", "example.org:abc"):
            with self.subTest(address=address), self.assertRaises(ValueError):
                parse_endpoint(address, 8787)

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

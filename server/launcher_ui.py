"""Simple connection setup; chat and stage selection remain in the game."""
from __future__ import annotations

import json
import ipaddress
import os
import re
import socket
import subprocess
import sys
import threading
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, simpledialog, ttk
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
PROFILE = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "DreamcoreMP" / "launcher.json"
DEFAULT_GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Dreamcore"


def parse_endpoint(address: str, default_port: str | int) -> tuple[str, int]:
    """Accept a hostname, host:port, bracketed IPv6 or Dreamcore join code."""
    address = address.strip()
    if not address or any(c.isspace() or ord(c) < 32 for c in address):
        raise ValueError("Enter a valid server address or invite code.")
    try:
        bare_ip = ipaddress.ip_address(address)
    except ValueError:
        bare_ip = None
    if bare_ip:
        host, embedded_port = str(bare_ip), None
    else:
        url = address if "://" in address else "//" + address
        try:
            parsed = urlsplit(url)
            if parsed.scheme not in ("", "dreamcoremp") or parsed.username is not None or parsed.password is not None:
                raise ValueError
            if parsed.path or parsed.query or parsed.fragment or not parsed.hostname:
                raise ValueError
            host, embedded_port = parsed.hostname, parsed.port
        except ValueError:
            raise ValueError("Enter a valid server address or invite code.") from None
    try:
        ipaddress.ip_address(host)
    except ValueError:
        if len(host) > 253 or not re.fullmatch(r"[a-zA-Z0-9](?:[a-zA-Z0-9.-]*[a-zA-Z0-9])?", host):
            raise ValueError("Enter a valid server address or invite code.") from None
    try:
        number = embedded_port if embedded_port is not None else int(default_port)
    except (ValueError, TypeError):
        raise ValueError("Port must be a number between 1 and 65535.") from None
    if not 1 <= number <= 65535:
        raise ValueError("Port must be a number between 1 and 65535.")
    return host, number


def invite_code(host: str, port: str | int) -> str:
    host, number = parse_endpoint(host, port)
    if ":" in host:
        host = f"[{host}]"
    return f"dreamcoremp://{host}:{number}"


def local_address() -> str:
    """Suggest an IPv4 LAN address without contacting a web service."""
    try:
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
            sock.connect(("192.0.2.1", 9))  # Route selection only; no packet is sent.
            host = sock.getsockname()[0]
            return host if not ipaddress.ip_address(host).is_loopback else ""
    except OSError:
        return ""


def probe_server(host: str, port: int, timeout: float = 3.0) -> str:
    """Check the server protocol without creating a player or sending credentials."""
    try:
        with socket.create_connection((host, port), timeout=timeout) as connection:
            connection.settimeout(timeout)
            connection.sendall(b'{"type":"probe"}\n')
            with connection.makefile("rb") as stream:
                reply = stream.readline(4097)
        if len(reply) > 4096:
            return "wrong_service"
        try:
            response = json.loads(reply.decode("utf-8"))
        except (UnicodeError, ValueError):
            return "wrong_service"
        if isinstance(response, dict) and response.get("type") == "error" and response.get("code") == "hello_required":
            return "reachable"
        return "wrong_service"
    except OSError:
        return "unreachable"


def validate(name: str, instance: str, host: str, port: str, game: str) -> int:
    if not name.strip():
        raise ValueError("Enter a player name.")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _-]{0,63}", instance):
        raise ValueError("Profile must use letters, digits, spaces, underscores or hyphens.")
    _, number = parse_endpoint(host, port)
    exe = Path(game) / "Dreamcore/Binaries/Win64/Dreamcore-Win64-Shipping.exe"
    if not exe.is_file():
        raise ValueError("Dreamcore was not found in the selected game folder.")
    return number


def console_python() -> str:
    """Use the console interpreter when the GUI was started with pythonw."""
    executable = Path(sys.executable)
    if os.name == "nt" and executable.name.lower() == "pythonw.exe":
        console = executable.with_name("python.exe")
        if console.is_file():
            return str(console)
    return sys.executable


class Launcher:
    def __init__(self, root: tk.Tk):
        self.root = root
        root.title("Dreamcore Multiplayer")
        root.geometry("660x600")
        root.minsize(610, 560)
        root.configure(bg="#17282d")
        settings = {}
        try:
            settings = json.loads(PROFILE.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            pass
        defaults = {"name": "Explorer", "instance": "default", "host": "127.0.0.1", "port": "8787", "game": DEFAULT_GAME}
        self.fields = {key: tk.StringVar(value=str(settings.get(key, value))) for key, value in defaults.items()}
        self.status = tk.StringVar(value="Enter the host's address or start a server on this PC.")
        self.import_process = None
        top = tk.Frame(root, bg="#17282d", padx=26, pady=20)
        top.pack(fill="both", expand=True)
        tk.Label(top, text="DREAMCORE  /  MULTIPLAYER", fg="#e3f2f0", bg="#17282d", font=("Segoe UI", 17, "bold")).pack(anchor="w")
        tk.Label(top, text="Explore independently. Stay connected everywhere.", fg="#a9c8c7", bg="#17282d", font=("Segoe UI", 10)).pack(anchor="w", pady=(3, 18))
        form = tk.Frame(top, bg="#17282d")
        form.pack(fill="x")
        for index, (key, label) in enumerate((("name", "Player name"), ("instance", "Profile"), ("host", "Server address"), ("port", "Port"), ("game", "Dreamcore folder"))):
            tk.Label(form, text=label, fg="#cce1df", bg="#17282d", font=("Segoe UI", 10)).grid(row=index, column=0, sticky="w", pady=6)
            ttk.Entry(form, textvariable=self.fields[key]).grid(row=index, column=1, sticky="ew", padx=(16, 0), pady=6)
            if key == "game":
                ttk.Button(form, text="Browse", command=self.browse).grid(row=index, column=2, padx=(8, 0))
        form.columnconfigure(1, weight=1)
        tk.Label(top, text="Use the same profile name each time to keep your player identity.", fg="#a9c8c7", bg="#17282d", font=("Segoe UI", 9), wraplength=530, justify="left").pack(anchor="w", pady=(10, 12))
        buttons = tk.Frame(top, bg="#17282d")
        buttons.pack(fill="x")
        ttk.Button(buttons, text="Join server", command=self.join).pack(side="left")
        ttk.Button(buttons, text="Host server on this PC", command=self.host).pack(side="left", padx=(10, 0))
        ttk.Button(buttons, text="Copy invite code", command=self.copy_invite).pack(side="left", padx=(10, 0))
        ttk.Button(buttons, text="Test connection", command=self.test_connection).pack(side="left", padx=(10, 0))
        avatar_tools = tk.Frame(top, bg="#17282d")
        avatar_tools.pack(fill="x", pady=(12, 0))
        ttk.Button(avatar_tools, text="Import Nophenia avatar...", command=self.import_nophenia).pack(side="left")
        tk.Label(avatar_tools, text="Uses your own installed copy", fg="#a9c8c7", bg="#17282d",
                 font=("Segoe UI", 9)).pack(side="left", padx=(10, 0))
        tk.Label(top, textvariable=self.status, fg="#cce1df", bg="#17282d", font=("Segoe UI", 9), wraplength=530, justify="left").pack(anchor="w", pady=(16, 0))
        tk.Label(top, text="In game: F5 chat  ·  F4 stages  ·  F3 avatars", fg="#a9c8c7", bg="#17282d", font=("Segoe UI", 10, "bold")).pack(anchor="w", pady=(12, 0))

    def browse(self):
        folder = filedialog.askdirectory(title="Select your Dreamcore installation")
        if folder:
            self.fields["game"].set(folder)

    def values(self):
        return {key: value.get().strip() for key, value in self.fields.items()}

    def save(self, values):
        try:
            PROFILE.parent.mkdir(parents=True, exist_ok=True)
            PROFILE.write_text(json.dumps(values, indent=2), encoding="utf-8")
        except OSError as exc:
            self.status.set(f"Could not save launcher settings: {exc}")

    def join(self):
        values = self.values()
        try:
            host, port = parse_endpoint(values["host"], values["port"])
            validate(values["name"], values["instance"], host, str(port), values["game"])
            values["host"], values["port"] = host, str(port)
            self.fields["host"].set(host)
            self.fields["port"].set(str(port))
            self.save(values)
            args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ROOT / "Dreamcore-Multiplayer.ps1"), "-Mode", "Client", "-Name", values["name"], "-Instance", values["instance"], "-ServerAddress", values["host"], "-Port", str(port), "-GameDir", values["game"]]
            subprocess.Popen(args, cwd=ROOT, creationflags=subprocess.CREATE_NEW_CONSOLE if os.name == "nt" else 0)
            self.status.set("Launching Dreamcore. Open chat with F5 to see connection status.")
        except (ValueError, OSError) as exc:
            messagebox.showerror("Cannot launch", str(exc), parent=self.root)

    def test_connection(self):
        values = self.values()
        try:
            host, port = parse_endpoint(values["host"], values["port"])
        except ValueError as exc:
            messagebox.showerror("Cannot test connection", str(exc), parent=self.root)
            return
        self.status.set(f"Testing {host}:{port}…")

        def work():
            result = probe_server(host, port)
            messages = {
                "reachable": "Dreamcore server responded. You can join with this address.",
                "wrong_service": "Something answered, but it did not identify as the Dreamcore server.",
                "unreachable": "Could not reach the server. Check its address, port, and firewall.",
            }
            try:
                self.root.after(0, lambda: self.status.set(messages[result]))
            except (RuntimeError, tk.TclError):
                pass  # Launcher closed while the network request was running.

        threading.Thread(target=work, daemon=True).start()

    def copy_invite(self):
        values = self.values()
        suggested = values["host"]
        if suggested in ("", "127.0.0.1", "localhost", "::1"):
            suggested = local_address()
        address = simpledialog.askstring(
            "Invite friends",
            "Enter an address your friends can reach.\n\n"
            "A local address works only on the same network.\n"
            "Internet friends need your public address and TCP port.",
            initialvalue=suggested, parent=self.root,
        )
        if address is None:
            return
        try:
            code = invite_code(address, values["port"])
            self.root.clipboard_clear()
            self.root.clipboard_append(code)
            self.status.set("Invite code copied. Friends can paste it into Server address.")
        except (ValueError, tk.TclError) as exc:
            messagebox.showerror("Cannot copy invite", str(exc), parent=self.root)

    def import_nophenia(self):
        if self.import_process is not None and self.import_process.poll() is None:
            self.status.set("The Nophenia avatar import is already running.")
            return
        game = Path(r"C:\Program Files (x86)\Steam\steamapps\common\nophenia\nophenia.exe")
        if not game.is_file():
            selected = filedialog.askopenfilename(title="Select your installed nophenia.exe",
                                                  filetypes=[("Nophenia executable", "nophenia.exe")],
                                                  parent=self.root)
            if not selected:
                return
            game = Path(selected)
        try:
            log_path = PROFILE.parent / "nophenia-import.log"
            log_path.parent.mkdir(parents=True, exist_ok=True)
            args = [console_python(), str(ROOT / "tools/import_nophenia.py"), "--game", str(game)]
            environment = os.environ.copy()
            environment["PYTHONIOENCODING"] = "utf-8"
            with log_path.open("w", encoding="utf-8") as log:
                process = subprocess.Popen(args, cwd=ROOT, stdout=log, stderr=subprocess.STDOUT,
                                           env=environment,
                                           creationflags=subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0)
            self.import_process = process
            self.status.set("Importing the Nophenia avatar from your installed game...")
            self.root.after(1000, lambda: self.import_status(process, log_path))
        except OSError as exc:
            messagebox.showerror("Cannot import avatar", str(exc), parent=self.root)

    def import_status(self, process, log_path):
        result = process.poll()
        if result is None:
            self.root.after(1000, lambda: self.import_status(process, log_path))
        elif result == 0:
            self.status.set("Nophenia avatar imported. Restart Dreamcore, then press F3 to select it.")
        else:
            self.status.set(f"Avatar import failed. Details: {log_path}")

    def host(self):
        values = self.values()
        try:
            port = int(values["port"])
            if not 1 <= port <= 65535:
                raise ValueError
            self.save(values)
            args = [console_python(), str(ROOT / "server/server.py"), "--host", "0.0.0.0", "--port", str(port), "--db", str(ROOT / "server/dreamcore-multiplayer.sqlite3")]
            process = subprocess.Popen(args, cwd=ROOT, creationflags=subprocess.CREATE_NEW_CONSOLE if os.name == "nt" else 0)
            self.fields["host"].set("127.0.0.1")
            self.status.set("Starting server…")
            self.root.after(1000, lambda: self.host_status(process))
        except (ValueError, OSError) as exc:
            messagebox.showerror("Cannot start server", f"Check the port and try again. {exc}", parent=self.root)

    def host_status(self, process):
        if process.poll() is None:
            self.status.set("Server is running. Join using 127.0.0.1; friends need a reachable address and TCP port.")
        else:
            self.status.set("Server stopped while starting. Check whether the port is already in use.")


if __name__ == "__main__":
    Launcher(tk.Tk()).root.mainloop()

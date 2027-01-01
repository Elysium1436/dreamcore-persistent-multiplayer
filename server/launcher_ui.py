"""Simple connection setup; chat and stage selection remain in the game."""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import tkinter as tk
from pathlib import Path
from tkinter import filedialog, messagebox, ttk

ROOT = Path(__file__).resolve().parents[1]
PROFILE = Path(os.environ.get("LOCALAPPDATA", str(Path.home()))) / "DreamcoreMP" / "launcher.json"
DEFAULT_GAME = r"C:\Program Files (x86)\Steam\steamapps\common\Dreamcore"


def validate(name: str, instance: str, host: str, port: str, game: str) -> int:
    if not name.strip():
        raise ValueError("Enter a player name.")
    if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9 _-]{0,63}", instance):
        raise ValueError("Profile must use letters, digits, spaces, underscores or hyphens.")
    if not host.strip() or any(c in host for c in "\r\n\t\""):
        raise ValueError("Enter a valid server address.")
    try:
        number = int(port)
    except ValueError:
        raise ValueError("Port must be a number between 1 and 65535.") from None
    if not 1 <= number <= 65535:
        raise ValueError("Port must be a number between 1 and 65535.")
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
        root.geometry("610x525")
        root.minsize(560, 490)
        root.configure(bg="#17282d")
        settings = {}
        try:
            settings = json.loads(PROFILE.read_text(encoding="utf-8"))
        except (OSError, ValueError):
            pass
        defaults = {"name": "Explorer", "instance": "default", "host": "127.0.0.1", "port": "8787", "game": DEFAULT_GAME}
        self.fields = {key: tk.StringVar(value=str(settings.get(key, value))) for key, value in defaults.items()}
        self.status = tk.StringVar(value="Enter the host's address or start a server on this PC.")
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
            port = validate(values["name"], values["instance"], values["host"], values["port"], values["game"])
            self.save(values)
            args = ["powershell.exe", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File", str(ROOT / "Dreamcore-Multiplayer.ps1"), "-Mode", "Client", "-Name", values["name"], "-Instance", values["instance"], "-ServerAddress", values["host"], "-Port", str(port), "-GameDir", values["game"]]
            subprocess.Popen(args, cwd=ROOT, creationflags=subprocess.CREATE_NEW_CONSOLE if os.name == "nt" else 0)
            self.status.set("Launching Dreamcore. Open chat with F5 to see connection status.")
        except (ValueError, OSError) as exc:
            messagebox.showerror("Cannot launch", str(exc), parent=self.root)

    def host(self):
        values = self.values()
        try:
            port = int(values["port"])
            if not 1 <= port <= 65535:
                raise ValueError
            self.save(values)
            args = [console_python(), str(ROOT / "server/server.py"), "--host", "0.0.0.0", "--port", str(port), "--db", str(ROOT / "server/dreamcore-multiplayer.sqlite3")]
            subprocess.Popen(args, cwd=ROOT, creationflags=subprocess.CREATE_NEW_CONSOLE if os.name == "nt" else 0)
            self.fields["host"].set("127.0.0.1")
            self.status.set("Server window opened. Join using 127.0.0.1; friends need your reachable address and TCP port.")
        except (ValueError, OSError) as exc:
            messagebox.showerror("Cannot start server", f"Check the port and try again. {exc}", parent=self.root)


if __name__ == "__main__":
    Launcher(tk.Tk()).root.mainloop()

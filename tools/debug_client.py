#!/usr/bin/env python3
"""Operate one explicitly test-enabled game session without desktop input.

This tool never scans for a game or guesses which window to control. Pass the
session directory printed by Dreamcore-Multiplayer.ps1 -TestControl.
"""
from __future__ import annotations

import argparse
import sys
import time
from pathlib import Path

COMMANDS = {
    "travel": 1, "teleport": 4, "move": 3, "test_speed": 1,
    "chat_open": 0, "chat_close": 0, "chat_submit": 0, "chat_send": 1,
    "stage_open": 0, "stage_choose": 1, "inspect_movement": 0,
    "inspect_materials": 0, "test_material": 1, "inspect_skeleton": 0, "inspect_loaded_meshes": 0, "inspect_asset": 1, "inspect_class": 1,
    "test_mesh": 1, "test_clip": 1, "test_alignment": 4, "test_visual": 1, "test_scale": 1, "test_procedural": 1,
    "test_procedural_attach": 1, "trace_procedural": 1, "test_hidden_skeleton": 1, "test_humanoid": 1, "inspect_procedural_count": 0,
    "inspect_bones": 0, "inspect_bone_bounds": 0, "inspect_bone_pair": 2, "trace_bone": 2, "sample_movement": 0,
    "avatar_select": 1, "avatar_open": 0, "avatar_choose": 1, "trace_puppets": 1,
}


def tail(path: Path, limit: int = 131072) -> list[str]:
    try:
        with path.open("rb") as f:
            size = f.seek(0, 2)
            f.seek(max(0, size - limit))
            data = f.read()
        lines = data.decode("utf-8", errors="replace").splitlines()
        return lines[1:] if size > limit else lines
    except FileNotFoundError:
        return []


def send(session: Path, command: str, args: list[str], timeout: float = 5) -> bool:
    if command not in COMMANDS or len(args) != COMMANDS[command]:
        raise ValueError("Unknown command or incorrect number of arguments.")
    if any(not value or any(c in value for c in "\t\r\n") for value in args):
        raise ValueError("Arguments must be nonempty and contain no tabs or newlines.")
    events = session / "debug-events.tsv"
    if not events.is_file():
        raise ValueError("Session is not ready with test controls enabled.")
    with events.open("r", encoding="utf-8") as f:
        if "\tready\t" not in f.readline():
            raise ValueError("Session is not ready with test controls enabled.")
    offset = events.stat().st_size
    with (session / "test-control.tsv").open("ab") as f:
        f.write(("\t".join([command, *args]) + "\n").encode("utf-8"))
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        with events.open("rb") as f:
            f.seek(offset)
            for line in f:
                parts = line.decode("utf-8", errors="replace").rstrip("\r\n").split("\t")
                if len(parts) >= 3 and parts[1:3] == ["command", command]:
                    return True
        time.sleep(0.1)
    return False


def status(session: Path) -> str:
    incoming = tail(session / "inbox.tsv")
    outgoing = tail(session / "outbox.tsv")
    events = tail(session / "debug-events.tsv")
    snapshot = next((i for i in range(len(incoming) - 1, -1, -1)
                     if incoming[i].startswith("snapshot\t")), None)
    presence = [] if snapshot is None else [line for line in incoming[snapshot:]
                                             if line.startswith(("snapshot\t", "player\t"))]
    state = next((line for line in reversed(outgoing) if line.startswith("state\t")), "No local state yet")
    return "\n".join(["Local: " + state, "Presence:", *presence,
                      "Recent debug events:", *events[-20:]])


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("session", type=Path, help="exact test session directory")
    sub = parser.add_subparsers(dest="action", required=True)
    sub.add_parser("status")
    control = sub.add_parser("send")
    control.add_argument("command", choices=COMMANDS)
    control.add_argument("arguments", nargs="*")
    control.add_argument("--timeout", type=float, default=5)
    args = parser.parse_args()
    try:
        if args.action == "status":
            if not args.session.is_dir():
                raise ValueError("Session directory does not exist.")
            print(status(args.session))
        elif send(args.session, args.command, args.arguments, args.timeout):
            print("Game received command; asynchronous actions may still be in progress.")
        else:
            print("No acknowledgement before timeout; the queued command may still run later.", file=sys.stderr)
            return 1
    except (OSError, ValueError) as exc:
        print(str(exc), file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

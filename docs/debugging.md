# Multiplayer testing tools

The regular game launch does not enable these controls. For an isolated test,
start a local server and launch each client with a separate profile and the
`-TestControl` switch. The launcher prints an exact session directory for
each client. These controls can move a player and initiate stage travel, so
use them only on test sessions.

```powershell
powershell -ExecutionPolicy Bypass -File .\Dreamcore-Multiplayer.ps1 -Mode Client -Name Alice -Instance alice-test -TestControl
python tools\debug_client.py '<session-directory>' status
python tools\debug_client.py '<session-directory>' send travel dreampools --timeout 30
python tools\debug_client.py '<session-directory>' send move 0 1 120
```

To exercise the game's actual W and left-Shift bindings without changing the
foreground window, use the exact PID printed at launch. This sends targeted
window messages; it is an automated keyboard-event test, not manual play.

```powershell
powershell -File tools\hold_test_keys.ps1 -ProcessId <game-pid> -Sprint -DurationMs 1200
```

For a frame from another test client, add `-CaptureProcessId <observer-pid>`
and `-CapturePath <absolute-png-path>`. Capture uses the specified window and
fails instead of falling back to the desktop. Keys are released on exit.

Available commands and their arguments are shown by
`python tools\debug_client.py <session-directory> send --help`. `test_speed`
temporarily changes that test client's movement speed and is useful for
exercising the remote run animation; it does not test the game's sprint key.
Restart the test client to restore its normal state.

Each test client writes `debug-events.tsv` in its own session directory. It
records command acknowledgement, remote animation changes, and a limited
number of foot-height samples. `status` displays local state, recent same-stage
presence, and recent debug events without printing chat messages. A command
acknowledgement means the game read the command, not that asynchronous stage
travel completed. If acknowledgement times out, the command may still be
queued and run later; check the session before sending it again. Session
directories and their network logs are local runtime data and should not be
published.

`send trace_puppets 120` records a bounded sample of interpolated puppet
positions alongside their current network targets in `debug-events.tsv`.
Use this to compare update cadence and lag while the other client moves.
For asset investigation, `test_mesh` temporarily replaces remote meshes in
that test client, `test_clip` plays a clip only if its skeleton matches, and
`test_alignment` adjusts the test placement. `test_mesh restore` restores the
normal mesh and alignment. These commands do not register a playable avatar.

For a test-enabled client only, `DREAMCORE_TEST_AVATAR_DIR` overrides the local
Nophenia asset directory. Point it at a nonexistent test path before launching
to verify that an observer without the import sees the default avatar. Normal
launches ignore this variable.

To test the text already in the open chat field, use `send chat_submit`. This
exercises the same submit function as the Enter binding, without changing the
foreground window; it does not verify that a real Enter key press is detected.
`send chat_send <text>` sets the draft and submits it directly.

# Dreamcore Persistent Multiplayer

An experimental persistent social-multiplayer base for Dreamcore. It adds a server-backed identity, global chat, independent stage presence, and remote player puppets without redistributing Dreamcore or Nophenia assets.

## Install

1. Install Python 3.10+ and Git.
2. Download this repository.
3. From the repository folder, run:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

If Dreamcore is installed elsewhere:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -GameDir 'D:\SteamLibrary\steamapps\common\Dreamcore'
```

The installer downloads the pinned UE4SS release from its official repository, verifies its SHA-256 hash, installs the Lua mod, and creates the reversible `DreamcoreClient.exe` hardlink used for client launches. It does not commit or download game assets into this repository.

## Connect

On Windows, double-click `Start Multiplayer.cmd`. Enter your name, profile and server address, then choose **Join server**. To host on this computer, choose **Host server on this PC** first, then join using `127.0.0.1`. Friends need a reachable address and the configured TCP port; the host may need to configure their network and firewall.

For command-line use:

## Run a local server

In one PowerShell window:

```powershell
powershell -ExecutionPolicy Bypass -File .\Dreamcore-Multiplayer.ps1 -Mode Server
```

In another window:

```powershell
powershell -ExecutionPolicy Bypass -File .\Dreamcore-Multiplayer.ps1 -Mode Client -Name Alice -Instance alice
```

Start a second client with another `-Name` and `-Instance`. Your `-Instance` identifies your local profile: reuse it to retain your player identity. The default is `default` if you omit it. For a remote server, pass its address with `-ServerAddress` and allow TCP port 8787. Internet deployment should add TLS/authentication and firewall rules before public use.

Each launch creates a fresh session directory beneath the local profile. The resume token remains in the profile directory, so old commands and snapshots are not replayed on the next launch.

For controlled development and integration testing, see [debugging.md](docs/debugging.md).

## In-game commands

- `F5`: open or close global chat; type a message and press Enter to send.
- `F4`: open or close the stage picker; press a number to travel independently.
- `F3`: open or close the avatar picker; press a number to select a locally available slot.
- `F6`: enter `dreampools`
- `F7`: open the game's main menu (not a verified walkable hub)
- `mp_stage <stage>`: request a known stage ID
- `mp_chat <message>`: global text chat
- `mp_roster`: print the online roster

Players are visible only when their `stage_id` matches. Changing stages preserves the same player ID, name, and avatar ID. The only included model is `dreamcore_default`. Experimental locally installed compatible models can be registered as described in [avatars.md](docs/avatars.md); a future Nophenia slot requires a separate local conversion.

## Status

This is an experimental prototype. Two local clients exchanged messages in the in-game panel while in different stages, and the stage picker moved one client without disconnecting. All five listed gameplay worlds were observed loading, though their full playability is not yet verified. Controlled game-side movement input caused remote walk animations in both clients. A separate test raised one client's movement speed and confirmed the run state and moving run-animation bones on the other client; both tests returned to idle. The avatar picker and retained selection were tested with a second ID pointing to the same mannequin, not a different model. Manual keyboard movement and the game's sprint control, additional models, and internet hosting still need end-to-end verification.


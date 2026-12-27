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

## In-game commands

- `F5`: open or close global chat; type a message and press Enter to send.
- `F4`: open or close the stage picker; press a number to travel independently.
- `F6`: enter `dreampools`
- `F7`: open the game's main menu (not a verified walkable hub)
- `mp_stage <stage>`: request a known stage ID
- `mp_chat <message>`: global text chat
- `mp_roster`: print the online roster

Players are visible only when their `stage_id` matches. Changing stages preserves the same player ID, name, and avatar ID. The current model is `dreamcore_default`; a future Nophenia slot must load from the player's own local installation or a separately licensed package.

## Status

This is an experimental prototype. Two local clients have exchanged messages in the in-game panel while one was in Dreampools and the other in Eternal Suburbia, and the stage picker moved a client between those maps without disconnecting. The player list and stage filtering updated during that test. A remote proxy also appeared at the other client's server-synchronized position, using a test teleport. Normal walking, orientation and animation still need end-to-end verification; the other picker destinations are experimental.


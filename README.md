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

Start a second client with another `-Name` and `-Instance`. For a remote server, replace `127.0.0.1` with its address and allow TCP port 8787. Internet deployment should add TLS/authentication and firewall rules before public use.

## In-game commands

- `F6`: enter `dreampools`
- `F7`: return to the hub mapping
- `mp_stage <stage>`: request any stage ID
- `mp_chat <message>`: global text chat
- `mp_roster`: print the online roster

Players are visible only when their `stage_id` matches. Changing stages preserves the same player ID, name, and avatar ID. The current model is `dreamcore_default`; a future Nophenia slot must load from the player's own local installation or a separately licensed package.

## Status

The local two-client slice is verified: persistent IDs, reconnecting bridges, global cross-stage chat, stage-filtered snapshots, and local `M_Player_C` remote puppets. World-space nameplates/chat bubbles, more exact map catalog entries, and polished avatar swapping are the next development steps.


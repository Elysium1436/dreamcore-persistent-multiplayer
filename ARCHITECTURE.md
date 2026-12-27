# Architecture

- `server/server.py`: asyncio TCP server, SQLite persistence, identity/resume tokens, stages, roster, chat, timeouts, and moderation hooks.
- `server/bridge.py`: per-game-process reconnecting bridge. It translates JSON-lines server packets to a small TSV inbox/outbox that the UE4SS Lua layer can inspect safely.
- `mod/DreamcorePersistentMP/main.lua`: sends local transforms/animation state, filters stage-local snapshots and interpolates remote skeletal mesh proxies.
- `chat_ui.lua`, `stage_ui.lua`, `stage_map.lua`: in-game chat and player list, stage picker, and mappings from actual loaded world packages to stage IDs.
- `install.ps1`: fetches the official UE4SS build, verifies the pinned checksum, and installs only the loader/mod code into the user's own Dreamcore install.

The server is authoritative for identity and stage membership. A client receives remote snapshots only for its current stage; global chat is deliberately broadcast independent of stage. Avatar IDs are protocol data, not shipped model files.


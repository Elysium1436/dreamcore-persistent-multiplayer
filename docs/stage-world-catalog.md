# Stage catalog integration notes

`mod/DreamcorePersistentMP/stage_map.lua` maps top-level Unreal world packages to stable multiplayer stage IDs. The paths were checked against the installed Dreamcore IoStore directory index. All five listed gameplay worlds were observed loading during local two-client tests, but their complete playability and save behavior have not been verified. MainMenuMap is a menu, not a verified walkable social hub. Game updates can change these paths.

Client integration:

1. Copy `stage_map.lua` into the mod's `Scripts` directory during installation and load it beside the other Lua modules.
2. To request travel, use `catalog.for_id(id).path`; reject unknown IDs. Requesting travel alone must not change the stage sent to the server.
3. On the game thread after travel, inspect `UEHelpers.GetWorld():GetFullName()` and call `catalog.for_world(full_name)`. Only when it returns a recognized persistent world should the client update its stage ID, clear old puppets and emit the stage change. Continue sending global chat throughout travel.
4. Ignore `nil` results while loading or in unrecognized worlds. In particular, do not assign players to one of the many streamed sublevels.
5. Test each destination in the actual game, including world package identity and both clients' stage filtering, before presenting it as supported.

The catalog tests in `tests/test_stage_map.lua` can be run from the repo root with a Lua runtime: `lua tests/test_stage_map.lua`.

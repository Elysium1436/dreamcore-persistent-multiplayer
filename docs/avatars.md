# Avatar slots

Press F3 in a stage to open the avatar picker, then press a displayed number.
The server remembers the selected ID through travel and reconnects. The initial
built-in choice is the existing Dreamcore player model.

## Optional Nophenia character

1. Install Nophenia on the same PC, then open **Start Multiplayer.cmd**.
2. Choose **Import Nophenia avatar**. If Nophenia is in another Steam library,
   select its `nophenia.exe`. The importer downloads the pinned GDRE Tools
   release and, if needed, installs NumPy into a separate multiplayer cache.
3. Wait for the launcher to report success, restart Dreamcore and press F3.
   Select **Nophenia character (local import)**.

The importer uses your local game to prepare a textured character and its own
idle, walk and run clips. Game assets and generated data stay on your PC and
are not included in this repository. Each observer needs their own import;
without it, they see the Dreamcore default. This experimental renderer updates
the imported geometry at runtime. It has been tested with two local clients,
not a large crowd or a second physical PC; its visual quality and performance
may vary. Import errors are written to `%LOCALAPPDATA%\DreamcoreMP\nophenia-import.log`.

For command-line use, run `python tools\import_nophenia.py` from the repository.
Use `--game <path-to-nophenia.exe>` for a non-default installation. Close and
restart Dreamcore after importing so all clients load a consistent set of files.

## Other locally installed skeletal meshes

For experiments with a separately installed model, each player can create
`ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_slots.lua` inside the game's
`Dreamcore/Binaries/Win64` folder. For example:

```lua
return {
    my_avatar = {
        label = "My avatar",
        mesh = "/Game/MyInstalledMod/Characters/MyAvatar.MyAvatar",
    },
}
```

The example is a placeholder, not a supplied asset. The path must point to an
already installed, cooked Unreal skeletal mesh. A GLB, FBX or model from
another engine cannot be used directly as an Unreal asset. By default a slot
must use the exact same skeleton asset as the Dreamcore mannequin and plays
the mannequin's animations. A compatible mesh still needs in-game checks for
proportions, positioning, materials and animation.
Only the first five sorted slot IDs appear in the picker; `mp_avatars` lists
IDs and `mp_avatar <id>` selects a locally compatible slot from the console.
Restart the game after editing the file.

The server exchanges slot IDs, not files or asset paths. Every observer needs
the corresponding slot and model installed locally; otherwise the other
player appears as the default mannequin. An incompatible or missing mesh also
falls back to the mannequin. Never place copyrighted game assets in this
repository or distribute them without permission. The Nophenia import above is
local and does not transfer model files through the multiplayer server.

For a different skeleton, supply three installed `AnimSequence` assets using
that mesh's exact skeleton. All three are required. Optional scale and
alignment values let the model be positioned relative to the player; use
in-game testing to determine suitable values. Use in-place walking and running
clips so the animation does not move the mesh away from the network position.
These paths are examples only:

```lua
return {
    my_other_rig = {
        label = "My character",
        mesh = "/Game/MyInstalledMod/Characters/MyAvatar.MyAvatar",
        animations = {
            idle = "/Game/MyInstalledMod/Animations/Idle.Idle",
            walk = "/Game/MyInstalledMod/Animations/Walk.Walk",
            run = "/Game/MyInstalledMod/Animations/Run.Run",
        },
        scale = 1.0,
        alignment = {x = 0, y = 0, z = -85, yaw = -90},
    },
}
```

If a clip is missing or uses another skeleton, the selection is rejected
locally and observers fall back to the mannequin. A cross-skeleton test with a
temporary entity slot confirmed that this profile path can animate a remote
puppet; that experiment reused one clip and did not establish a natural
idle/walk/run set.

## Alternate Dreamcore entity investigation

Dreamcore also contains an entity character, but its running, head-look and
other character meshes use different skeleton assets. A local probe rendered
one mesh and played its matching animation; bone positions changed over time.
Its scale and origin did not match the player puppet, and the separate meshes
have not been combined into a reliable idle/walk/run profile. It is not yet a
selectable avatar. The game assets remain in the local installation.

# Avatar slots

Press F3 in a stage to open the avatar picker, then press a displayed number.
The server remembers the selected ID through travel and reconnects. Currently
the only included choice is the Dreamcore mannequin. The picker does not yet
provide a second character or a Nophenia model.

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
already installed, cooked Unreal skeletal mesh that uses the exact same
skeleton asset as the Dreamcore mannequin. A GLB, FBX or model from another
engine cannot be used directly as an Unreal asset. A compatible mesh still
needs in-game checks for proportions, positioning, materials and animation.
Only the first five sorted slot IDs appear in the picker; `mp_avatars` lists
IDs and `mp_avatar <id>` selects a locally compatible slot from the console.
Restart the game after editing the file.

The server exchanges slot IDs, not files or asset paths. Every observer needs
the corresponding slot and model installed locally; otherwise the other
player appears as the default mannequin. An incompatible or missing mesh also
falls back to the mannequin. Never place copyrighted game assets in this
repository or distribute them without permission. Nophenia's model would
need a separate, locally installed conversion and compatible rig; that
pipeline is not implemented.

## Alternate Dreamcore entity investigation

Dreamcore also contains an entity character, but its running, head-look and
other character meshes use different skeleton assets. A local probe rendered
one mesh and played its matching animation; bone positions changed over time.
Its scale and origin did not match the player puppet, and the separate meshes
have not been combined into a reliable idle/walk/run profile. It is not yet a
selectable avatar. The game assets remain in the local installation.

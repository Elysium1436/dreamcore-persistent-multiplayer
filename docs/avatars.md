# Avatar slots

Press F3 in a stage to open the avatar picker, then press a displayed number.
The server remembers the selected ID through travel and reconnects. The included choices are the Dreamcore mannequin and **Stylized Explorer**,
an experimental, faceless body generated at runtime. It uses the locally
installed Dreamcore rig, animations, and materials. It is an early prototype,
not a finished character model. A Nophenia model is not included.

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
repository or distribute them without permission. Nophenia's model would
need a separate, locally installed conversion and compatible rig; that
pipeline is not implemented.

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

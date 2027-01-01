local calls = {}
local assets = {}
LoadAsset = function(path)
    if not assets[path] then assets[path]={IsValid=function() return true end, path=path} end
    return assets[path]
end
local component={IsValid=function() return true end}
function component:PlayAnimation(asset, looping)
    table.insert(calls,{path=asset.path,looping=looping})
end
local factory=dofile('mod/DreamcorePersistentMP/avatar_animation.lua')
local anim=factory.create(component)
assert(anim.update('idle'))
assert(anim.update('idle'))
assert(#calls == 1 and calls[1].path:find('MM_Idle',1,true) and calls[1].looping)
assert(anim.update('walk'))
assert(#calls == 2 and calls[2].path:find('MM_Walk_InPlace',1,true))
assert(anim.update('run'))
assert(#calls == 3 and calls[3].path:find('MM_Run_Fwd',1,true))
assert(anim.update('unknown'))
assert(#calls == 4 and calls[4].path:find('MM_Idle',1,true))
print('avatar-animation tests passed')

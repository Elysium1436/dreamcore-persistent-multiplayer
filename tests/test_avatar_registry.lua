local meshClass = {IsValid=function() return true end, GetAddress=function() return 20 end}
local wrongClass = {IsValid=function() return true end, GetAddress=function() return 21 end}
local function object(address, skeleton, class)
    return {
        IsValid = function() return true end,
        GetAddress = function() return address end,
        GetSkeleton = function() return skeleton end,
        GetClass = function() return class or meshClass end,
    }
end
local expected, other = object(1), object(2)
local default, compatible, incompatible = object(3, expected), object(4, expected), object(5, other)
local wrongType = object(6, expected, wrongClass)
local function clip(skeleton, name)
    return {IsValid=function() return true end, Skeleton=skeleton,
            GetFullName=function() return 'AnimSequence /Game/Local/'..name end}
end
local otherClip, wrongClip = clip(other,'Motion'), clip(expected,'Wrong')
local fakeClip = {IsValid=function() return true end,Skeleton=other,GetFullName=function() return 'SkeletalMesh /Game/Local/Fake' end}
local sourceDofile = dofile
dofile = function(path)
    if path:match("avatar_slots.lua$") then
        return {
            test_compatible = {mesh="/Game/Local/Compatible.Compatible"},
            test_incompatible = {mesh="/Game/Local/Bad.Bad"},
            test_wrong_type = {mesh="/Game/Local/Animation.Animation"},
            test_profile = {mesh="/Game/Local/Bad.Bad", scale=0.5, alignment={x=1,y=2,z=3,yaw=4},
                animations={idle="/Game/Local/Motion",walk="/Game/Local/Motion",run="/Game/Local/Motion"}},
            test_bad_clip = {mesh="/Game/Local/Bad.Bad",
                animations={idle="/Game/Local/Motion",walk="/Game/Local/Wrong",run="/Game/Local/Motion"}},
            test_missing_clip = {mesh="/Game/Local/Bad.Bad", animations={idle="/Game/Local/Motion"}},
            test_wrong_clip_type = {mesh="/Game/Local/Bad.Bad",
                animations={idle="/Game/Local/Fake",walk="/Game/Local/Motion",run="/Game/Local/Motion"}},
            test_bad_scale = {mesh="/Game/Local/Compatible.Compatible",scale=0},
            test_bad_alignment = {mesh="/Game/Local/Compatible.Compatible",alignment={x=0,y=0,z=0,yaw=0/0}},
            invalid = {mesh="../../outside"},
        }
    end
    return sourceDofile(path)
end
LoadAsset = function(path)
    if path:find("Compatible.Compatible", 1, true) then return compatible end
    if path:find("Bad.Bad", 1, true) then return incompatible end
    if path:find("Animation.Animation", 1, true) then return wrongType end
    if path == "/Game/Local/Motion" then return otherClip end
    if path == "/Game/Local/Wrong" then return wrongClip end
    if path == "/Game/Local/Fake" then return fakeClip end
end
StaticFindObject = function() return {IsValid=function() return true end} end
local registry = sourceDofile("mod/DreamcorePersistentMP/avatar_registry.lua")
assert(registry.resolve("dreamcore_default", default) == default)
assert(registry.resolve("test_compatible", default) == compatible)
local asset, reason = registry.resolve("test_incompatible", default)
assert(asset == default and reason == "avatar skeleton is incompatible")
asset, reason = registry.resolve("test_wrong_type", default)
assert(asset == default and reason == "avatar skeleton is incompatible")
asset, reason = registry.resolve("invalid", default)
assert(asset == default and reason == "avatar slot not installed")
asset, reason = registry.resolve("unknown", default)
assert(asset == default and reason == "avatar slot not installed")
assert(not registry.available("unknown", default))
local profile
asset, reason, profile = registry.resolve("test_profile", default)
assert(asset == incompatible and reason == nil and profile.scale == 0.5)
assert(profile.alignment.z == 3 and profile.animations.walk == otherClip)
asset, reason = registry.resolve("test_bad_clip", default)
assert(asset == default and reason == "animation skeleton is incompatible")
asset, reason = registry.resolve("test_missing_clip", default)
assert(asset == default and reason == "animation profile is incomplete")
asset, reason = registry.resolve("test_wrong_clip_type", default)
assert(asset == default and reason == "animation skeleton is incompatible")
asset, reason = registry.resolve("test_bad_scale", default)
assert(asset == default and reason == "avatar scale is invalid")
asset, reason = registry.resolve("test_bad_alignment", default)
assert(asset == default and reason == "avatar alignment is invalid")
local existingDofile = dofile
local localInstalled = true
dofile = function(path)
    if path:match('local_avatar.lua$') then
        return {available=function() return localInstalled, 'local import missing' end}
    end
    return existingDofile(path)
end
local withLocal = sourceDofile('mod/DreamcorePersistentMP/avatar_registry.lua')
local localAsset, localReason, localProfile = withLocal.resolve('nophenia_nia', default)
assert(localAsset == default and localReason == nil and localProfile.localRenderer)
localInstalled = false
localAsset, localReason = withLocal.resolve('nophenia_nia', default)
assert(localAsset == default and localReason == 'local import missing')
local withoutLocal = sourceDofile('mod/DreamcorePersistentMP/avatar_registry.lua')
localAsset, localReason = withoutLocal.resolve('nophenia_nia', default)
assert(localAsset == default and localReason == 'avatar slot not installed')
print("avatar registry tests passed")

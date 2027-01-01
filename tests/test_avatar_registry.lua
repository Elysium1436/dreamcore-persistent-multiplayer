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
local sourceDofile = dofile
dofile = function(path)
    if path:match("avatar_slots.lua$") then
        return {
            test_compatible = {mesh="/Game/Local/Compatible.Compatible"},
            test_incompatible = {mesh="/Game/Local/Bad.Bad"},
            test_wrong_type = {mesh="/Game/Local/Animation.Animation"},
            invalid = {mesh="../../outside"},
        }
    end
    return sourceDofile(path)
end
LoadAsset = function(path)
    if path:find("Compatible.Compatible", 1, true) then return compatible end
    if path:find("Bad.Bad", 1, true) then return incompatible end
    if path:find("Animation.Animation", 1, true) then return wrongType end
end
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
print("avatar registry tests passed")

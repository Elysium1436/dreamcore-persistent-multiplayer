-- Locally installed, cooked meshes only. Network avatar IDs never become
-- asset paths: each receiving player opts in through their local slot file.
local M = {}
local slots = { dreamcore_default = { label = "Dreamcore player" } }
local localOk, localAvatar = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/local_avatar.lua")
if localOk and localAvatar.available() then
    slots.nophenia_nia = { label = "Nophenia character (local import)", localRenderer = true }
end
local ok, extras = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_slots.lua")
if ok and type(extras) == "table" then
    for id, entry in pairs(extras) do
        if type(id) == "string" and id:match("^[a-z0-9_][a-z0-9_-]*$") and #id <= 48
            and id ~= "dreamcore_default" and id ~= "nophenia_nia" and type(entry) == "table"
            and type(entry.mesh) == "string" and entry.mesh:match("^/Game/") then
            slots[id] = { mesh = entry.mesh, label = type(entry.label) == "string" and entry.label or id,
                animations = entry.animations, alignment = entry.alignment, scale = entry.scale }
        end
    end
end

local function valid(object) return object and object:IsValid() end

function M.ids()
    local result = {}
    for id in pairs(slots) do result[#result + 1] = id end
    table.sort(result)
    return result
end

function M.entries()
    local result = {}
    for _, id in ipairs(M.ids()) do
        result[#result + 1] = {id=id, label=slots[id].label}
    end
    return result
end

function M.resolve(id, fallback)
    if not valid(fallback) then return nil, "default mesh unavailable" end
    if id == "dreamcore_default" then return fallback end
    local slot = slots[id]
    if not slot then return fallback, "avatar slot not installed" end
    if slot.localRenderer then
        local available, reason = localAvatar.available()
        if not available then return fallback, reason end
        return fallback, nil, {localRenderer=true}
    end
    local loaded, asset = pcall(LoadAsset, slot.mesh)
    if not loaded or not valid(asset) then return fallback, "avatar mesh unavailable" end
    local checked, sameSkeleton, meshSkeleton = pcall(function()
        local expectedClass, actualClass = fallback:GetClass(), asset:GetClass()
        if not valid(expectedClass) or not valid(actualClass)
            or expectedClass:GetAddress() ~= actualClass:GetAddress() then return false, nil end
        local expected, actual = fallback:GetSkeleton(), asset:GetSkeleton()
        if not valid(expected) or not valid(actual) then return false, nil end
        return expected:GetAddress() == actual:GetAddress(), actual
    end)
    if not checked or not valid(meshSkeleton) then return fallback, "avatar skeleton is incompatible" end
    local profile = {}
    if slot.animations ~= nil then
        if type(slot.animations) ~= "table" then return fallback, "animation profile is incomplete" end
        profile.animations = {}
        for _, state in ipairs({"idle", "walk", "run"}) do
            local path = slot.animations[state]
            if type(path) ~= "string" or not path:match("^/Game/") then return fallback, "animation profile is incomplete" end
            local loadedClip, clip = pcall(LoadAsset, path)
            local matches, compatible = pcall(function()
                return loadedClip and valid(clip) and clip:GetFullName():match("^AnimSequence ")
                    and valid(clip.Skeleton) and clip.Skeleton:GetAddress() == meshSkeleton:GetAddress()
            end)
            if not matches or not compatible then return fallback, "animation skeleton is incompatible" end
            profile.animations[state] = clip
        end
    elseif not sameSkeleton then
        return fallback, "avatar skeleton is incompatible"
    end
    if slot.scale ~= nil then
        if type(slot.scale) ~= "number" or slot.scale ~= slot.scale or slot.scale < 0.1 or slot.scale > 3 then
            return fallback, "avatar scale is invalid"
        end
        profile.scale = slot.scale
    end
    if slot.alignment ~= nil then
        if type(slot.alignment) ~= "table" then return fallback, "avatar alignment is invalid" end
        profile.alignment = {}
        for _, key in ipairs({"x", "y", "z", "yaw"}) do
            local value = slot.alignment[key]
            if type(value) ~= "number" or value ~= value or math.abs(value) > 5000 then
                return fallback, "avatar alignment is invalid"
            end
            profile.alignment[key] = value
        end
    end
    return asset, nil, profile
end

function M.available(id, fallback)
    local mesh, reason = M.resolve(id, fallback)
    return mesh ~= nil and reason == nil, reason
end

return M

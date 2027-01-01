-- Locally installed, cooked meshes only. Network avatar IDs never become
-- asset paths: each receiving player opts in through their local slot file.
local M = {}
local slots = { dreamcore_default = { label = "Dreamcore mannequin" } }
local ok, extras = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_slots.lua")
if ok and type(extras) == "table" then
    for id, entry in pairs(extras) do
        if type(id) == "string" and id:match("^[a-z0-9_][a-z0-9_-]*$") and #id <= 48
            and id ~= "dreamcore_default" and type(entry) == "table"
            and type(entry.mesh) == "string" and entry.mesh:match("^/Game/") then
            slots[id] = { mesh = entry.mesh, label = type(entry.label) == "string" and entry.label or id }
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
    local loaded, asset = pcall(LoadAsset, slot.mesh)
    if not loaded or not valid(asset) then return fallback, "avatar mesh unavailable" end
    local checked, compatible = pcall(function()
        local expectedClass, actualClass = fallback:GetClass(), asset:GetClass()
        if not valid(expectedClass) or not valid(actualClass)
            or expectedClass:GetAddress() ~= actualClass:GetAddress() then return false end
        local expected, actual = fallback:GetSkeleton(), asset:GetSkeleton()
        return valid(expected) and valid(actual) and expected:GetAddress() == actual:GetAddress()
    end)
    if not checked or not compatible then return fallback, "avatar skeleton is incompatible" end
    return asset
end

function M.available(id, fallback)
    local mesh, reason = M.resolve(id, fallback)
    return mesh ~= nil and reason == nil, reason
end

return M

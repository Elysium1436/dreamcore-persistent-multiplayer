-- Package names are from this installation's IoStore directory index.
-- Presence must follow the *loaded world*, not a requested destination.
-- Dreampools and Eternal Suburbia are verified in-game; the other gameplay packages have not been load-tested.
local M = {}

M.stages = {
    { id = "hub", label = "Main menu", path = "/Game/Valen/Maps/MainMenuMap" },
    { id = "dreampools", label = "Dreampools", path = "/Game/Maps/Dreampools/Dreampools" },
    { id = "eternal_suburbia", label = "Eternal Suburbia", path = "/Game/Maps/Eternal_Suburbia/Eternal_Suburbia" },
    { id = "playrooms", label = "Playrooms", path = "/Game/Maps/Playrooms/Playrooms" },
    { id = "liminal_hotel", label = "Liminal Hotel", path = "/Game/Maps/LiminalHotel/LiminalHotel" },
    { id = "dead_mall", label = "Dead Mall", path = "/Game/Maps/Dead_Mall/Dead_Mall" },
}

local by_id, by_path = {}, {}
for _, stage in ipairs(M.stages) do
    by_id[stage.id] = stage
    by_path[stage.path:lower()] = stage
end

function M.for_id(id)
    if type(id) ~= "string" then return nil end
    return by_id[id:lower()]
end

-- Accept UE4SS world:GetFullName() ("World /Game/Path/Level.Level") or
-- a package path. Return nil for unknown, startup, transient or streaming
-- sublevel names, rather than assigning players to an unverified stage.
function M.for_world(world_name)
    if type(world_name) ~= "string" then return nil end
    local package = world_name:match("(/[Gg][Aa][Mm][Ee]/[^%.%s:]+)")
    if not package then return nil end
    return by_path[package:lower()]
end

return M

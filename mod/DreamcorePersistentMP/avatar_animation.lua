-- Plays the game's own Manny sequences on a remote skeletal mesh. No assets
-- are distributed with this mod. All calls must happen on the game thread.
local M = {}
local root = "/Game/Maniqui/Characters/Mannequins/Animations/Manny/"
local paths = {
    idle = root .. "MM_Idle.MM_Idle",
    walk = root .. "MM_Walk_InPlace.MM_Walk_InPlace",
    run = root .. "MM_Run_Fwd.MM_Run_Fwd",
}
local clips = {}

local function valid(object)
    return object and object:IsValid()
end

local function resolve(state)
    local path = paths[state] or paths.idle
    if valid(clips[path]) then return clips[path] end
    local ok, asset = pcall(LoadAsset, path)
    if ok and valid(asset) then
        clips[path] = asset
        return asset
    end
    return nil
end

-- The caller owns the component. Do not use this with meshes whose skeleton
-- is not compatible with Dreamcore's Manny skeleton.
function M.create(component, customClips)
    local current = nil
    local controller = {}
    function controller.update(state)
        if not valid(component) then return false, "invalid component" end
        if state ~= "walk" and state ~= "run" then state = "idle" end
        if state == current then return true end
        local clip = customClips and customClips[state] or resolve(state)
        if not clip then return false, "animation asset unavailable: " .. state end
        local ok, err = pcall(function()
            component:PlayAnimation(clip, true)
        end)
        if not ok then return false, tostring(err) end
        current = state
        return true
    end
    return controller
end

return M

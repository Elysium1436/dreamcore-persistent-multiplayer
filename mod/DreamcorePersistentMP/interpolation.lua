-- Time-based interpolation, independent of the game-thread tick frequency.
local M = {}
function M.alpha(elapsed)
    local dt = math.max(0, math.min(tonumber(elapsed) or 0, 0.25))
    return 1 - math.exp(-12 * dt)
end

function M.position(current, target, alpha)
    local dx, dy, dz = target.x-current.x, target.y-current.y, target.z-current.z
    if dx*dx + dy*dy + dz*dz > 1000*1000 then
        return {x=target.x, y=target.y, z=target.z}
    end
    return {x=current.x+dx*alpha, y=current.y+dy*alpha, z=current.z+dz*alpha}
end

function M.yaw(current, target, alpha)
    local delta = (target-current+180) % 360 - 180
    return current + delta*alpha
end
return M

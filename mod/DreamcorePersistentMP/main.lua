print("[DreamcorePersistentMP] loading\n")

local UEHelpers = require("UEHelpers")
local bridgeDir = os.getenv("DREAMCORE_BRIDGE_DIR") or "C:\\Users\\Public\\DreamcoreMP"
local outboxPath = bridgeDir .. "\\outbox.tsv"
local inboxPath = bridgeDir .. "\\inbox.tsv"
local desiredStage = os.getenv("DREAMCORE_STAGE") or "dreampools"
local currentStage = desiredStage
local instance = os.getenv("DREAMCORE_INSTANCE") or "default"
local playerId = nil
local inboxOffset = 0
local remotePlayers = {}
local snapshotSeen = {}
local snapshotExpected = 0
local lastLocation = nil
local lastStatus = 0
local visualTestMode = os.getenv("DREAMCORE_VISUAL_TEST") == "1"

local stageMaps = {
    hub = "/Game/Valen/Maps/MainMenuMap",
    dreampools = "/Game/Maps/Dreampools/Dreampools",
    signal_core = "/Game/Maps/Dreampools/Dreampools",
}

local function safe(value)
    return tostring(value or ""):gsub("[\t\r\n]", " ")
end

local function appendLine(...)
    local file = io.open(outboxPath, "a")
    if not file then
        return false
    end
    local values = {...}
    for i, value in ipairs(values) do
        values[i] = safe(value)
    end
    file:write(table.concat(values, "\t"), "\n")
    file:close()
    return true
end

local function split(line)
    local parts = {}
    for value in (line .. "\t"):gmatch("(.-)\t") do
        table.insert(parts, value)
    end
    return parts
end

local function status(message)
    print("[DreamcorePersistentMP] " .. message .. "\n")
    local engine = UEHelpers.GetEngine()
    if engine and engine:IsValid() then
        pcall(function()
            engine:AddOnScreenDebugMessage(42001, 2.0, {R = 0.75, G = 0.9, B = 1.0, A = 1.0}, message)
        end)
    end
end

local function world()
    return UEHelpers.GetWorld()
end

local function localPawn()
    local pawn = UEHelpers.GetPlayer()
    if pawn and pawn:IsValid() then
        return pawn
    end
    return nil
end

local function openStage(stage)
    currentStage = stage
    for id, record in pairs(remotePlayers) do
        if record.actor and record.actor:IsValid() then
            pcall(function() record.actor:K2_DestroyActor() end)
        end
        remotePlayers[id] = nil
    end
    appendLine("stage", stage)
    local map = stageMaps[stage]
    if not map then
        status("Stage " .. stage .. " has no local map mapping yet")
        return
    end
    ExecuteInGameThread(function()
        local kismet = UEHelpers.GetKismetSystemLibrary()
        local currentWorld = world()
        if kismet and kismet:IsValid() and currentWorld and currentWorld:IsValid() then
            kismet:ExecuteConsoleCommand(currentWorld, "open " .. map, nil)
        end
    end)
    status("Entering stage " .. stage)
end

local function findPawnClass()
    local players = FindAllOf("M_Player_C") or {}
    for _, player in ipairs(players) do
        if player and player:IsValid() then
            return player:GetClass()
        end
    end
    return nil
end

local function setPuppetTransform(puppet, x, y, z, yaw)
    local location = {X = x, Y = y, Z = z}
    local rotation = {Pitch = 0, Yaw = yaw, Roll = 0}
    local hit = {}
    local ok, moved = pcall(function()
        puppet:K2_SetActorLocationAndRotation(location, rotation, false, hit, false)
    end)
    if not ok or moved == false then
        pcall(function() puppet:K2_SetActorLocation(location, false, hit, false) end)
    end
end

local function findVisualProxyClass()
    local proxyClass = nil
    pcall(function()
        proxyClass = FindObject("/Script/Engine.SkeletalMeshActor", "SkeletalMeshActor")
    end)
    if not proxyClass or not proxyClass:IsValid() then
        pcall(function() proxyClass = FindObject(nil, "SkeletalMeshActor") end)
    end
    if proxyClass and proxyClass:IsValid() then
        return proxyClass
    end
    return findPawnClass()
end

local function configureSkeletalProxy(proxy)
    local sourcePawn = localPawn()
    local sourceMesh = sourcePawn and (sourcePawn.CharacterMesh0 or sourcePawn.Mesh)
    local asset = nil
    if sourceMesh and sourceMesh:IsValid() then
        pcall(function() asset = sourceMesh:GetSkeletalMeshAsset() end)
    end
    local ownerAddress = proxy:GetAddress()
    local components = FindAllOf("SkeletalMeshComponent") or {}
    for _, component in ipairs(components) do
        if component and component:IsValid() then
            local outer = component:GetOuter()
            if outer and outer:IsValid() and outer:GetAddress() == ownerAddress then
                if asset and asset:IsValid() then
                    pcall(function() component:SetSkeletalMesh(asset, true) end)
                    pcall(function() component:SetSkeletalMesh(asset) end)
                end
                pcall(function() component:RegisterComponent() end)
                pcall(function() component:Activate(true) end)
                pcall(function() component:SetComponentTickEnabled(true) end)
                pcall(function() component:SetVisibility(true, true) end)
                pcall(function() component:SetHiddenInGame(false) end)
                pcall(function() component:SetOwnerNoSee(false) end)
                pcall(function() component:SetOnlyOwnerSee(false) end)
                pcall(function() component:MarkRenderStateDirty() end)
                pcall(function() component:RecreateRenderState_Concurrent() end)
            end
        end
    end
end

local function forcePuppetComponentsVisible(puppet)
    local ownerAddress = puppet:GetAddress()
    for _, componentClass in ipairs({"SkeletalMeshComponent", "StaticMeshComponent"}) do
        local components = FindAllOf(componentClass) or {}
        for _, component in ipairs(components) do
            if component and component:IsValid() then
                local outer = component:GetOuter()
                if outer and outer:IsValid() and outer:GetAddress() == ownerAddress then
                    pcall(function() component:SetVisibility(true, true) end)
                    pcall(function() component:SetHiddenInGame(false) end)
                    pcall(function() component:SetOwnerNoSee(false) end)
                    pcall(function() component:SetOnlyOwnerSee(false) end)
                    pcall(function()
                        local sourcePawn = localPawn()
                        local sourceMesh = sourcePawn and (sourcePawn.CharacterMesh0 or sourcePawn.Mesh)
                        local asset = sourceMesh and sourceMesh:GetSkeletalMeshAsset()
                        if asset and asset:IsValid() then
                            component:SetSkeletalMesh(asset, true)
                            component:SetVisibility(true, true)
                        end
                    end)
                end
            end
        end
    end
end

local function ensurePuppet(id, player)
    local existing = remotePlayers[id]
    if existing and existing.actor and existing.actor:IsValid() then
        return existing
    end
    local class = findVisualProxyClass()
    local currentWorld = world()
    if not class or not currentWorld or not currentWorld:IsValid() then
        return nil
    end
    local spawnLocation = {X = player.x or 0, Y = player.y or 0, Z = player.z or 0}
    local spawnRotation = {Pitch = 0, Yaw = player.yaw or 0, Roll = 0}
    local puppet = currentWorld:SpawnActor(class, spawnLocation, spawnRotation)
    if not puppet or not puppet:IsValid() then
        return nil
    end
    pcall(function() puppet:SetActorHiddenInGame(false) end)
    pcall(function() puppet:SetActorEnableCollision(false) end)
    pcall(function() puppet:SetActorTickEnabled(true) end)
    pcall(function() puppet:DispatchBeginPlay() end)
    if visualTestMode then
        pcall(function() puppet:SetActorScale3D({X = 3, Y = 3, Z = 3}) end)
    end
    pcall(function()
        if puppet.Mesh and puppet.Mesh:IsValid() then
            puppet.Mesh:SetVisibility(true, true)
            puppet.Mesh:SetHiddenInGame(false)
            puppet.Mesh:SetOwnerNoSee(false)
            puppet.Mesh:SetOnlyOwnerSee(false)
        end
    end)
    pcall(function()
        if puppet.FirstPersonMesh and puppet.FirstPersonMesh:IsValid() then
            puppet.FirstPersonMesh:SetVisibility(false, true)
        end
    end)
    forcePuppetComponentsVisible(puppet)
    configureSkeletalProxy(puppet)
    local record = {actor = puppet, name = player.name, avatar = player.avatar}
    remotePlayers[id] = record
    status("Visible remote puppet: " .. player.name)
    return record
end

local function removeMissing(seen)
    for id, record in pairs(remotePlayers) do
        if not seen[id] then
            if record.actor and record.actor:IsValid() then
                pcall(function() record.actor:K2_DestroyActor() end)
            end
            remotePlayers[id] = nil
        end
    end
end

local function finishSnapshot()
    if snapshotExpected <= 0 then
        removeMissing(snapshotSeen)
        return
    end
    local count = 0
    for _ in pairs(snapshotSeen) do count = count + 1 end
    if count >= snapshotExpected then
        removeMissing(snapshotSeen)
    end
end

local function handleSnapshot(parts)
    local expectedStage = parts[2] or currentStage
    if expectedStage ~= currentStage then
        removeMissing({})
        return
    end
    snapshotSeen = {}
    if playerId then snapshotSeen[playerId] = true end
    snapshotExpected = tonumber(parts[3]) or 0
    finishSnapshot()
end

local function handlePlayer(parts)
    local id = parts[2]
    if not id or id == playerId then
        return
    end
    local player = {
        name = parts[3] or "Explorer",
        avatar = parts[4] or "dreamcore_default",
        stage = parts[5] or currentStage,
        x = tonumber(parts[6]) or 0,
        y = tonumber(parts[7]) or 0,
        z = tonumber(parts[8]) or 0,
        yaw = tonumber(parts[9]) or 0,
        anim = parts[10] or "idle",
    }
    if player.stage ~= currentStage then
        return
    end
    snapshotSeen[id] = true
    local record = ensurePuppet(id, player)
    if not record then
        return
    end
    record.target = player
    if visualTestMode then
        local controller = UEHelpers.GetPlayerController()
        local camera = controller and controller.PlayerCameraManager
        if camera and camera:IsValid() then
            local location = camera:GetCameraLocation()
            local rotation = camera:GetCameraRotation()
            local radians = (rotation.Yaw or 0) * 0.01745329252
            record.target.x = location.X + math.cos(radians) * 100
            record.target.y = location.Y + math.sin(radians) * 100
            local pawn = localPawn()
            local pawnLocation = pawn and pawn:K2_GetActorLocation()
            record.target.z = pawnLocation and pawnLocation.Z or (location.Z - 40)
            record.target.yaw = (rotation.Yaw or 0) + 180
        end
    end
    record.name = player.name
    record.avatar = player.avatar
    finishSnapshot()
end

local function handleInbox(parts)
    local kind = parts[1]
    if kind == "welcome" then
        playerId = parts[2]
        currentStage = desiredStage
        status("Connected as " .. (parts[4] or "Explorer") .. " [" .. tostring(playerId) .. "]")
    elseif kind == "connection" then
        status(parts[2] == "connected" and "Persistent server connected" or "Server connection lost; reconnecting")
    elseif kind == "snapshot" then
        handleSnapshot(parts)
    elseif kind == "player" then
        handlePlayer(parts)
    elseif kind == "chat" then
        status("[" .. (parts[3] or "Explorer") .. "] " .. (parts[5] or ""))
    elseif kind == "roster" then
        status("Online players: " .. tostring(parts[2] or "0"))
    elseif kind == "stage_changed" then
        currentStage = parts[2] or currentStage
    elseif kind == "error" then
        status("Server error: " .. (parts[2] or "unknown"))
    end
end

local function pollInbox()
    local file = io.open(inboxPath, "r")
    if not file then
        return
    end
    file:seek("set", inboxOffset)
    local chunk = file:read("*a") or ""
    inboxOffset = file:seek()
    file:close()
    for line in chunk:gmatch("[^\r\n]+") do
        handleInbox(split(line))
    end
end

local function tickPuppets()
    local now = os.clock()
    local names = {}
    for _, record in pairs(remotePlayers) do
        local actor = record.actor
        local target = record.target
        if actor and actor:IsValid() and target then
            local current = actor:K2_GetActorLocation()
            local x = current.X + (target.x - current.X) * 0.2
            local y = current.Y + (target.y - current.Y) * 0.2
            local z = current.Z + (target.z - current.Z) * 0.2
            setPuppetTransform(actor, x, y, z, target.yaw)
            record.lastUpdate = now
        end
        if record.name then table.insert(names, record.name) end
    end
    if #names > 0 and now - lastStatus > 1.0 then
        lastStatus = now
        status("Remote players in " .. currentStage .. ": " .. table.concat(names, ", "))
    end
end

local function sendLocalState()
    local pawn = localPawn()
    if not pawn then
        return
    end
    local location = pawn:K2_GetActorLocation()
    local rotation = pawn:K2_GetActorRotation()
    local anim = "idle"
    if lastLocation then
        local dx = location.X - lastLocation.X
        local dy = location.Y - lastLocation.Y
        if (dx * dx + dy * dy) > 1 then
            anim = "walk"
        end
    end
    lastLocation = location
    appendLine("state", currentStage, location.X, location.Y, location.Z, rotation.Yaw or 0, anim)
end

RegisterConsoleCommandHandler("mp_chat", function(fullCommand, parameters)
    local text = table.concat(parameters or {}, " ")
    if text ~= "" then appendLine("chat", text) end
    return true
end)

RegisterConsoleCommandHandler("mp_stage", function(fullCommand, parameters)
    local stage = parameters and parameters[1]
    if stage and stage ~= "" then openStage(stage) end
    return true
end)

RegisterConsoleCommandHandler("mp_roster", function()
    appendLine("roster")
    return true
end)

RegisterConsoleCommandHandler("mp_visual_test", function()
    visualTestMode = not visualTestMode
    status("Visual test mode " .. (visualTestMode and "on" or "off"))
    return true
end)

RegisterKeyBind(Key.F6, {}, function() openStage("dreampools") end)
RegisterKeyBind(Key.F7, {}, function() openStage("hub") end)
RegisterKeyBind(Key.F8, {}, function() appendLine("roster") end)

local loopHandle
loopHandle = LoopInGameThreadWithDelay(100, function()
    pollInbox()
    tickPuppets()
    sendLocalState()
end)

ExecuteInGameThreadWithDelay(2000, function()
    if currentStage ~= "hub" then
        openStage(currentStage)
    end
end)

status("Social multiplayer base loaded (instance " .. instance .. ", visual test " .. (visualTestMode and "on" or "off") .. ")")

print("[DreamcorePersistentMP] loading\n")

local UEHelpers = require("UEHelpers")
local bridgeDir = os.getenv("DREAMCORE_BRIDGE_DIR") or "C:\\Users\\Public\\DreamcoreMP"
local outboxPath = bridgeDir .. "\\outbox.tsv"
local inboxPath = bridgeDir .. "\\inbox.tsv"
local desiredStage = os.getenv("DREAMCORE_STAGE") or "dreampools"
local currentStage = nil
local instance = os.getenv("DREAMCORE_INSTANCE") or "default"
local playerId = nil
local inboxOffset = 0
local remotePlayers = {}
local snapshotSeen = {}
local snapshotExpected = 0
local lastLocation = nil
local lastSampleTime = nil
local visualTestMode = os.getenv("DREAMCORE_VISUAL_TEST") == "1"
local stageMap = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/stage_map.lua")
local avatarAnimation = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_animation.lua")
local avatarRegistry = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_registry.lua")
local proceduralAvatar = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/procedural_avatar.lua")
local interpolation = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/interpolation.lua")
local chat = nil
local stagePicker = nil
local avatarPicker = nil
local currentAvatar = "dreamcore_default"
local worldCandidate, worldTicks = nil, 0
local inboxPending = ""
local testControlEnabled = os.getenv("DREAMCORE_TEST_CONTROL") == "1"
local testControlOffset = 0
local testControlPending = ""
local testMove = nil
local tracePuppetFrames = 0
local testBoneTrace = nil
local testProceduralTraceFrames = 0
local rosterExpected, rosterSeen, rosterEntries = 0, 0, {}
local lastPuppetTickTime = nil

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

-- Separate per-session diagnostics avoid mixing output from multiple games.
-- This file and the control channel exist only in explicitly enabled tests.
local function debugEvent(...)
    if not testControlEnabled then return end
    local values = {}
    for i = 1, select("#", ...) do values[i] = safe(select(i, ...)) end
    pcall(function()
        local file = io.open(bridgeDir .. "\\debug-events.tsv", "a")
        if not file then return end
        file:write(tostring(os.time()), "\t", table.concat(values, "\t"), "\n")
        file:close()
    end)
end

debugEvent("ready", instance)

do
    local ok, factory = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/chat_ui.lua")
    if ok then
        local made, panel = pcall(factory, UEHelpers, function(text) appendLine("chat", text) end)
        if made then chat = panel else print("[DreamcorePersistentMP] chat initialization failed: " .. tostring(panel) .. "\n") end
    else
        print("[DreamcorePersistentMP] chat module unavailable: " .. tostring(factory) .. "\n")
    end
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

local function clearPuppets()
    lastPuppetTickTime = nil
    for id, record in pairs(remotePlayers) do
        if record.actor and record.actor:IsValid() then
            pcall(function() record.actor:K2_DestroyActor() end)
        end
        remotePlayers[id] = nil
    end
end

local function openStage(stage)
    local entry = stageMap.for_id(stage)
    if not entry then
        status("Stage " .. stage .. " has no local map mapping yet")
        return
    end
    if chat then pcall(chat.reset) end
    if avatarPicker then pcall(avatarPicker.reset) end
    clearPuppets()
    currentStage = nil
    worldCandidate, worldTicks = nil, 0
    if playerId then appendLine("stage", "loading:" .. playerId) end
    ExecuteInGameThread(function()
        local kismet = UEHelpers.GetKismetSystemLibrary()
        local currentWorld = world()
        if kismet and kismet:IsValid() and currentWorld and currentWorld:IsValid() then
            kismet:ExecuteConsoleCommand(currentWorld, "open " .. entry.path, nil)
        end
    end)
    status("Entering stage " .. stage)
end

local function observeStage()
    local currentWorld = world()
    if not currentWorld or not currentWorld:IsValid() then return end
    local ok, fullName = pcall(function() return currentWorld:GetFullName() end)
    local entry = ok and stageMap.for_world(fullName) or nil
    if not entry then return end
    if worldCandidate ~= fullName then
        worldCandidate, worldTicks = fullName, 1
        return
    end
    worldTicks = worldTicks + 1
    local pawn = localPawn()
    if worldTicks < 5 or not pawn or not pawn:IsValid() then return end
    if currentStage ~= entry.id then
        clearPuppets()
        currentStage = entry.id
        lastLocation = nil
        lastSampleTime = nil
        appendLine("stage", currentStage)
        status("Stage: " .. entry.label)
    end
end

do
    local ok, factory = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/stage_ui.lua")
    if ok then
        local made, panel = pcall(factory, UEHelpers, stageMap, openStage)
        if made then stagePicker = panel else print("[DreamcorePersistentMP] stage picker initialization failed: " .. tostring(panel) .. "\n") end
    else
        print("[DreamcorePersistentMP] stage picker unavailable: " .. tostring(factory) .. "\n")
    end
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
    local sourceMesh = sourcePawn and sourcePawn.Mesh
    local asset = nil
    if sourceMesh and sourceMesh:IsValid() then
        local ok, result = pcall(function() return sourceMesh:GetSkeletalMeshAsset() end)
        if ok then asset = result end
    end
    local ownerAddress = proxy:GetAddress()
    local components = FindAllOf("SkeletalMeshComponent") or {}
    for _, component in ipairs(components) do
        if component and component:IsValid() then
            local outer = component:GetOuter()
            if outer and outer:IsValid() and outer:GetAddress() == ownerAddress then
                if asset and asset:IsValid() then
                    local ok, err = pcall(function() component:SetSkeletalMeshAsset(asset) end)
                    if not ok then print("[DreamcorePersistentMP] mesh assignment failed: " .. tostring(err) .. "\n") end
                end
                pcall(function() component:RegisterComponent() end)
                pcall(function() component:Activate(true) end)
                pcall(function() component:SetComponentTickEnabled(true) end)
                pcall(function() component:SetVisibility(true, true) end)
                pcall(function() component:SetHiddenInGame(false, true) end)
                pcall(function() component:SetOwnerNoSee(false) end)
                pcall(function() component:SetOnlyOwnerSee(false) end)
                pcall(function() component:MarkRenderStateDirty() end)
                pcall(function() component:RecreateRenderState_Concurrent() end)
                return component, asset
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
                    pcall(function() component:SetHiddenInGame(false, true) end)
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

local function applyAvatar(record, avatar)
    if not record.component or not record.component:IsValid() then return end
    local asset, reason, profile = avatarRegistry.resolve(avatar, record.defaultMesh)
    if asset and asset:IsValid() then
        local ok, err = pcall(function()
            if record.proceduralAvatar then proceduralAvatar.hide(record.proceduralAvatar) end
            record.component:SetSkeletalMeshAsset(asset)
            local scale = profile and profile.scale or 1
            record.actor:SetActorScale3D({X=scale,Y=scale,Z=scale})
        end)
        if ok then
            -- Switching a skeletal mesh invalidates the animation player state.
            if profile and profile.procedural then
                if record.proceduralAvatar then
                    local shown, problem = pcall(proceduralAvatar.show, record.proceduralAvatar)
                    if not shown then proceduralAvatar.hide(record.proceduralAvatar); reason = tostring(problem) end
                elseif not record.proceduralFailed then
                    local model, problem = proceduralAvatar.create(record.actor, record.component)
                    record.proceduralAvatar = model
                    if not model then record.proceduralFailed = true; reason = tostring(problem) end
                else
                    reason = "procedural avatar unavailable"
                end
            end
            record.alignment = profile and profile.alignment or record.defaultAlignment
            record.animation = avatarAnimation.create(record.component, profile and profile.animations)
            record.animationError, record.reportedAnim, record.footSamples = nil, nil, 0
            record.avatar = avatar
            debugEvent("avatar", record.name, avatar, reason or "loaded")
        else
            debugEvent("avatar_error", record.name, avatar, err)
        end
    end
end

-- A world-space name follows each remote puppet and turns toward the viewer.
local function createNameplate(record, name)
    local ok, result = pcall(function()
        local class = StaticFindObject("/Script/Engine.TextRenderComponent")
        assert(class and class:IsValid(), "text rendering unavailable")
        local identity = {Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
        local component = record.actor:AddComponentByClass(class, false, identity, false)
        assert(component and component:IsValid(), "nameplate creation failed")
        record.nameplate = component
        component:SetText(FText(name))
        component:SetHorizontalAlignment(1)
        component:SetWorldSize(16)
        component:SetTextRenderColor({R=220,G=246,B=247,A=255})
        component:SetVisibility(true, true)
        component:SetHiddenInGame(false, true)
        return component
    end)
    if not ok then debugEvent("nameplate_error", name, result) end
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
    pcall(function()
        if puppet.Mesh and puppet.Mesh:IsValid() then
            puppet.Mesh:SetVisibility(true, true)
            puppet.Mesh:SetHiddenInGame(false, true)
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
    local skeletalComponent, defaultMesh = configureSkeletalProxy(puppet)
    local alignment = {x=0, y=0, z=0, yaw=0}
    pcall(function()
        local source = localPawn().Mesh
        local loc, rot = source.RelativeLocation, source.RelativeRotation
        alignment = {x=loc.X, y=loc.Y, z=loc.Z, yaw=rot.Yaw}
    end)
    print(string.format("[DreamcorePersistentMP] proxy alignment %.1f %.1f %.1f yaw %.1f\n", alignment.x, alignment.y, alignment.z, alignment.yaw))
    local record = {actor = puppet, name = player.name, avatar = nil, alignment = alignment, defaultAlignment = alignment, component = skeletalComponent, defaultMesh = defaultMesh,
        animation = skeletalComponent and avatarAnimation.create(skeletalComponent) or nil}
    applyAvatar(record, player.avatar)
    createNameplate(record, player.name)
    remotePlayers[id] = record
    status("Remote player joined this stage: " .. player.name)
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
    if record.avatar ~= player.avatar then applyAvatar(record, player.avatar) end
    if visualTestMode then
        local controller = UEHelpers.GetPlayerController()
        local camera = controller and controller.PlayerCameraManager
        if camera and camera:IsValid() then
            local location = camera:GetCameraLocation()
            local rotation = camera:GetCameraRotation()
            local radians = (rotation.Yaw or 0) * 0.01745329252
            record.target.x = location.X + math.cos(radians) * 300
            record.target.y = location.Y + math.sin(radians) * 300
            local pawn = localPawn()
            local pawnLocation = pawn and pawn:K2_GetActorLocation()
            record.target.z = pawnLocation and pawnLocation.Z or (location.Z - 40)
            record.target.yaw = (rotation.Yaw or 0) + 180
        end
    end
    if record.name ~= player.name and record.nameplate and record.nameplate:IsValid() then
        pcall(function() record.nameplate:SetText(FText(player.name)) end)
    end
    record.name = player.name
    finishSnapshot()
end

local function handleInbox(parts)
    local kind = parts[1]
    if kind == "welcome" then
        playerId = parts[2]
        currentAvatar = parts[5] or "dreamcore_default"
        if chat then pcall(chat.setStatus, "Connected · global chat across every stage") end
        status("Connected as " .. (parts[4] or "Explorer") .. " [" .. tostring(playerId) .. "]")
    elseif kind == "connection" then
        if chat then pcall(chat.setStatus, parts[2] == "connected" and "Connected · global chat across every stage" or "Disconnected · reconnecting…") end
        status(parts[2] == "connected" and "Persistent server connected" or "Server connection lost; reconnecting")
    elseif kind == "snapshot" then
        handleSnapshot(parts)
    elseif kind == "player" then
        handlePlayer(parts)
    elseif kind == "chat" then
        local stage = stageMap.for_id(parts[4])
        if chat then pcall(chat.add, parts[3] or "Explorer", stage and stage.label or (parts[4] or ""), parts[5] or "") end
        status("[" .. (parts[3] or "Explorer") .. "] " .. (parts[5] or ""))
    elseif kind == "roster" then
        rosterExpected, rosterSeen, rosterEntries = tonumber(parts[2]) or 0, 0, {}
        if rosterExpected == 0 and chat then pcall(chat.setRoster, rosterEntries) end
    elseif kind == "roster_player" then
        rosterSeen = rosterSeen + 1
        if parts[6] == "1" then
            local stage = stageMap.for_id(parts[5])
            table.insert(rosterEntries, (parts[3] or "Explorer") .. "  /  " .. (stage and stage.label or (parts[5] or "unknown")))
        end
        if rosterSeen >= rosterExpected and chat then pcall(chat.setRoster, rosterEntries) end
    elseif kind == "stage_changed" then
        -- Presence is derived from the actual world, not server acknowledgements.
    elseif kind == "avatar_changed" then
        currentAvatar = parts[2] or currentAvatar
        status("Avatar selected: " .. (parts[2] or ""))
        debugEvent("avatar_selected", parts[2])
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
    local chunk = inboxPending .. (file:read("*a") or "")
    inboxOffset = file:seek()
    file:close()
    local complete, pending = chunk:match("^(.*\n)([^\n]*)$")
    if not complete then inboxPending = chunk; return end
    inboxPending = pending
    for line in complete:gmatch("[^\r\n]+") do
        handleInbox(split(line))
    end
end

local function tickPuppets()
    if not currentStage then return end
    local now
    pcall(function() now = UEHelpers.GetGameplayStatics():GetTimeSeconds(world()) end)
    local elapsed = now and lastPuppetTickTime and now - lastPuppetTickTime or 0.016
    if elapsed <= 0 then elapsed = 0.016 end
    lastPuppetTickTime = now
    local alpha = interpolation.alpha(elapsed)
    for id, record in pairs(remotePlayers) do
        local actor = record.actor
        local target = record.target
        if actor and actor:IsValid() and target then
            local current = actor:K2_GetActorLocation()
            local alignment = record.alignment
            if record.smoothYaw == nil then record.smoothYaw = target.yaw end
            record.smoothYaw = interpolation.yaw(record.smoothYaw, target.yaw, alpha)
            local angle = record.smoothYaw * 0.01745329252
            local tx = target.x + math.cos(angle) * alignment.x - math.sin(angle) * alignment.y
            local ty = target.y + math.sin(angle) * alignment.x + math.cos(angle) * alignment.y
            local tz = target.z + alignment.z
            local position = interpolation.position({x=current.X,y=current.Y,z=current.Z}, {x=tx,y=ty,z=tz}, alpha)
            setPuppetTransform(actor, position.x, position.y, position.z, record.smoothYaw + alignment.yaw)
            if record.nameplate and record.nameplate:IsValid() then
                pcall(function()
                    local camera = UEHelpers.GetPlayerController().PlayerCameraManager
                    local eye = camera:GetCameraLocation()
                    local yaw = math.deg(math.atan(eye.Y-position.y, eye.X-position.x))
                    record.nameplate:K2_SetWorldLocation({X=position.x,Y=position.y,Z=position.z+180},false,{},false)
                    record.nameplate:K2_SetWorldRotation({Pitch=0,Yaw=yaw,Roll=0},false,{},false)
                end)
            end
            if testControlEnabled and tracePuppetFrames > 0 then
                debugEvent("pose", id, now or 0, position.x, position.y, position.z, tx, ty, tz)
            end
            if testControlEnabled and testBoneTrace and record.component and record.component:IsValid() then
                pcall(function()
                    local bone = record.component:GetSocketLocation(FName(testBoneTrace.name))
                    local body = actor:K2_GetActorLocation()
                    debugEvent("test_bone", id, testBoneTrace.name, now or 0, bone.X-body.X, bone.Y-body.Y, bone.Z-body.Z)
                end)
            end
            local tracePart = record.proceduralAvatar and record.proceduralAvatar.components[14] or record.proceduralProbe
            if testControlEnabled and testProceduralTraceFrames > 0 and tracePart and tracePart:IsValid() then
                pcall(function()
                    local location = tracePart:K2_GetComponentLocation()
                    local body = actor:K2_GetActorLocation()
                    debugEvent("procedural_position", id, now or 0, location.X-body.X, location.Y-body.Y, location.Z-body.Z)
                end)
            end
            if record.animation and not record.testMeshOverride then
                local ok, err = record.animation.update(target.anim)
                if not ok and not record.animationError then
                    record.animationError = true
                    print("[DreamcorePersistentMP] animation unavailable: " .. tostring(err) .. "\n")
                end
                if testControlEnabled and ok and record.reportedAnim ~= target.anim then
                    record.reportedAnim, record.footSamples = target.anim, 0
                    print("[DreamcorePersistentMP] network animation " .. record.name .. ": " .. target.anim .. "\n")
                    debugEvent("animation", id, record.name, target.anim)
                end
                if testControlEnabled and (target.anim == "walk" or target.anim == "run") and (record.footSamples or 0) < 12 then
                    record.footSamples = (record.footSamples or 0) + 1
                    pcall(function()
                        local foot = record.component:GetSocketLocation(FName("foot_l"))
                        local body = actor:K2_GetActorLocation()
                        print(string.format("[DreamcorePersistentMP] network foot %s %s relative-z %.2f\n", record.name, target.anim, foot.Z - body.Z))
                        debugEvent("foot_z", id, record.name, target.anim, string.format("%.2f", foot.Z - body.Z))
                    end)
                end
            end
        end
    end
    if tracePuppetFrames > 0 then tracePuppetFrames = tracePuppetFrames - 1 end
    if testProceduralTraceFrames > 0 then testProceduralTraceFrames = testProceduralTraceFrames - 1 end
    if testBoneTrace then
        testBoneTrace.frames = testBoneTrace.frames - 1
        if testBoneTrace.frames <= 0 then testBoneTrace = nil end
    end
end

local function sendLocalState()
    local pawn = localPawn()
    if not pawn or not currentStage then
        return
    end
    local location = pawn:K2_GetActorLocation()
    local rotation = pawn:K2_GetActorRotation()
    local anim, speed = "idle", 0
    local velocityOk, velocity = pcall(function() return pawn:GetVelocity() end)
    if velocityOk and velocity then
        speed = math.sqrt(velocity.X * velocity.X + velocity.Y * velocity.Y)
    end
    local sampleTime
    pcall(function() sampleTime = UEHelpers.GetGameplayStatics():GetTimeSeconds(world()) end)
    if lastLocation then
        local dx = location.X - lastLocation.X
        local dy = location.Y - lastLocation.Y
        local distance = math.sqrt(dx * dx + dy * dy)
        if distance > 1 and distance < 250 then
            local elapsed = sampleTime and lastSampleTime and sampleTime - lastSampleTime or 0.1
            if elapsed > 0.025 and elapsed < 2 then
                speed = math.max(speed, distance / elapsed)
            end
        end
    end
    if speed >= 350 then anim = "run" elseif speed >= 10 then anim = "walk" end
    -- Copy values: UE wrappers can refer to mutable engine memory.
    lastLocation = {X=location.X, Y=location.Y, Z=location.Z}
    lastSampleTime = sampleTime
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

local function selectAvatar(id)
    if not id then return false end
    local ok, source = pcall(function() return localPawn().Mesh:GetSkeletalMeshAsset() end)
    local available, reason = avatarRegistry.available(id, ok and source or nil)
    if not available then
        status("Avatar unavailable: " .. tostring(reason))
        debugEvent("avatar_unavailable", id, reason)
        return false
    end
    appendLine("avatar", id)
    return true
end

do
    local ok, factory = pcall(dofile, "ue4ss/Mods/DreamcorePersistentMP/Scripts/avatar_ui.lua")
    if ok then
        local made, panel = pcall(factory, UEHelpers, avatarRegistry, selectAvatar)
        if made then avatarPicker = panel else print("[DreamcorePersistentMP] avatar picker initialization failed: " .. tostring(panel) .. "\n") end
    else
        print("[DreamcorePersistentMP] avatar picker unavailable: " .. tostring(factory) .. "\n")
    end
end

RegisterConsoleCommandHandler("mp_avatars", function()
    status("Avatar slots: " .. table.concat(avatarRegistry.ids(), ", "))
    return true
end)

RegisterConsoleCommandHandler("mp_avatar", function(_, parameters)
    selectAvatar(parameters and parameters[1])
    return true
end)

RegisterConsoleCommandHandler("mp_visual_test", function()
    visualTestMode = not visualTestMode
    status("Visual test mode " .. (visualTestMode and "on" or "off"))
    return true
end)

RegisterKeyBind(Key.F5, {}, function()
    ExecuteInGameThread(function()
        if chat and currentStage then
            if stagePicker then pcall(stagePicker.close) end
            if avatarPicker then pcall(avatarPicker.close) end
            local ok, err = pcall(chat.toggle)
            if not ok then status("Could not open chat: " .. tostring(err)) end
        end
    end)
end)
RegisterKeyBind(Key.F4, {}, function()
    ExecuteInGameThread(function()
        if stagePicker and currentStage then
            if chat then pcall(chat.close) end
            if avatarPicker then pcall(avatarPicker.close) end
            local ok, err = pcall(stagePicker.toggle, currentStage)
            if not ok then status("Could not open stage picker: " .. tostring(err)) end
        end
    end)
end)
RegisterKeyBind(Key.F3, {}, function()
    ExecuteInGameThread(function()
        if avatarPicker and currentStage then
            if chat then pcall(chat.close) end
            if stagePicker then pcall(stagePicker.close) end
            local ok, err = pcall(avatarPicker.toggle, currentAvatar)
            if not ok then status("Could not open avatars: " .. tostring(err)) end
        end
    end)
end)
for number, key in ipairs({Key.ONE, Key.TWO, Key.THREE, Key.FOUR, Key.FIVE}) do
    RegisterKeyBind(key, {}, function()
        ExecuteInGameThread(function()
            if avatarPicker and avatarPicker.isOpen() then pcall(avatarPicker.choose, number)
            elseif stagePicker then pcall(stagePicker.choose, number) end
        end)
    end)
end
RegisterKeyBind(Key.RETURN, {}, function()
    ExecuteInGameThread(function() if chat then pcall(chat.submit) end end)
end)

RegisterKeyBind(Key.F6, {}, function() openStage("dreampools") end)
RegisterKeyBind(Key.F7, {}, function() openStage("hub") end)
RegisterKeyBind(Key.F8, {}, function() appendLine("roster") end)

-- Explicitly opt-in automation used for repeatable in-game integration tests.
local function pollTestControl()
    if not testControlEnabled or not currentStage then return end
    local file = io.open(bridgeDir .. "\\test-control.tsv", "rb")
    if not file then return end
    file:seek("set", testControlOffset)
    local chunk = testControlPending .. (file:read("*a") or "")
    testControlOffset = file:seek() or testControlOffset
    file:close()
    local complete, pending = chunk:match("^(.*\n)([^\n]*)$")
    if not complete then testControlPending = chunk; return end
    testControlPending = pending
    for line in complete:gmatch("[^\r\n]+") do
        local args = split(line)
        print("[DreamcorePersistentMP] test control: " .. tostring(args[1]) .. "\n")
        if args[1] == "chat_open" and chat then ExecuteInGameThread(function()
            if stagePicker then pcall(stagePicker.close) end
            if avatarPicker then pcall(avatarPicker.close) end
            pcall(chat.toggle)
        end)
        elseif args[1] == "chat_send" and chat then
            local text = args[2] or ""
            ExecuteInGameThread(function()
                pcall(chat.setDraft, text)
                pcall(chat.submit)
            end)
        elseif args[1] == "chat_submit" and chat then ExecuteInGameThread(function() pcall(chat.submit) end)
        elseif args[1] == "chat_close" and chat then ExecuteInGameThread(function() pcall(chat.close) end)
        elseif args[1] == "stage_open" and stagePicker then
            ExecuteInGameThread(function()
                if chat then pcall(chat.close) end
                if avatarPicker then pcall(avatarPicker.close) end
                pcall(stagePicker.toggle, currentStage)
            end)
        elseif args[1] == "avatar_open" and avatarPicker then
            ExecuteInGameThread(function()
                if chat then pcall(chat.close) end
                if stagePicker then pcall(stagePicker.close) end
                pcall(avatarPicker.toggle, currentAvatar)
            end)
        elseif args[1] == "avatar_choose" and avatarPicker then
            local number = tonumber(args[2])
            ExecuteInGameThread(function() pcall(avatarPicker.choose, number) end)
        elseif args[1] == "stage_choose" and stagePicker then
            local number = tonumber(args[2])
            ExecuteInGameThread(function() pcall(stagePicker.choose, number) end)
        elseif args[1] == "travel" and args[2] then openStage(args[2])
        elseif args[1] == "teleport" then
            local pawn = localPawn()
            local x, y, z, yaw = tonumber(args[2]), tonumber(args[3]), tonumber(args[4]), tonumber(args[5])
            if pawn and x and y and z and yaw then
                setPuppetTransform(pawn, x, y, z, yaw)
                local controller = UEHelpers.GetPlayerController()
                if controller and controller:IsValid() then
                    pcall(function() controller:SetControlRotation({Pitch=0, Yaw=yaw, Roll=0}) end)
                end
            end
        elseif args[1] == "move" then
            local x, y, frames = tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
            if x and y and frames and frames > 0 and frames <= 600 then
                testMove = {x=x, y=y, frames=frames}
            end
        elseif args[1] == "test_speed" then
            -- Controlled movement testing only; regular gameplay uses the game's own speed.
            local pawn, value = localPawn(), tonumber(args[2])
            if pawn and value and value >= 0 and value <= 2000 then
                local ok, err = pcall(function() pawn.CharacterMovement.MaxWalkSpeed = value end)
                print("[DreamcorePersistentMP] test speed " .. tostring(value) .. ": " .. tostring(ok and "set" or err) .. "\n")
                debugEvent("test_speed", value, ok and "set" or tostring(err))
            end
        elseif args[1] == "inspect_materials" or args[1] == "test_material" then
            local materialName = args[2]
            local assets = {
                manny_01 = "/Game/Maniqui/Characters/Mannequins/Materials/Instances/Manny/MI_Manny_01.MI_Manny_01",
                manny_02 = "/Game/Maniqui/Characters/Mannequins/Materials/Instances/Manny/MI_Manny_02.MI_Manny_02",
            }
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local component = record.component
                    if not component or not component:IsValid() then return end
                    local count = component:GetNumMaterials()
                    record.testOriginalMaterials = record.testOriginalMaterials or {}
                    for index = 0, count - 1 do
                        local original = component:GetMaterial(index)
                        if not record.testOriginalMaterials[index] then record.testOriginalMaterials[index] = original end
                        debugEvent("material", id, index, original and original:GetFullName() or "none")
                        if args[1] == "test_material" then
                            local replacement = materialName == "restore" and record.testOriginalMaterials[index]
                                or (assets[materialName] and LoadAsset(assets[materialName]))
                            if replacement and replacement:IsValid() then
                                component:SetMaterial(index, replacement)
                                debugEvent("material_set", id, index, materialName)
                            else
                                debugEvent("material_unavailable", id, index, materialName)
                            end
                        end
                    end
                end)
                if not ok then debugEvent("material_error", id, err) end
            end
        elseif args[1] == "inspect_skeleton" then
            local pawn = localPawn()
            local ok, err = pcall(function()
                local asset = pawn.Mesh:GetSkeletalMeshAsset()
                debugEvent("mesh_asset", asset:GetFullName())
                local byProperty, skeleton = pcall(function() return asset.Skeleton end)
                if byProperty and skeleton and skeleton:IsValid() then
                    debugEvent("skeleton_property", skeleton:GetFullName())
                else
                    debugEvent("skeleton_property_unavailable", tostring(skeleton))
                end
                local byMethod, result = pcall(function() return asset:GetSkeleton() end)
                if byMethod and result and result:IsValid() then
                    debugEvent("skeleton_method", result:GetFullName())
                else
                    debugEvent("skeleton_method_unavailable", tostring(result))
                end
            end)
            if not ok then debugEvent("skeleton_error", err) end
        elseif args[1] == "inspect_loaded_meshes" then
            local ok, err = pcall(function()
                local pawn = localPawn()
                local reference = pawn.Mesh:GetSkeletalMeshAsset():GetSkeleton()
                local meshes = FindAllOf("SkeletalMesh") or {}
                local count = 0
                for _, mesh in ipairs(meshes) do
                    if mesh and mesh:IsValid() and count < 200 then
                        local read, skeleton = pcall(function() return mesh:GetSkeleton() end)
                        if read and skeleton and skeleton:IsValid() then
                            local compatible = skeleton:GetAddress() == reference:GetAddress()
                            debugEvent("loaded_mesh", mesh:GetFullName(), skeleton:GetFullName(), compatible and "same_skeleton" or "other_skeleton")
                            count = count + 1
                        end
                    end
                end
                debugEvent("loaded_mesh_count", count, #meshes)
            end)
            if not ok then debugEvent("loaded_mesh_error", err) end
        elseif args[1] == "inspect_asset" and args[2] and args[2]:match("^/Game/") then
            local ok, err = pcall(function()
                local asset = LoadAsset(args[2])
                if not asset or not asset:IsValid() then debugEvent("asset_unavailable", args[2]); return end
                local class = asset:GetClass()
                debugEvent("asset", asset:GetFullName(), class and class:GetFullName() or "unknown")
                local read, skeleton = pcall(function() return asset:GetSkeleton() end)
                if read and skeleton and skeleton:IsValid() then debugEvent("asset_skeleton", args[2], skeleton:GetFullName()) end
                local propRead, prop = pcall(function() return asset.Skeleton end)
                if propRead and prop and prop:IsValid() then debugEvent("asset_skeleton_property", args[2], prop:GetFullName()) end
            end)
            if not ok then debugEvent("asset_error", args[2], err) end
        elseif args[1] == "inspect_class" and args[2] and args[2]:match("^/Script/") then
            local ok, value = pcall(StaticFindObject, args[2])
            if ok and value and value:IsValid() then debugEvent("class", args[2], value:GetFullName())
            else debugEvent("class_unavailable", args[2]) end
        elseif args[1] == "test_procedural" then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    if args[2] == "clear" then
                        if record.proceduralProbe and record.proceduralProbe:IsValid() then
                            pcall(function() record.proceduralProbe:SetVisibility(false, true) end)
                            pcall(function() record.proceduralProbe:K2_DestroyComponent(record.actor) end)
                            record.proceduralProbe = nil
                        end
                        debugEvent("procedural_cleared", id)
                    elseif args[2] == "create" and not record.proceduralProbe then
                        local class = StaticFindObject("/Script/ProceduralMeshComponent.ProceduralMeshComponent")
                        local transform = {Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
                        local component = record.actor:AddComponentByClass(class, false, transform, false)
                        assert(component and component:IsValid(), "component creation failed")
                        record.proceduralProbe = component
                        local vertices = {{X=-50,Y=0,Z=25},{X=50,Y=0,Z=25},{X=0,Y=0,Z=150}}
                        local triangles = {0,1,2,2,1,0}
                        local built, problem = pcall(function()
                            component:CreateMeshSection_LinearColor(0, vertices, triangles, {}, {}, {}, {}, false, false)
                        end)
                        if not built then
                            built, problem = pcall(function()
                                component:CreateMeshSection_LinearColor(0, vertices, triangles, {}, {}, {}, {}, {}, {}, {}, false, false)
                            end)
                        end
                        if not built then debugEvent("procedural_mesh_error", id, problem); return end
                        pcall(function() component:SetVisibility(true, true) end)
                        pcall(function() component:SetHiddenInGame(false, true) end)
                        debugEvent("procedural_mesh_created", id, component:GetFullName())
                    end
                end)
                if not ok then debugEvent("procedural_error", id, err) end
            end
        elseif args[1] == "test_procedural_attach" and args[2] then
            for id, record in pairs(remotePlayers) do
                local ok, result = pcall(function()
                    return record.proceduralProbe:K2_AttachToComponent(record.component, FName(args[2]), 2, 2, 0, false)
                end)
                debugEvent(ok and "procedural_attached" or "procedural_attach_error", id, args[2], result)
            end
        elseif args[1] == "test_hidden_skeleton" then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local component = record.component
                    if args[2] == "on" then
                        record.testTickOption = component.VisibilityBasedAnimTickOption
                        component.VisibilityBasedAnimTickOption = 0
                        component:SetVisibility(false, false)
                        component:SetHiddenInGame(true, false)
                    else
                        component:SetVisibility(true, false)
                        component:SetHiddenInGame(false, false)
                        if record.testTickOption ~= nil then component.VisibilityBasedAnimTickOption = record.testTickOption end
                        record.testTickOption = nil
                    end
                    debugEvent("test_hidden_skeleton", id, args[2])
                end)
                if not ok then debugEvent("test_hidden_skeleton_error", id, err) end
            end
        elseif args[1] == "test_humanoid" then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local factory = dofile("ue4ss/Mods/DreamcorePersistentMP/Scripts/procedural_avatar.lua")
                    if args[2] == "create" and not record.humanoidProbe then
                        local model, problem = factory.create(record.actor, record.component)
                        if not model then debugEvent("humanoid_error", id, problem); return end
                        record.humanoidProbe = model
                        debugEvent("humanoid_created", id, #model.components)
                    elseif args[2] == "clear" and record.humanoidProbe then
                        factory.destroy(record.humanoidProbe, record.actor)
                        record.humanoidProbe = nil
                        debugEvent("humanoid_cleared", id)
                    end
                end)
                if not ok then debugEvent("humanoid_error", id, err) end
            end
        elseif args[1] == "inspect_procedural_count" then
            for id, record in pairs(remotePlayers) do
                local count = 0
                for _, component in ipairs(FindAllOf("ProceduralMeshComponent") or {}) do
                    if component and component:IsValid() then
                        local outer = component:GetOuter()
                        if outer and outer:IsValid() and outer:GetAddress() == record.actor:GetAddress() then count = count + 1 end
                    end
                end
                debugEvent("procedural_count", id, count)
            end
        elseif args[1] == "trace_procedural" then
            local frames = tonumber(args[2])
            if frames and frames >= 1 and frames <= 120 then testProceduralTraceFrames = math.floor(frames) end
        elseif args[1] == "test_mesh" then
            local path = args[2] or ""
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    if path == "restore" then
                        record.testMeshOverride = false
                        if record.testOriginalAlignment then
                            record.alignment = record.testOriginalAlignment
                            record.testOriginalAlignment = nil
                        end
                        if record.testOriginalScale then
                            record.actor:SetActorScale3D(record.testOriginalScale)
                            record.testOriginalScale = nil
                        end
                        applyAvatar(record, record.avatar or "dreamcore_default")
                        debugEvent("test_mesh_restored", id)
                    elseif path:match("^/Game/") then
                        local asset = LoadAsset(path)
                        if not asset or not asset:IsValid() or not record.defaultMesh
                            or asset:GetClass():GetAddress() ~= record.defaultMesh:GetClass():GetAddress() then
                            debugEvent("test_mesh_unavailable", id, path); return
                        end
                        record.component:SetSkeletalMeshAsset(asset)
                        record.testMeshOverride = true
                        debugEvent("test_mesh_set", id, asset:GetFullName())
                    end
                end)
                if not ok then debugEvent("test_mesh_error", id, err) end
            end
        elseif args[1] == "test_alignment" then
            local x, y, z, yaw = tonumber(args[2]), tonumber(args[3]), tonumber(args[4]), tonumber(args[5])
            if x and y and z and yaw then
                for id, record in pairs(remotePlayers) do
                    if not record.testOriginalAlignment then record.testOriginalAlignment = record.alignment end
                    record.alignment = {x=x,y=y,z=z,yaw=yaw}
                    debugEvent("test_alignment", id, x, y, z, yaw)
                end
            end
        elseif args[1] == "test_visual" then
            visualTestMode = args[2] == "on"
            debugEvent("test_visual", visualTestMode and "on" or "off")
        elseif args[1] == "test_scale" then
            local value = tonumber(args[2])
            if value and value >= 0.1 and value <= 3 then
                for id, record in pairs(remotePlayers) do
                    local ok, err = pcall(function()
                        if not record.testOriginalScale then
                            local v = record.actor:GetActorScale3D()
                            record.testOriginalScale = {X=v.X,Y=v.Y,Z=v.Z}
                        end
                        record.actor:SetActorScale3D({X=value,Y=value,Z=value})
                        debugEvent("test_scale", id, value)
                    end)
                    if not ok then debugEvent("test_scale_error", id, err) end
                end
            end
        elseif args[1] == "inspect_bones" then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local component = record.component
                    local count = component:GetNumBones()
                    for index = 0, math.min(count, 128) - 1 do
                        debugEvent("bone", id, index, component:GetBoneName(index):ToString())
                    end
                    debugEvent("bone_count", id, count)
                end)
                if not ok then debugEvent("bone_error", id, err) end
            end
        elseif args[1] == "inspect_bone_bounds" then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local component = record.component
                    local body = record.actor:K2_GetActorLocation()
                    local count = math.min(component:GetNumBones(), 256)
                    local lo, hi = math.huge, -math.huge
                    for index = 0, count - 1 do
                        local location = component:GetSocketLocation(component:GetBoneName(index))
                        local z = location.Z - body.Z
                        lo, hi = math.min(lo, z), math.max(hi, z)
                    end
                    debugEvent("bone_bounds", id, count, body.Z, lo, hi)
                end)
                if not ok then debugEvent("bone_bounds_error", id, err) end
            end
        elseif args[1] == "inspect_bone_pair" and args[2] and args[3] then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local a = record.component:GetSocketTransform(FName(args[2]), 2)
                    local b = record.component:GetSocketTransform(FName(args[3]), 2)
                    local t, q, u = a.Translation, a.Rotation, b.Translation
                    debugEvent("bone_pair", id, args[2], args[3], t.X,t.Y,t.Z,q.X,q.Y,q.Z,q.W,u.X,u.Y,u.Z)
                end)
                if not ok then debugEvent("bone_pair_error", id, err) end
            end
        elseif args[1] == "trace_bone" then
            local frames = tonumber(args[3])
            if args[2] and frames and frames >= 1 and frames <= 120 then
                testBoneTrace = {name=args[2],frames=math.floor(frames)}
            end
        elseif args[1] == "test_clip" and args[2] and args[2]:match("^/Game/") then
            for id, record in pairs(remotePlayers) do
                local ok, err = pcall(function()
                    local clip = LoadAsset(args[2])
                    local mesh = record.component:GetSkeletalMeshAsset()
                    local skeleton = clip and clip:IsValid() and clip.Skeleton
                    if not record.testMeshOverride or not skeleton or not skeleton:IsValid()
                        or skeleton:GetAddress() ~= mesh:GetSkeleton():GetAddress() then
                        debugEvent("test_clip_incompatible", id, args[2]); return
                    end
                    record.component:PlayAnimation(clip, true)
                    debugEvent("test_clip_set", id, clip:GetFullName())
                end)
                if not ok then debugEvent("test_clip_error", id, err) end
            end
        elseif args[1] == "sample_movement" then
            local ok, err = pcall(function()
                local pawn = localPawn()
                local velocity = pawn:GetVelocity()
                local movement = pawn.CharacterMovement
                debugEvent("movement", movement.MaxWalkSpeed, velocity.X, velocity.Y, velocity.Z)
            end)
            if not ok then debugEvent("movement_error", err) end
        elseif args[1] == "trace_puppets" then
            local frames = tonumber(args[2])
            if frames and frames >= 1 and frames <= 300 then tracePuppetFrames = math.floor(frames) end
        elseif args[1] == "avatar_select" then
            selectAvatar(args[2])
        elseif args[1] == "inspect_movement" then
            local pawn = localPawn()
            if pawn then
                pcall(function()
                    pawn:GetClass():ForEachFunction(function(fn)
                        local name = fn:GetFName():ToString()
                        local lower = name:lower()
                        if lower:find("run", 1, true) or lower:find("sprint", 1, true) then
                            print("[DreamcorePersistentMP] movement function " .. name .. "\n")
                        end
                    end)
                end)
            end
        end
        print("[DreamcorePersistentMP] test control completed: " .. tostring(args[1]) .. "\n")
        debugEvent("command", args[1])
    end
end

local loopHandle
loopHandle = LoopInGameThreadWithDelay(100, function()
    observeStage()
    pollInbox()
    pollTestControl()
    sendLocalState()
end)

local puppetLoopHandle = LoopInGameThreadWithDelay(16, function()
    tickPuppets()
end)

local testMoveLoopHandle
if testControlEnabled then
    testMoveLoopHandle = LoopInGameThreadWithDelay(16, function()
        if not testMove or not currentStage then return end
        local pawn = localPawn()
        if pawn then pcall(function() pawn:AddMovementInput({X=testMove.x,Y=testMove.y,Z=0}, 1, false) end) end
        testMove.frames = testMove.frames - 1
        if testMove.frames <= 0 then testMove = nil end
    end)
end

if type(RegisterLoadMapPreHook) == "function" then
    pcall(function()
        RegisterLoadMapPreHook(function()
            if currentStage and playerId then appendLine("stage", "loading:" .. playerId) end
            currentStage, worldCandidate, worldTicks = nil, nil, 0
        end)
    end)
end

ExecuteInGameThreadWithDelay(2000, function()
    if desiredStage ~= "hub" then
        openStage(desiredStage)
    end
end)

status("Social multiplayer base loaded (instance " .. instance .. ", visual test " .. (visualTestMode and "on" or "off") .. ")")

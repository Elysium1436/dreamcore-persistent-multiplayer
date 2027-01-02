-- Displays an optional locally imported character. No model files are included
-- with the mod; the importer builds this cache from the user's installation.
local M = {}
local testBase = os.getenv('DREAMCORE_TEST_CONTROL') == '1' and os.getenv('DREAMCORE_TEST_AVATAR_DIR') or nil
local base = testBase or ((os.getenv('LOCALAPPDATA') or '') .. '/DreamcoreMP/avatars/nophenia')
local files = {'mesh.lua', 'player.png', 'idle.lua', 'walk.lua', 'run.lua'}
local cached = nil
local function valid(object) return object and object:IsValid() end

function M.available()
    if not testBase and os.getenv('LOCALAPPDATA') == nil then return false, 'local data directory unavailable' end
    for _, name in ipairs(files) do
        local file = io.open(base .. '/' .. name, 'rb')
        if not file then return false, 'local Nophenia avatar is not installed' end
        file:close()
    end
    local ok, class = pcall(StaticFindObject, '/Script/ProceduralMeshComponent.ProceduralMeshComponent')
    if not ok or not valid(class) then return false, 'runtime mesh support unavailable' end
    return true
end

local function assets()
    if cached then return cached end
    local ok, reason = M.available()
    assert(ok, reason)
    local data = {mesh=dofile(base .. '/mesh.lua'), clips={}}
    assert(type(data.mesh) == 'table' and type(data.mesh.vertices) == 'table'
        and #data.mesh.vertices > 0 and #data.mesh.vertices <= 20000
        and type(data.mesh.triangles) == 'table' and #data.mesh.triangles > 0
        and type(data.mesh.uv) == 'table' and #data.mesh.uv == #data.mesh.vertices,
        'invalid local avatar mesh')
    for _, name in ipairs({'idle','walk','run'}) do
        local clip = dofile(base .. '/' .. name .. '.lua')
        assert(type(clip) == 'table' and type(clip.duration) == 'number'
            and clip.duration > 0 and clip.duration < 60
            and type(clip.frames) == 'table' and #clip.frames > 1 and #clip.frames <= 120,
            'invalid local avatar animation')
        for _, frame in ipairs(clip.frames) do
            assert(type(frame) == 'table' and #frame == #data.mesh.vertices,
                'avatar animation does not match mesh')
        end
        data.clips[name] = clip
    end
    cached = data
    return cached
end

function M.hide(model)
    if not model then return end
    model.active = false
    if valid(model.component) then
        pcall(function() model.component:SetVisibility(false, true); model.component:SetHiddenInGame(true, true) end)
    end
    if valid(model.skeleton) then
        pcall(function() model.skeleton:SetVisibility(true, false); model.skeleton:SetHiddenInGame(false, false) end)
    end
end

function M.show(model)
    assert(model and valid(model.component) and valid(model.skeleton), 'local avatar no longer exists')
    model.skeleton:SetVisibility(false, false); model.skeleton:SetHiddenInGame(true, false)
    model.component:SetVisibility(true, true); model.component:SetHiddenInGame(false, true)
    model.active, model.state, model.lastFrame, model.lastUpdate = true, nil, nil, nil
end

function M.create(actor, skeleton, helpers)
    local model = {actor=actor, skeleton=skeleton}
    local ok, err = pcall(function()
        assert(valid(actor) and valid(skeleton), 'missing avatar puppet')
        local data = assets()
        local class = StaticFindObject('/Script/ProceduralMeshComponent.ProceduralMeshComponent')
        local identity = {Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
        local comp = actor:AddComponentByClass(class, false, identity, false)
        assert(valid(comp), 'could not create local avatar mesh')
        model.component = comp
        assert(comp:K2_AttachToComponent(skeleton,FName('None'),2,2,0,false), 'could not attach avatar')
        comp:CreateMeshSection_LinearColor(0,data.mesh.vertices,data.mesh.triangles,{},data.mesh.uv,{}, {}, {}, {}, {},false,false)
        comp:K2_SetRelativeRotation({Pitch=0,Yaw=270,Roll=0},false,{},false)
        local material = LoadAsset('/Game/Pict_Paint_Frames/02_Materials/M_Master_Basic.M_Master_Basic')
        assert(valid(material), 'avatar material unavailable')
        local mid = comp:CreateDynamicMaterialInstance(0,material,FName('None'))
        assert(valid(mid), 'could not create avatar material')
        local library = StaticFindObject('/Script/Engine.Default__KismetRenderingLibrary')
        assert(valid(library), 'texture loading unavailable')
        local texture = library:ImportFileAsTexture2D(helpers.GetWorld(), base .. '/player.png')
        assert(valid(texture), 'could not load local avatar texture')
        mid:SetTextureParameterValue(FName('Base Color Texture'), texture)
        model.data, model.material, model.texture = data, mid, texture
        M.show(model)
    end)
    if not ok then
        M.hide(model)
        if valid(model.component) then pcall(function() model.component:K2_DestroyComponent(actor) end) end
        return nil, tostring(err)
    end
    return model
end

function M.update(model, state, now)
    if not model or not model.active or not valid(model.component) or not now then return end
    local clip = model.data.clips[state] or model.data.clips.idle
    if model.state ~= state or not model.started or now < model.started then
        model.state, model.started, model.lastFrame, model.lastUpdate = state, now, nil, nil
    end
    if model.lastUpdate and now - model.lastUpdate < 0.05 then return end
    local frame = math.floor(((now-model.started) % clip.duration) / clip.duration * #clip.frames) + 1
    if frame ~= model.lastFrame then
        model.component:UpdateMeshSection_LinearColor(0,clip.frames[frame],{}, {}, {}, {}, {}, {}, {},false)
        model.lastFrame, model.lastUpdate = frame, now
        return frame
    end
end

return M

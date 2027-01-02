local sourceDofile = dofile
local oldGetenv, oldOpen = os.getenv, io.open
local available = true
os.getenv = function(name) if name == 'LOCALAPPDATA' then return 'test-local' end return oldGetenv(name) end
io.open = function(path, mode)
    if path:find('test%-local/DreamcoreMP/avatars/nophenia/') then
        return available and {close=function() end} or nil
    end
    return oldOpen(path, mode)
end
local function object() return {IsValid=function() return true end} end
local class, material, texture, world = object(), object(), object(), object()
local library = object()
function library:ImportFileAsTexture2D(actualWorld, path)
    assert(actualWorld == world and path:match('player.png$'))
    return texture
end
StaticFindObject = function(path)
    if path:find('KismetRenderingLibrary',1,true) then return library end
    return class
end
LoadAsset = function() return material end
FName = function(name) return name end
local mesh = {vertices={{X=0,Y=0,Z=0}}, uv={{X=0,Y=0}}, triangles={0,0,0}}
local clip = {duration=1, frames={mesh.vertices, mesh.vertices}}
dofile = function(path)
    if path:find('test%-local/DreamcoreMP/avatars/nophenia/') then
        if path:match('mesh.lua$') then return mesh end
        return clip
    end
    return sourceDofile(path)
end
local avatar = sourceDofile('mod/DreamcorePersistentMP/local_avatar.lua')
assert(avatar.available())
local skeleton = object()
function skeleton:SetVisibility(value) self.visible=value end
function skeleton:SetHiddenInGame(value) self.hidden=value end
local mid = object()
function mid:SetTextureParameterValue(name, value) assert(name=='Base Color Texture' and value==texture) end
local component = object()
function component:K2_AttachToComponent(parent) assert(parent==skeleton); return true end
function component:CreateMeshSection_LinearColor(...) assert(select('#',...)==12) end
function component:K2_SetRelativeRotation() end
function component:CreateDynamicMaterialInstance() return mid end
function component:SetVisibility(value) self.visible=value end
function component:SetHiddenInGame(value) self.hidden=value end
function component:UpdateMeshSection_LinearColor(_, frame) self.lastFrame=frame; self.updates=(self.updates or 0)+1 end
local actor = object()
function actor:AddComponentByClass(actual) assert(actual==class); return component end
local model, reason = avatar.create(actor, skeleton, {GetWorld=function() return world end})
assert(model, reason)
assert(model.active and skeleton.hidden and not skeleton.visible and component.visible)
assert(avatar.update(model, 'walk', 2.0)==1 and component.updates==1)
assert(avatar.update(model, 'walk', 2.01)==nil and component.updates==1)
assert(avatar.update(model, 'walk', 2.6)==2 and component.updates==2)
avatar.hide(model)
assert(not model.active and component.hidden and skeleton.visible and not skeleton.hidden)
avatar.show(model)
assert(model.active and not component.hidden and skeleton.hidden)
available = false
assert(not avatar.available())
print('local avatar tests passed')

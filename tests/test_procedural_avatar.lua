local m=dofile('mod/DreamcorePersistentMP/procedural_avatar.lua')
local vertices,triangles,normals,uv=m.segment({x=30,y=0,z=0},6,4,8,10)
assert(#vertices==99 and #normals==99 and #uv==99 and #triangles==480)
for _,n in ipairs(normals) do
    assert(math.abs(math.sqrt(n.X*n.X+n.Y*n.Y+n.Z*n.Z)-1)<1e-8)
end
for _,index in ipairs(triangles) do assert(index>=0 and index<#vertices) end
local half=math.sqrt(.5)
local rotated=m.inverseRotate({x=0,y=0,z=half,w=half},{x=1,y=0,z=0})
assert(math.abs(rotated.x)<1e-8 and math.abs(rotated.y+1)<1e-8)
assert(not pcall(m.segment,{x=0,y=0,z=0},1,1))
print('procedural avatar geometry tests passed')
-- Lifecycle: switching away and back reuses each part and restores the rig.
local made={}
local function obj() return {IsValid=function() return true end} end
FName=function(s) return s end
StaticFindObject=function() return obj() end
LoadAsset=function() return obj() end
local rig=obj(); rig.VisibilityBasedAnimTickOption=3
function rig:GetSocketTransform(name)
 local n=0
 for i=1,#name do n=n+name:byte(i)*i end
 return {Translation={X=n%59,Y=n%23,Z=n%37},Rotation={X=0,Y=0,Z=0,W=1}}
end
function rig:SetVisibility(v) self.visible=v end
function rig:SetHiddenInGame(v) self.hidden=v end
local actor=obj()
function actor:AddComponentByClass()
 local part=obj()
 function part:K2_AttachToComponent() return true end
 function part:CreateMeshSection_LinearColor(...) assert(select('#',...)==12) end
 function part:SetMaterial() end
 function part:SetVisibility(v) self.visible=v end
 function part:SetHiddenInGame(v) self.hidden=v end
 function part:K2_DestroyComponent() self.destroyed=true end
 made[#made+1]=part
 return part
end
local model, err=m.create(actor,rig)
assert(model,err); assert(#made==18 and not rig.visible and rig.hidden)
m.hide(model); assert(rig.visible and not rig.hidden and rig.VisibilityBasedAnimTickOption==3)
for _,part in ipairs(made) do assert(not part.visible and part.hidden) end
m.show(model); assert(#made==18 and not rig.visible and rig.hidden)
for _,part in ipairs(made) do assert(part.visible and not part.hidden) end
m.destroy(model,actor); assert(rig.visible)
for _,part in ipairs(made) do assert(part.destroyed) end
print('procedural avatar lifecycle tests passed')

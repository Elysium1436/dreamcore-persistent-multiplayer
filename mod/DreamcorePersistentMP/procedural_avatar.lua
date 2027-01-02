-- Experimental original geometry attached to the game's locally loaded rig.
-- All engine operations are game-thread-only. No game model assets are copied.
local M = {}
local sqrt, sin, cos, pi = math.sqrt, math.sin, math.cos, math.pi

local function v(x,y,z) return {x=x,y=y,z=z} end
local function add(a,b) return v(a.x+b.x,a.y+b.y,a.z+b.z) end
local function mul(a,s) return v(a.x*s,a.y*s,a.z*s) end
local function cross(a,b) return v(a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x) end
local function length(a) return sqrt(a.x*a.x+a.y*a.y+a.z*a.z) end
local function unit(a)
    local n=length(a); assert(n>0.00001, 'zero-length direction')
    return mul(a,1/n)
end
local function xyz(a) return {X=a.x,Y=a.y,Z=a.z} end

-- Rotate a component-space displacement into its parent bone's local space.
function M.inverseRotate(q, point)
    local imaginary=v(-q.x,-q.y,-q.z)
    local t=mul(cross(imaginary,point),2)
    return add(point,add(mul(t,q.w),cross(imaginary,t)))
end

-- A rounded low-poly limb along a bone, in that bone's local coordinates.
function M.segment(delta, radiusA, radiusB, rings, slices)
    rings,slices=rings or 8,slices or 10
    local distance=length(delta)
    assert(distance>1 and distance<120 and radiusA>0 and radiusB>0, 'invalid limb dimensions')
    local axis=unit(delta)
    local reference=math.abs(axis.z)<0.9 and v(0,0,1) or v(1,0,0)
    local right=unit(cross(reference,axis)); local up=unit(cross(axis,right))
    local half=distance/2+math.min(radiusA,radiusB)*0.7
    local vertices,normals,uv,triangles={},{},{},{}
    for ring=0,rings do
        local latitude=-pi/2+pi*ring/rings
        local along=distance/2+half*sin(latitude)
        for side=0,slices do
            local angle=2*pi*side/slices
            local radial=add(mul(right,radiusA*cos(angle)),mul(up,radiusB*sin(angle)))
            local point=add(mul(axis,along),mul(radial,cos(latitude)))
            local normal=unit(add(mul(axis,sin(latitude)/half),
                mul(add(mul(right,cos(angle)/radiusA),mul(up,sin(angle)/radiusB)),cos(latitude))))
            vertices[#vertices+1]=xyz(point); normals[#normals+1]=xyz(normal)
            uv[#uv+1]={X=side/slices,Y=ring/rings}
        end
    end
    for ring=0,rings-1 do
        for side=0,slices-1 do
            local a=ring*(slices+1)+side; local b=a+slices+1
            triangles[#triangles+1]=a;triangles[#triangles+1]=a+1;triangles[#triangles+1]=b
            triangles[#triangles+1]=a+1;triangles[#triangles+1]=b+1;triangles[#triangles+1]=b
        end
    end
    return vertices,triangles,normals,uv
end

local parts={
    {"pelvis","spine_05",17,11,"clothes"}, {"pelvis","spine_01",14,10,"clothes"},
    {"spine_05","neck_01",6,6,"skin"}, {"neck_01","Head",10,10,"skin"},
    {"clavicle_l","upperarm_l",7,7,"clothes"}, {"clavicle_r","upperarm_r",7,7,"clothes"},
    {"upperarm_l","lowerarm_l",6,6,"clothes"}, {"lowerarm_l","hand_l",4.8,4.8,"skin"},
    {"upperarm_r","lowerarm_r",6,6,"clothes"}, {"lowerarm_r","hand_r",4.8,4.8,"skin"},
    {"hand_l","middle_02_l",4,4,"skin"}, {"hand_r","middle_02_r",4,4,"skin"},
    {"thigh_l","calf_l",8,8,"clothes"}, {"calf_l","foot_l",6,6,"clothes"},
    {"thigh_r","calf_r",8,8,"clothes"}, {"calf_r","foot_r",6,6,"clothes"},
    {"foot_l","ball_l",5,5,"clothes"}, {"foot_r","ball_r",5,5,"clothes"},
}
local function valid(o) return o and o:IsValid() end
local function material(path)
    local ok,object=pcall(LoadAsset,path)
    return ok and valid(object) and object or nil
end

function M.create(actor, skeleton)
    local model={components={},skeleton=skeleton}
    local ok,err=pcall(function()
        assert(valid(actor) and valid(skeleton), 'missing avatar actor or skeleton')
        local class=StaticFindObject('/Script/ProceduralMeshComponent.ProceduralMeshComponent')
        assert(valid(class), 'procedural meshes unavailable')
        local mats={skin=material('/Game/ModernHouse/Materials/M_Plastic_white.M_Plastic_white'),
            clothes=material('/Game/ModernHouse/Materials/M_Plastic_black.M_Plastic_black')}
        local prepared={}
        for _,part in ipairs(parts) do
            local a=skeleton:GetSocketTransform(FName(part[1]),2)
            local b=skeleton:GetSocketTransform(FName(part[2]),2)
            local p,q,r=a.Translation,a.Rotation,b.Translation
            local delta=M.inverseRotate({x=q.X,y=q.Y,z=q.Z,w=q.W},v(r.X-p.X,r.Y-p.Y,r.Z-p.Z))
            local vertices,triangles,normals,uv=M.segment(delta,part[3],part[4])
            prepared[#prepared+1]={bone=part[1], vertices=vertices, triangles=triangles,normals=normals,uv=uv,mat=mats[part[5]]}
        end
        local identity={Rotation={X=0,Y=0,Z=0,W=1},Translation={X=0,Y=0,Z=0},Scale3D={X=1,Y=1,Z=1}}
        for _,part in ipairs(prepared) do
            local component=actor:AddComponentByClass(class,false,identity,false)
            assert(valid(component), 'could not create body part')
            model.components[#model.components+1]=component
            assert(component:K2_AttachToComponent(skeleton,FName(part.bone),2,2,0,false), 'could not attach body part')
            component:CreateMeshSection_LinearColor(0,part.vertices,part.triangles,part.normals,part.uv,{}, {}, {}, {}, {},false,false)
            if part.mat then component:SetMaterial(0,part.mat) end
            component:SetVisibility(true,true); component:SetHiddenInGame(false,true)
        end
        model.tickOption=skeleton.VisibilityBasedAnimTickOption
        M.show(model)
    end)
    if not ok then M.destroy(model,actor); return nil,err end
    return model
end

-- Keep the generated components attached to their owning puppet for reuse.
-- They are released with the actor on disconnect or stage change.
function M.show(model)
    assert(model and valid(model.skeleton), 'missing avatar skeleton')
    model.skeleton.VisibilityBasedAnimTickOption=0
    model.skeleton:SetVisibility(false,false); model.skeleton:SetHiddenInGame(true,false)
    for _,component in ipairs(model.components) do
        assert(valid(component), 'missing avatar part')
        component:SetVisibility(true,true); component:SetHiddenInGame(false,true)
    end
end

function M.hide(model)
    if not model then return end
    for _,component in ipairs(model.components or {}) do
        if valid(component) then
            pcall(function() component:SetVisibility(false,true); component:SetHiddenInGame(true,true) end)
        end
    end
    if valid(model.skeleton) then
        pcall(function() model.skeleton:SetVisibility(true,false); model.skeleton:SetHiddenInGame(false,false) end)
        if model.tickOption~=nil then pcall(function() model.skeleton.VisibilityBasedAnimTickOption=model.tickOption end) end
    end
end

function M.destroy(model,actor)
    M.hide(model)
    if not model then return end
    for _,component in ipairs(model.components or {}) do
        if valid(component) then pcall(function() component:K2_DestroyComponent(actor) end) end
    end
end
return M

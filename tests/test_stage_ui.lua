-- Unit test with mock UMG objects; this does not replace an in-game test.
local mode, travel, hook = "game", {}, nil
local object_methods = {}
function object_methods:IsValid() return true end
function object_methods:SetText(value) self.text=value end
function object_methods:SetVisibility(value) self.visibility=value end
function object_methods:AddChild() return setmetatable({}, {__index=object_methods}) end
function object_methods:SetPosition() end
function object_methods:SetSize() end
function object_methods:AddToViewport() end
function object_methods:RemoveFromParent() end
function object_methods:SetKeyboardFocus() end
local lib = setmetatable({}, {__index=object_methods})
function lib:Create() return setmetatable({}, {__index=object_methods}) end
function lib:SetInputMode_GameOnly(pc, flush) assert(pc and flush==false); mode="game" end
function lib:SetInputMode_UIOnlyEx(pc, focus, lock, flush)
    assert(pc and focus and lock==0 and flush==false); mode="ui"
end
StaticFindObject = function(path)
    if path:find("WidgetBlueprintLibrary",1,true) then return lib end
    return setmetatable({}, {__index=object_methods})
end
StaticConstructObject = function()
    return setmetatable({Font={}}, {__index=object_methods})
end
FText=function(x) return x end
RegisterLoadMapPreHook=function(fn) hook=fn end
local pc=setmetatable({bShowMouseCursor=true}, {__index=object_methods})
local helpers={GetPlayerController=function() return pc end}
local catalog=dofile("mod/DreamcorePersistentMP/stage_map.lua")
local picker=dofile("mod/DreamcorePersistentMP/stage_ui.lua")(helpers,catalog,function(id) table.insert(travel,id) end)
assert(not picker.isOpen())
assert(picker.choose(1)==false)
assert(picker.toggle("dreampools"))
assert(picker.isOpen() and mode=="ui" and pc.bShowMouseCursor==false)
assert(picker.choose(99)==false and picker.isOpen())
assert(picker.choose(1) and not picker.isOpen())
assert(#travel==0 and mode=="game" and pc.bShowMouseCursor==true)
picker.toggle("dreampools")
assert(picker.choose(2) and travel[1]=="eternal_suburbia")
picker.toggle("dreampools")
hook()
assert(not picker.isOpen() and mode=="game")
print("stage-ui tests passed")

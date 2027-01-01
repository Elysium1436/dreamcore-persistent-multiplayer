local mode, selected, hook = 'game', {}, nil
local methods = {}
function methods:IsValid() return true end
function methods:SetText(value) self.text=value end
function methods:SetVisibility(value) self.visibility=value end
function methods:AddChild() return setmetatable({}, {__index=methods}) end
function methods:SetPosition() end
function methods:SetSize() end
function methods:AddToViewport() end
function methods:RemoveFromParent() end
function methods:SetKeyboardFocus() end
local lib=setmetatable({}, {__index=methods})
function lib:Create() return setmetatable({}, {__index=methods}) end
function lib:SetInputMode_GameOnly(pc,flush) assert(pc and flush==false); mode='game' end
function lib:SetInputMode_UIOnlyEx(pc,focus,lock,flush) assert(pc and focus and lock==0 and flush==false); mode='ui' end
StaticFindObject=function(path)
    if path:find('WidgetBlueprintLibrary',1,true) then return lib end
    return setmetatable({}, {__index=methods})
end
StaticConstructObject=function() return setmetatable({Font={}}, {__index=methods}) end
FText=function(x) return x end
RegisterLoadMapPreHook=function(fn) hook=fn end
local pc=setmetatable({bShowMouseCursor=true}, {__index=methods})
local registry={entries=function() return {{id='dreamcore_default',label='Dreamcore mannequin'}, {id='custom',label='Custom'}} end}
local picker=dofile('mod/DreamcorePersistentMP/avatar_ui.lua')({GetPlayerController=function() return pc end},registry,function(id) selected[#selected+1]=id end)
assert(not picker.isOpen() and not picker.choose(1))
assert(picker.toggle('dreamcore_default') and mode=='ui' and pc.bShowMouseCursor==false)
assert(not picker.choose(99) and picker.isOpen())
assert(picker.choose(2) and selected[1]=='custom' and mode=='game' and pc.bShowMouseCursor==true)
picker.toggle('custom'); hook(); assert(not picker.isOpen() and mode=='game')
print('avatar ui tests passed')

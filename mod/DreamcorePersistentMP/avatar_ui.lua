-- Local avatar slots. The caller manages input and invokes choose on the game thread.
return function(helpers, registry, selectAvatar)
    local state = {open=false, entries={}}
    local C = {}
    local function valid(o) return o and o:IsValid() end
    local function make(class, outer)
        local o=StaticConstructObject(class,outer)
        assert(valid(o), 'could not create avatar picker widget')
        return o
    end
    local function place(canvas, child, x, y, width, height)
        local slot=canvas:AddChild(child)
        slot:SetPosition({X=x,Y=y}); slot:SetSize({X=width,Y=height})
    end
    local function label(tree,text,size,color)
        local o=make(C.text,tree); o:SetText(FText(text))
        pcall(function() o:SetColorAndOpacity({SpecifiedColor=color,ColorUseRule=0}) end)
        pcall(function() local font=o.Font; font.Size=size; o:SetFont(font) end)
        return o
    end
    local function close()
        if not state.open then return end
        state.open=false
        if valid(state.widget) then pcall(function() state.widget:SetVisibility(1) end) end
        if valid(state.pc) then
            pcall(function() C.lib:SetInputMode_GameOnly(state.pc,false) end)
            pcall(function() state.pc.bShowMouseCursor=state.oldCursor end)
        end
    end
    local function reset()
        close()
        if valid(state.widget) then pcall(function() state.widget:RemoveFromParent() end) end
        state.widget,state.pc,state.rows=nil,nil,nil
    end
    local function build()
        local pc=helpers.GetPlayerController()
        assert(valid(pc), 'no local player controller')
        C.user=StaticFindObject('/Script/UMG.UserWidget'); C.tree=StaticFindObject('/Script/UMG.WidgetTree')
        C.canvas=StaticFindObject('/Script/UMG.CanvasPanel'); C.border=StaticFindObject('/Script/UMG.Border')
        C.text=StaticFindObject('/Script/UMG.TextBlock'); C.lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
        for name,o in pairs(C) do assert(valid(o), 'missing UMG class '..name) end
        local widget=C.lib:Create(pc,C.user,pc); assert(valid(widget), 'could not create avatar picker')
        local tree=make(C.tree,widget); widget.WidgetTree=tree
        local canvas=make(C.canvas,tree); tree.RootWidget=canvas
        local background=make(C.border,tree); pcall(function() background:SetBrushColor({R=0.012,G=0.024,B=0.031,A=0.94}) end)
        place(canvas,background,32,150,620,400)
        local accent=make(C.border,tree); pcall(function() accent:SetBrushColor({R=0.19,G=0.69,B=0.70,A=1}) end)
        place(canvas,accent,32,150,4,400)
        local white={R=0.87,G=0.95,B=0.95,A=1}; local muted={R=0.56,G=0.71,B=0.72,A=1}
        place(canvas,label(tree,'DREAMCORE  /  CHOOSE AN AVATAR',19,white),52,169,560,29)
        place(canvas,label(tree,'Press a number to select  ·  F3 to close',14,muted),52,201,560,24)
        local rows={}
        for i=1,math.min(#state.entries,5) do
            rows[i]=label(tree,'',17,white); place(canvas,rows[i],64,225+(i-1)*42,540,36)
        end
        local note=label(tree,'Other players need the same locally installed model slot to see a custom avatar.',12,muted)
        pcall(function() note:SetAutoWrapText(true) end)
        place(canvas,note,52,475,560,55)
        widget:AddToViewport(201); state.widget,state.pc,state.rows=widget,pc,rows
    end
    local function toggle(current)
        if state.open then close(); return false end
        state.entries=registry.entries()
        if not valid(state.widget) then build() end
        state.current=current; state.oldCursor=state.pc.bShowMouseCursor; state.open=true
        state.widget:SetVisibility(0)
        for i,row in ipairs(state.rows) do
            local entry=state.entries[i]
            row:SetText(FText(string.format('%d    %s%s',i,entry.label,entry.id==current and '   ·   SELECTED' or '')))
        end
        pcall(function() state.widget.bIsFocusable=true end)
        pcall(function() C.lib:SetInputMode_UIOnlyEx(state.pc,state.widget,0,false) end)
        pcall(function() state.pc.bShowMouseCursor=false end)
        pcall(function() state.widget:SetKeyboardFocus() end)
        return true
    end
    local function choose(number)
        if not state.open then return false end
        local entry=state.entries[tonumber(number)]
        if not entry or tonumber(number)>5 then return false end
        close(); selectAvatar(entry.id); return true
    end
    if type(RegisterLoadMapPreHook)=='function' then pcall(function() RegisterLoadMapPreHook(function() reset() end) end) end
    return {toggle=toggle,close=close,reset=reset,choose=choose,isOpen=function() return state.open end}
end

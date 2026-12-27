-- Game-thread UMG stage picker.
-- local picker = dofile(path)(UEHelpers, stageCatalog, requestTravel)
-- picker.toggle(); picker.choose(1..5); picker.close(); picker.isOpen()
-- The caller owns keybinds. Never call requestTravel until an entry is chosen.
return function(helpers, catalog, requestTravel)
    local state = {open = false, entries = {}, current = nil}
    local C = {}
    for _, stage in ipairs(catalog.stages) do
        if stage.id ~= "hub" then table.insert(state.entries, stage) end
    end

    local function valid(object)
        return object and object:IsValid()
    end

    local function make(class, outer)
        local object = StaticConstructObject(class, outer)
        assert(valid(object), "could not create stage picker widget")
        return object
    end

    local function place(canvas, child, x, y, w, h)
        local slot = canvas:AddChild(child)
        slot:SetPosition({X=x, Y=y})
        slot:SetSize({X=w, Y=h})
        return slot
    end

    local function label(tree, text, size, color)
        local object = make(C.text, tree)
        object:SetText(FText(text))
        pcall(function() object:SetColorAndOpacity({SpecifiedColor=color, ColorUseRule=0}) end)
        pcall(function() local font=object.Font; font.Size=size; object:SetFont(font) end)
        return object
    end

    local function close()
        if not state.open then return end
        state.open = false
        if valid(state.widget) then pcall(function() state.widget:SetVisibility(1) end) end
        if valid(state.pc) then
            pcall(function() C.lib:SetInputMode_GameOnly(state.pc,false) end)
            pcall(function() state.pc.bShowMouseCursor=state.oldCursor end)
        end
    end

    local function reset()
        close()
        if valid(state.widget) then pcall(function() state.widget:RemoveFromParent() end) end
        state.widget, state.pc, state.rows = nil, nil, nil
    end

    local function build()
        local pc=helpers.GetPlayerController()
        assert(valid(pc), "no local player controller")
        C.user=StaticFindObject('/Script/UMG.UserWidget')
        C.tree=StaticFindObject('/Script/UMG.WidgetTree')
        C.canvas=StaticFindObject('/Script/UMG.CanvasPanel')
        C.border=StaticFindObject('/Script/UMG.Border')
        C.text=StaticFindObject('/Script/UMG.TextBlock')
        C.lib=StaticFindObject('/Script/UMG.Default__WidgetBlueprintLibrary')
        for name,object in pairs(C) do assert(valid(object), 'missing UMG class '..name) end
        local widget=C.lib:Create(pc,C.user,pc)
        assert(valid(widget), "could not create stage picker")
        local tree=make(C.tree,widget); widget.WidgetTree=tree
        local canvas=make(C.canvas,tree); tree.RootWidget=canvas
        local background=make(C.border,tree)
        pcall(function() background:SetBrushColor({R=0.012,G=0.024,B=0.031,A=0.94}) end)
        place(canvas,background,32,150,620,440)
        local accent=make(C.border,tree)
        pcall(function() accent:SetBrushColor({R=0.19,G=0.69,B=0.70,A=1}) end)
        place(canvas,accent,32,150,4,440)
        local white={R=0.87,G=0.95,B=0.95,A=1}
        local muted={R=0.56,G=0.71,B=0.72,A=1}
        place(canvas,label(tree,"DREAMCORE  /  CHOOSE A STAGE",19,white),52,169,560,29)
        place(canvas,label(tree,"Press a number to travel  ·  F4 to close",14,muted),52,201,560,24)
        local rows={}
        for i,stage in ipairs(state.entries) do
            local row=label(tree,"",17,white)
            place(canvas,row,64,225+(i-1)*48,540,36)
            rows[i]=row
        end
        local note=label(tree,"Stage packages found in this installation. Destinations beyond Dreampools are experimental and may not load correctly.",12,muted)
        pcall(function() note:SetAutoWrapText(true) end)
        place(canvas,note,52,486,560,65)
        widget:AddToViewport(201)
        state.widget,state.pc,state.rows=widget,pc,rows
    end

    local function refresh()
        if not state.rows then return end
        for i,stage in ipairs(state.entries) do
            local suffix = stage.id == state.current and "   ·   YOU ARE HERE" or ""
            state.rows[i]:SetText(FText(string.format("%d    %s%s",i,stage.label,suffix)))
        end
    end

    local function toggle(current)
        if state.open then close(); return false end
        if not valid(state.widget) then build() end
        state.current=current
        state.oldCursor=state.pc.bShowMouseCursor
        state.open=true
        state.widget:SetVisibility(0)
        refresh()
        -- Keyboard is captured by UE4SS keybinds while the panel is visible.
        -- The player must not walk while choosing a destination.
        pcall(function() state.widget.bIsFocusable=true end)
        pcall(function() C.lib:SetInputMode_UIOnlyEx(state.pc,state.widget,0,false) end)
        pcall(function() state.pc.bShowMouseCursor=false end)
        pcall(function() state.widget:SetKeyboardFocus() end)
        return true
    end

    local function choose(number)
        if not state.open then return false end
        local stage=state.entries[tonumber(number)]
        if not stage then return false end
        close()
        if stage.id ~= state.current then requestTravel(stage.id) end
        return true
    end

    if type(RegisterLoadMapPreHook) == 'function' then
        pcall(function() RegisterLoadMapPreHook(function() reset() end) end)
    end
    return {toggle=toggle, close=close, reset=reset, choose=choose,
            isOpen=function() return state.open end}
end

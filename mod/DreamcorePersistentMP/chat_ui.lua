-- Runtime UMG chat panel. All methods must be called on the game thread.
-- API: local chat = dofile(path)(UEHelpers, sendCallback)
-- chat.toggle(), chat.submit(), chat.add(name, stage, text), chat.reset()
return function(helpers, send)
    local state = { messages = {}, players = {}, open = false, connection = 'Connecting…' }
    local find = StaticFindObject
    local construct = StaticConstructObject
    local C = {}
    local function valid(object) return object and object:IsValid() end
    local function make(class, outer)
        local o = construct(class, outer)
        assert(valid(o), 'could not create widget')
        return o
    end
    local function label(tree, text, size, color)
        local w = make(C.text, tree)
        w:SetText(FText(text))
        pcall(function() w:SetColorAndOpacity({SpecifiedColor=color, ColorUseRule=0}) end)
        pcall(function() local font=w.Font; font.Size=size; w:SetFont(font) end)
        return w
    end
    local function slot(canvas, child, x, y, width, height)
        local s=canvas:AddChild(child)
        s:SetPosition({X=x,Y=y})
        s:SetSize({X=width,Y=height})
        return s
    end
    local function restoreInput()
        if not state.open or not valid(state.pc) then return end
        local ok,err=pcall(function() C.lib:SetInputMode_GameOnly(state.pc,true) end)
        if not ok then ok,err=pcall(function() C.lib:SetInputMode_GameOnly(state.pc) end) end
        if not ok then print('[DreamcoreChat] failed to restore game input: '..tostring(err)..'\n') end
        pcall(function() state.pc.bShowMouseCursor=state.oldCursor or false end)
        state.oldCursor=nil
    end
    local function reset()
        restoreInput()
        if valid(state.widget) then pcall(function() state.widget:RemoveFromParent() end) end
        state.widget=nil; state.text=nil; state.input=nil; state.scroll=nil; state.playerText=nil; state.connectionText=nil; state.pc=nil; state.open=false
    end
    local function build()
        local pc=helpers.GetPlayerController()
        assert(valid(pc), 'no local player controller')
        C.user=find('/Script/UMG.UserWidget'); C.tree=find('/Script/UMG.WidgetTree')
        C.canvas=find('/Script/UMG.CanvasPanel'); C.border=find('/Script/UMG.Border')
        C.text=find('/Script/UMG.TextBlock'); C.edit=find('/Script/UMG.EditableText'); C.scroll=find('/Script/UMG.ScrollBox')
        C.lib=find('/Script/UMG.Default__WidgetBlueprintLibrary')
        for name,obj in pairs(C) do assert(valid(obj), 'missing UMG class '..name) end
        local widget=C.lib:Create(pc,C.user,pc)
        assert(valid(widget), 'cannot create user widget')
        local tree=make(C.tree,widget); widget.WidgetTree=tree
        local canvas=make(C.canvas,tree); tree.RootWidget=canvas
        local bg=make(C.border,tree)
        pcall(function() bg:SetBrushColor({R=0.012,G=0.024,B=0.031,A=0.91}) end)
        slot(canvas,bg,32,150,1010,490)
        local accent=make(C.border,tree)
        pcall(function() accent:SetBrushColor({R=0.19,G=0.69,B=0.70,A=1}) end)
        slot(canvas,accent,32,150,4,490)
        local white={R=0.87,G=0.95,B=0.95,A=1}
        local muted={R=0.56,G=0.71,B=0.72,A=1}
        slot(canvas,label(tree,'DREAMCORE  /  GLOBAL CHAT',21,white),55,169,610,32)
        local connection=label(tree,state.connection,13,muted)
        slot(canvas,connection,55,204,610,25)
        slot(canvas,label(tree,'ONLINE  /  STAGE',15,muted),720,170,285,28)
        local players=label(tree,'Waiting for players…',14,white)
        pcall(function() players:SetAutoWrapText(true) end)
        local playerScroll=make(C.scroll,tree)
        playerScroll:AddChild(players)
        slot(canvas,playerScroll,720,207,290,395)
        local history=label(tree,'No messages yet. Say hello!',15,white)
        pcall(function() history:SetAutoWrapText(true) end)
        local scroll=make(C.scroll,tree)
        scroll:AddChild(history)
        slot(canvas,scroll,55,242,635,285)
        local inputBackground=make(C.border,tree)
        pcall(function() inputBackground:SetBrushColor({R=0.065,G=0.10,B=0.11,A=1}) end)
        slot(canvas,inputBackground,55,571,635,44)
        local input=make(C.edit,tree)
        slot(canvas,label(tree,'MESSAGE  /  ENTER TO SEND  /  F5 TO CLOSE',13,muted),55,544,630,23)
        pcall(function() input:SetHintText(FText('Type a message...')) end)
        pcall(function() input.ColorAndOpacity={SpecifiedColor={R=0.90,G=0.95,B=0.95,A=1},ColorUseRule=0} end)
        slot(canvas,input,66,577,610,32)
        widget:AddToViewport(200)
        state.widget=widget; state.text=history; state.input=input; state.scroll=scroll; state.playerText=players; state.connectionText=connection; state.pc=pc
        return widget
    end
    local function refresh()
        if valid(state.text) then
            state.text:SetText(FText(#state.messages>0 and table.concat(state.messages,'\n') or 'No messages yet. Say hello!'))
            if valid(state.scroll) then pcall(function() state.scroll:ScrollToEnd() end) end
        end
        if valid(state.playerText) then
            state.playerText:SetText(FText(#state.players>0 and table.concat(state.players,'\n') or 'No players online'))
        end
    end
    local function close()
        if not state.open then return end
        restoreInput()
        if valid(state.widget) then pcall(function() state.widget:SetVisibility(1) end) end
        state.open=false
    end
    local function toggle()
        if state.open then close(); return end
        local pc=helpers.GetPlayerController()
        if valid(state.widget) and (not valid(state.pc) or not valid(pc) or state.pc:GetAddress() ~= pc:GetAddress()) then reset() end
        if not valid(state.widget) then build() end
        state.widget:SetVisibility(0)
        refresh()
        local oldCursor=false
        pcall(function() oldCursor=state.pc.bShowMouseCursor end)
        local ok,err=pcall(function() C.lib:SetInputMode_UIOnlyEx(state.pc,state.input,0,true) end)
        if not ok then ok,err=pcall(function() C.lib:SetInputMode_UIOnlyEx(state.pc,state.input,0) end) end
        if not ok then
            pcall(function() state.widget:SetVisibility(1) end)
            error('could not set chat input mode: '..tostring(err))
        end
        state.oldCursor=oldCursor
        state.open=true
        pcall(function() state.pc.bShowMouseCursor=true end)
        pcall(function() state.input:SetKeyboardFocus() end)
    end
    local function submit()
        if not state.open or not valid(state.input) then return end
        local txt=state.input:GetText():ToString():gsub('^%s+',''):gsub('%s+$','')
        if txt~='' then send(txt:sub(1,512)); state.input:SetText(FText('')) end
    end
    local function add(name,stage,text)
        table.insert(state.messages,string.format('[%s] %s: %s',stage,name,text))
        while #state.messages>150 do table.remove(state.messages,1) end
        pcall(refresh)
    end
    local function setDraft(text)
        if valid(state.input) then state.input:SetText(FText(text)) end
    end
    local function hasFocus()
        if not valid(state.input) then return false end
        local ok,value=pcall(function() return state.input:HasKeyboardFocus() end)
        return ok and value or false
    end
    local function setRoster(players)
        state.players = players or {}
        pcall(refresh)
    end
    local function setStatus(text)
        state.connection = text
        if valid(state.connectionText) then pcall(function() state.connectionText:SetText(FText(text)) end) end
    end
    -- The game may travel without an mp_stage command. Never keep viewport
    -- widgets belonging to an unloading world or controller.
    if type(RegisterLoadMapPreHook) == 'function' then
        pcall(function() RegisterLoadMapPreHook(function() reset() end) end)
    end
    return {toggle=toggle,close=close,isOpen=function() return state.open end,submit=submit,add=add,reset=reset,setRoster=setRoster,setStatus=setStatus,setDraft=setDraft,hasFocus=hasFocus}
end
